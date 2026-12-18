#include "surface_producer.h"
#include <cerrno>
#include <chrono>
#include <cstring>
#include <limits>
#include <native_buffer/native_buffer.h>
#include <native_window/external_window.h>
#include <native_window/graphic_error_code.h>
#include <new>
#include <poll.h>
#include <unistd.h>

namespace sijia_image {
namespace {
constexpr int FENCE_WAIT_MS = 16;
constexpr size_t PIXEL_BYTES = 4;

class OwnedFence {
public:
    ~OwnedFence() { Close(); }
    void Close() {
        if (fd >= 0) {
            close(fd);
            fd = -1;
        }
    }
    int fd = -1;
};

class RequestedBuffer {
public:
    RequestedBuffer(OHNativeWindow *window, OHNativeWindowBuffer *buffer) : window_(window), buffer_(buffer) {}
    ~RequestedBuffer() {
        if (buffer_ != nullptr) {
            OH_NativeWindow_NativeWindowAbortBuffer(window_, buffer_);
        }
    }
    void Submitted() { buffer_ = nullptr; }

private:
    OHNativeWindow *window_;
    OHNativeWindowBuffer *buffer_;
};

class MappedBuffer {
public:
    explicit MappedBuffer(OH_NativeBuffer *buffer) : buffer_(buffer) {}
    ~MappedBuffer() {
        if (mapped_) {
            OH_NativeBuffer_Unmap(buffer_);
        }
    }
    int32_t Map(void **address) {
        int32_t result = OH_NativeBuffer_Map(buffer_, address);
        mapped_ = result == 0;
        return result;
    }
    int32_t Unmap() {
        int32_t result = OH_NativeBuffer_Unmap(buffer_);
        if (result == 0) {
            mapped_ = false;
        }
        return result;
    }

private:
    OH_NativeBuffer *buffer_;
    bool mapped_ = false;
};

bool WaitForFence(int fd, int32_t &error) {
    if (fd < 0) {
        return true;
    }
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(FENCE_WAIT_MS);
    pollfd descriptor{fd, POLLIN, 0};
    int remaining = FENCE_WAIT_MS;
    for (;;) {
        const int result = poll(&descriptor, 1, remaining);
        if (result > 0) {
            if ((descriptor.revents & POLLIN) != 0 && (descriptor.revents & (POLLERR | POLLNVAL)) == 0) {
                return true;
            }
            error = NATIVE_ERROR_UNKNOWN;
            return false;
        }
        if (result == 0) {
            return false;
        }
        if (errno != EINTR && errno != EAGAIN) {
            error = -errno;
            return false;
        }
        const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(deadline -
            std::chrono::steady_clock::now()).count();
        if (left <= 0) {
            return false;
        }
        remaining = static_cast<int>(left);
    }
}

bool ValidDestination(OHNativeWindowBuffer *windowBuffer, OH_NativeBuffer *nativeBuffer, uint32_t width,
                      uint32_t height, OH_NativeBuffer_Config &config) {
    OH_NativeBuffer_GetConfig(nativeBuffer, &config);
    BufferHandle *handle = OH_NativeWindow_GetBufferHandleFromNative(windowBuffer);
    const uint64_t rowBytes = static_cast<uint64_t>(width) * PIXEL_BYTES;
    return handle != nullptr && handle->size > 0 && config.width == static_cast<int32_t>(width) &&
        config.height == static_cast<int32_t>(height) && config.format == NATIVEBUFFER_PIXEL_FMT_RGBA_8888 &&
        config.stride > 0 && static_cast<uint64_t>(config.stride) >= rowBytes &&
        static_cast<uint64_t>(height - 1) * config.stride + rowBytes <= static_cast<uint64_t>(handle->size);
}
} // namespace

SurfaceProducer::SurfaceProducer(OHNativeWindow *window, int32_t width, int32_t height)
    : window_(window), width_(width), height_(height) {}

SurfaceProducer::~SurfaceProducer() {
    // 不要销毁或摘下已提交的缓冲，消费者可能还在采样。
    OH_NativeWindow_DestroyNativeWindow(window_);
}

std::unique_ptr<SurfaceProducer> SurfaceProducer::Create(uint64_t surfaceId, int32_t width, int32_t height,
                                                        int32_t &error) {
    error = 0;
    if (surfaceId == 0 || width <= 0 || height <= 0 ||
        static_cast<uint64_t>(width) * height > static_cast<uint64_t>(std::numeric_limits<int32_t>::max()) / PIXEL_BYTES) {
        error = NATIVE_ERROR_INVALID_ARGUMENTS;
        return nullptr;
    }
    OHNativeWindow *window = nullptr;
    error = OH_NativeWindow_CreateNativeWindowFromSurfaceId(surfaceId, &window);
    if (error != 0 || window == nullptr) {
        if (window != nullptr) {
            OH_NativeWindow_DestroyNativeWindow(window);
        }
        if (error == 0) {
            error = NATIVE_ERROR_NOT_INIT;
        }
        return nullptr;
    }
    std::unique_ptr<SurfaceProducer> producer(new (std::nothrow) SurfaceProducer(window, width, height));
    if (producer == nullptr) {
        OH_NativeWindow_DestroyNativeWindow(window);
        error = NATIVE_ERROR_MEM_OPERATION_ERROR;
        return nullptr;
    }
    uint64_t usage = 0;
    if ((error = OH_NativeWindow_NativeWindowHandleOpt(window, GET_USAGE, &usage)) != 0) {
        return nullptr;
    }
    usage |= NATIVEBUFFER_USAGE_CPU_READ | NATIVEBUFFER_USAGE_CPU_WRITE | NATIVEBUFFER_USAGE_HW_TEXTURE;
    if ((error = OH_NativeWindow_NativeWindowHandleOpt(window, SET_BUFFER_GEOMETRY, width, height)) != 0 ||
        (error = OH_NativeWindow_NativeWindowHandleOpt(window, SET_FORMAT, NATIVEBUFFER_PIXEL_FMT_RGBA_8888)) != 0 ||
        (error = OH_NativeWindow_NativeWindowHandleOpt(window, SET_USAGE, usage)) != 0 ||
        (error = OH_NativeWindow_NativeWindowHandleOpt(window, SET_TIMEOUT, 0)) != 0) {
        return nullptr;
    }
    return producer;
}

bool SurfaceProducer::Draw(const uint8_t *pixels, size_t length, uint32_t width, uint32_t height, size_t rowBytes,
                            bool bgra, int32_t &error) {
    error = 0;
    const uint64_t packedRowBytes = static_cast<uint64_t>(width) * PIXEL_BYTES;
    if (pixels == nullptr || width != static_cast<uint32_t>(width_) || height != static_cast<uint32_t>(height_) ||
        rowBytes < packedRowBytes || static_cast<uint64_t>(height - 1) * rowBytes + packedRowBytes > length) {
        error = NATIVE_ERROR_INVALID_ARGUMENTS;
        return false;
    }
    OHNativeWindowBuffer *windowBuffer = nullptr;
    OwnedFence releaseFence;
    const int32_t requestResult = OH_NativeWindow_NativeWindowRequestBuffer(window_, &windowBuffer, &releaseFence.fd);
    if (requestResult != 0 || windowBuffer == nullptr) {
        if (requestResult != NATIVE_ERROR_NO_BUFFER && requestResult != NATIVE_ERROR_BUFFER_QUEUE_FULL) {
            error = requestResult == 0 ? NATIVE_ERROR_NOT_INIT : requestResult;
        }
        return false;
    }
    RequestedBuffer request(window_, windowBuffer);
    // release fence 属于消费者。写回上一块 GPU 缓冲前先等待。
    // fd 由 OwnedFence 关闭一次；同步 CPU 写入时 Flush 使用新的 acquire fence（-1）。
    if (!WaitForFence(releaseFence.fd, error)) {
        return false;
    }
    releaseFence.Close();
    OH_NativeBuffer *nativeBuffer = nullptr;
    if ((error = OH_NativeBuffer_FromNativeWindowBuffer(windowBuffer, &nativeBuffer)) != 0 || nativeBuffer == nullptr) {
        if (error == 0) error = NATIVE_ERROR_NOT_INIT;
        return false;
    }
    // FromNativeWindowBuffer 是借用引用，生命周期属于 windowBuffer 和队列。
    OH_NativeBuffer_Config config{};
    if (!ValidDestination(windowBuffer, nativeBuffer, width, height, config)) {
        error = NATIVE_ERROR_INVALID_ARGUMENTS;
        return false;
    }
    MappedBuffer mapping(nativeBuffer);
    void *address = nullptr;
    if ((error = mapping.Map(&address)) != 0 || address == nullptr) {
        if (error == 0) error = NATIVE_ERROR_NOT_INIT;
        return false;
    }
    auto *destination = static_cast<uint8_t *>(address);
    for (uint32_t row = 0; row < height; ++row) {
        const uint8_t *source = pixels + static_cast<size_t>(row) * rowBytes;
        uint8_t *target = destination + static_cast<size_t>(row) * config.stride;
        if (!bgra) {
            std::memcpy(target, source, static_cast<size_t>(packedRowBytes));
        } else {
            for (uint32_t column = 0; column < width; ++column) {
                const size_t offset = static_cast<size_t>(column) * PIXEL_BYTES;
                target[offset] = source[offset + 2];
                target[offset + 1] = source[offset + 1];
                target[offset + 2] = source[offset];
                target[offset + 3] = source[offset + 3];
            }
        }
    }
    if ((error = mapping.Unmap()) != 0) {
        return false;
    }
    Region dirty{};
    error = OH_NativeWindow_NativeWindowFlushBuffer(window_, windowBuffer, -1, dirty);
    if (error != 0) {
        return false;
    }
    request.Submitted();
    return true;
}
} // namespace sijia_image
