/*
 * Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "napi/native_api.h"
#include "surface_producer.h"
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <map>
#include <memory>
#include <multimedia/image_framework/image/pixelmap_native.h>
#include <mutex>
#include <new>

namespace {
constexpr uint64_t MAX_SAFE_POINTER = 9007199254740991ULL;
constexpr size_t BYTES_PER_PIXEL = 4;
constexpr int32_t FLUTTER_RGBA_8888 = 0;
constexpr int32_t FLUTTER_BGRA_8888 = 1;

// 每个 NAPI 环境只管理自己的缓冲，其他引擎不能释放。
// 引擎在 Dart 释放响应前消失时，这里也会清理。
struct BitmapPixelsState {
    std::mutex mutex;
    std::map<uint64_t, std::unique_ptr<uint8_t[]>> buffers;
    std::map<uint64_t, std::unique_ptr<sijia_image::SurfaceProducer>> producers;
    uint64_t nextProducerHandle = 1;
};

struct BitmapPixels {
    std::unique_ptr<uint8_t[]> bytes;
    size_t length = 0;
    size_t rowBytes = 0;
    uint32_t width = 0;
    uint32_t height = 0;
    int32_t flutterPixelFormat = 0;
};

struct PixelMapInfo {
    uint32_t width = 0;
    uint32_t height = 0;
    uint32_t rowStride = 0;
    uint32_t allocationByteCount = 0;
    int32_t pixelFormat = 0;
    int32_t alphaType = PIXELMAP_ALPHA_TYPE_UNKNOWN;
};

struct PixelMapDeleter {
    // 旧 SDK 上 Release 只跑析构；Destroy 还会释放包装对象。
    void operator()(OH_PixelmapNative *pixelMap) const {
        OH_PixelmapNative_Destroy(&pixelMap);
    }
};

struct ImageInfoDeleter {
    // 释放查询用的 ImageInfo，避免包装对象泄漏。
    void operator()(OH_Pixelmap_ImageInfo *info) const {
        OH_PixelmapImageInfo_Release(info);
    }
};

class PixelMapLock {
public:
    // 调用前必须已经 AccessPixels 成功。
    explicit PixelMapLock(OH_PixelmapNative *pixelMap) : pixelMap_(pixelMap) {}
    // 提前返回时由析构解锁，避免 PixelMap 一直处于锁定状态。
    ~PixelMapLock() {
        if (locked_) {
            OH_PixelmapNative_UnaccessPixels(pixelMap_);
        }
    }
    // 主动解锁。成功后析构不再重复解锁。
    Image_ErrorCode UnlockPixels() {
        Image_ErrorCode imageResult = OH_PixelmapNative_UnaccessPixels(pixelMap_);
        if (imageResult == IMAGE_SUCCESS) {
            locked_ = false;
        }
        return imageResult;
    }

private:
    OH_PixelmapNative *pixelMap_;
    bool locked_ = true;
};

// 抛出 Error。已有未处理异常时不再覆盖。
napi_value ThrowNapiError(napi_env env, const char *message) {
    bool exceptionPending = false;
    if (napi_is_exception_pending(env, &exceptionPending) != napi_ok || !exceptionPending) {
        napi_throw_error(env, nullptr, message);
    }
    return nullptr;
}

// 把 Image 错误码转成 NAPI 异常。成功时返回 true。
bool CheckImageResult(napi_env env, Image_ErrorCode imageResult, const char *operation) {
    if (imageResult == IMAGE_SUCCESS) {
        return true;
    }
    char message[160];
    std::snprintf(message, sizeof(message), "%s failed (image error %d)", operation, static_cast<int>(imageResult));
    ThrowNapiError(env, message);
    return false;
}

// 取出唯一参数和当前 NAPI 环境的缓冲表。参数个数不对时抛类型错误。
bool GetCallbackArgument(napi_env env, napi_callback_info info, napi_value &argument, BitmapPixelsState *&state) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    void *callbackData = nullptr;
    if (napi_get_cb_info(env, info, &argc, args, nullptr, &callbackData) != napi_ok || argc != 1 ||
        callbackData == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected one argument");
        return false;
    }
    argument = args[0];
    state = static_cast<BitmapPixelsState *>(callbackData);
    return true;
}

// API 12 的原生 GetAlphaType 只返回 ImageInfo 的默认值，GetImageInfo 不填充它。
// PixelMap.getImageInfoSync() 从实际 PixelMap 读取 alpha，且兼容 API 18。
bool GetPixelMapAlphaType(napi_env env, napi_value bitmap, int32_t &alphaType) {
    napi_value getImageInfo = nullptr;
    napi_value imageInfo = nullptr;
    napi_value alphaValue = nullptr;
    double alpha = 0;
    if (napi_get_named_property(env, bitmap, "getImageInfoSync", &getImageInfo) != napi_ok ||
        napi_call_function(env, bitmap, getImageInfo, 0, nullptr, &imageInfo) != napi_ok ||
        napi_get_named_property(env, imageInfo, "alphaType", &alphaValue) != napi_ok ||
        napi_get_value_double(env, alphaValue, &alpha) != napi_ok || !std::isfinite(alpha) ||
        alpha < PIXELMAP_ALPHA_TYPE_UNKNOWN || alpha > PIXELMAP_ALPHA_TYPE_UNPREMULTIPLIED ||
        std::floor(alpha) != alpha) {
        ThrowNapiError(env, "Unable to read the current PixelMap alpha type");
        return false;
    }
    alphaType = static_cast<int32_t>(alpha);
    return true;
}

// 读取宽高、行距、像素格式和分配字节数。任一查询失败即抛错。
bool GetPixelMapInfo(napi_env env, OH_PixelmapNative *pixelMap, OH_Pixelmap_ImageInfo *imageInfo,
                     PixelMapInfo &pixelMapInfo) {
    return CheckImageResult(env, OH_PixelmapNative_GetImageInfo(pixelMap, imageInfo), "Get PixelMap information") &&
           CheckImageResult(env, OH_PixelmapImageInfo_GetWidth(imageInfo, &pixelMapInfo.width), "Get PixelMap width") &&
           CheckImageResult(env, OH_PixelmapImageInfo_GetHeight(imageInfo, &pixelMapInfo.height),
                            "Get PixelMap height") &&
           CheckImageResult(env, OH_PixelmapImageInfo_GetRowStride(imageInfo, &pixelMapInfo.rowStride),
                            "Get PixelMap stride") &&
           CheckImageResult(env, OH_PixelmapImageInfo_GetPixelFormat(imageInfo, &pixelMapInfo.pixelFormat),
                            "Get PixelMap format") &&
           CheckImageResult(env, OH_PixelmapNative_GetAllocationByteCount(pixelMap, &pixelMapInfo.allocationByteCount),
                            "Get PixelMap allocation size");
}

// 只接受 RGBA_8888 或 BGRA_8888，并按不含 DMA 对齐的行宽分配独立缓冲。
bool PrepareBitmapPixels(napi_env env, const PixelMapInfo &pixelMapInfo, BitmapPixels &pixels) {
    if (pixelMapInfo.pixelFormat != PIXEL_FORMAT_RGBA_8888 && pixelMapInfo.pixelFormat != PIXEL_FORMAT_BGRA_8888) {
        ThrowNapiError(env, "Image bytes require an RGBA_8888 or BGRA_8888 PixelMap");
        return false;
    }
    if (pixelMapInfo.alphaType != PIXELMAP_ALPHA_TYPE_OPAQUE &&
        pixelMapInfo.alphaType != PIXELMAP_ALPHA_TYPE_PREMULTIPLIED &&
        pixelMapInfo.alphaType != PIXELMAP_ALPHA_TYPE_UNPREMULTIPLIED) {
        ThrowNapiError(env, "Image bytes require a known PixelMap alpha type");
        return false;
    }
    if (pixelMapInfo.width == 0 || pixelMapInfo.height == 0 ||
        pixelMapInfo.width > static_cast<size_t>(std::numeric_limits<int32_t>::max()) / BYTES_PER_PIXEL) {
        ThrowNapiError(env, "Invalid PixelMap dimensions");
        return false;
    }
    pixels.width = pixelMapInfo.width;
    pixels.height = pixelMapInfo.height;
    pixels.rowBytes = static_cast<size_t>(pixels.width) * BYTES_PER_PIXEL;
    if (pixels.height > static_cast<size_t>(std::numeric_limits<int32_t>::max()) / pixels.rowBytes ||
        pixelMapInfo.rowStride < pixels.rowBytes ||
        static_cast<uint64_t>(pixels.height - 1) * pixelMapInfo.rowStride + pixels.rowBytes >
            pixelMapInfo.allocationByteCount) {
        ThrowNapiError(env, "Invalid PixelMap stride or buffer size");
        return false;
    }
    pixels.length = pixels.rowBytes * pixels.height;
    pixels.flutterPixelFormat =
        pixelMapInfo.pixelFormat == PIXEL_FORMAT_RGBA_8888 ? FLUTTER_RGBA_8888 : FLUTTER_BGRA_8888;
    pixels.bytes.reset(new (std::nothrow) uint8_t[pixels.length]);
    if (pixels.bytes == nullptr) {
        ThrowNapiError(env, "Unable to allocate image bytes");
        return false;
    }
    return true;
}

// 拷贝 PixelMap 像素。失败路径由 PixelMapLock 析构解锁。
bool CopyBitmapPixels(napi_env env, napi_value bitmap, BitmapPixels &pixels) {
    OH_PixelmapNative *rawPixelMap = nullptr;
    Image_ErrorCode imageResult = OH_PixelmapNative_ConvertPixelmapNativeFromNapi(env, bitmap, &rawPixelMap);
    std::unique_ptr<OH_PixelmapNative, PixelMapDeleter> pixelMap(rawPixelMap);
    if (!CheckImageResult(env, imageResult, "Read PixelMap") || pixelMap == nullptr) {
        ThrowNapiError(env, "Expected an available PixelMap");
        return false;
    }

    // 先验证真实 PixelMap，再调用其同步查询。调用 JS 时不持有像素锁或环境 mutex。
    PixelMapInfo pixelMapInfo;
    if (!GetPixelMapAlphaType(env, bitmap, pixelMapInfo.alphaType)) {
        return false;
    }

    void *pixelAddr = nullptr;
    if (!CheckImageResult(env, OH_PixelmapNative_AccessPixels(pixelMap.get(), &pixelAddr), "Access PixelMap pixels")) {
        return false;
    }
    PixelMapLock pixelLock(pixelMap.get());
    if (pixelAddr == nullptr) {
        ThrowNapiError(env, "PixelMap has no pixel data");
        return false;
    }

    OH_Pixelmap_ImageInfo *rawImageInfo = nullptr;
    imageResult = OH_PixelmapImageInfo_Create(&rawImageInfo);
    std::unique_ptr<OH_Pixelmap_ImageInfo, ImageInfoDeleter> imageInfo(rawImageInfo);
    if (!CheckImageResult(env, imageResult, "Create PixelMap information") || imageInfo == nullptr) {
        ThrowNapiError(env, "PixelMap information is unavailable");
        return false;
    }

    if (!GetPixelMapInfo(env, pixelMap.get(), imageInfo.get(), pixelMapInfo) ||
        !PrepareBitmapPixels(env, pixelMapInfo, pixels)) {
        return false;
    }

    const auto *sourceBytes = static_cast<const uint8_t *>(pixelAddr);
    for (size_t row = 0; row < pixels.height; ++row) {
        uint8_t *target = pixels.bytes.get() + row * pixels.rowBytes;
        std::memcpy(target, sourceBytes + row * pixelMapInfo.rowStride, pixels.rowBytes);
        // Flutter 的 RGBA/BGRA 和纹理消费端都使用预乘 alpha；不改动源 PixelMap。
        if (pixelMapInfo.alphaType == PIXELMAP_ALPHA_TYPE_UNPREMULTIPLIED) {
            for (size_t offset = 0; offset < pixels.rowBytes; offset += BYTES_PER_PIXEL) {
                const uint32_t alpha = target[offset + 3];
                for (size_t channel = 0; channel < 3; ++channel) {
                    target[offset + channel] = static_cast<uint8_t>((target[offset + channel] * alpha + 127) / 255);
                }
            }
        } else if (pixelMapInfo.alphaType == PIXELMAP_ALPHA_TYPE_OPAQUE) {
            for (size_t offset = 3; offset < pixels.rowBytes; offset += BYTES_PER_PIXEL) {
                target[offset] = 255;
            }
        }
    }
    // Dart 读的是独立且紧密排列的缓冲。这次调用结束后不再持有 PixelMap 锁。
    return CheckImageResult(env, pixelLock.UnlockPixels(), "Unlock PixelMap pixels");
}

// 把 int64 写到返回对象。ArkTS 用 number 接收，调用方需保证它落在安全整数范围内。
bool SetInt64Property(napi_env env, napi_value object, const char *propertyName, int64_t number) {
    napi_value value = nullptr;
    return napi_create_int64(env, number, &value) == napi_ok &&
           napi_set_named_property(env, object, propertyName, value) == napi_ok;
}

// 拷贝 PixelMap 并按指针登记所有权。返回的 pointer 必须交给 napiReleaseBitmapPixelsPtr。
napi_value NapiGetBitmapPixelsPtr(napi_env env, napi_callback_info info) {
    napi_value bitmap = nullptr;
    BitmapPixelsState *state = nullptr;
    if (!GetCallbackArgument(env, info, bitmap, state)) {
        return nullptr;
    }
    try {
        BitmapPixels pixels;
        if (!CopyBitmapPixels(env, bitmap, pixels)) {
            return nullptr;
        }
        const uint64_t pixelPtr = reinterpret_cast<uintptr_t>(pixels.bytes.get());
        if (pixelPtr > MAX_SAFE_POINTER) {
            return ThrowNapiError(env, "Image pointer cannot be represented exactly by ArkTS");
        }
        napi_value response = nullptr;
        if (napi_create_object(env, &response) != napi_ok ||
            !SetInt64Property(env, response, "pointer", static_cast<int64_t>(pixelPtr)) ||
            !SetInt64Property(env, response, "length", static_cast<int64_t>(pixels.length)) ||
            !SetInt64Property(env, response, "width", pixels.width) ||
            !SetInt64Property(env, response, "height", pixels.height) ||
            !SetInt64Property(env, response, "rowBytes", static_cast<int64_t>(pixels.rowBytes)) ||
            !SetInt64Property(env, response, "flutterPixelFormat", pixels.flutterPixelFormat)) {
            return ThrowNapiError(env, "Unable to return image byte information");
        }
        std::lock_guard<std::mutex> guard(state->mutex);
        state->buffers.emplace(pixelPtr, std::move(pixels.bytes));
        return response;
    } catch (const std::bad_alloc &) {
        return ThrowNapiError(env, "Unable to allocate image bytes");
    }
}

// 释放已登记的像素缓冲。未知指针视为已经释放。
napi_value NapiReleaseBitmapPixelsPtr(napi_env env, napi_callback_info info) {
    napi_value pixelPtrValue = nullptr;
    BitmapPixelsState *state = nullptr;
    if (!GetCallbackArgument(env, info, pixelPtrValue, state)) {
        return nullptr;
    }
    double pixelPtrNumber = 0;
    if (napi_get_value_double(env, pixelPtrValue, &pixelPtrNumber) != napi_ok || !std::isfinite(pixelPtrNumber) ||
        pixelPtrNumber < 0 || pixelPtrNumber > static_cast<double>(MAX_SAFE_POINTER) ||
        std::floor(pixelPtrNumber) != pixelPtrNumber) {
        napi_throw_type_error(env, nullptr, "Expected an exact nonnegative image pointer");
        return nullptr;
    }
    const uint64_t pixelPtr = static_cast<uint64_t>(pixelPtrNumber);
    {
        std::lock_guard<std::mutex> guard(state->mutex);
        // 擦除未知指针没有副作用，重复释放是安全的。
        state->buffers.erase(pixelPtr);
    }
    napi_value response = nullptr;
    if (napi_get_undefined(env, &response) != napi_ok) {
        return ThrowNapiError(env, "Unable to finish releasing image bytes");
    }
    return response;
}

// 读取固定个数的参数和当前环境状态。args 至少要有 expected + 1 个元素。
bool GetProducerArguments(napi_env env, napi_callback_info info, size_t expected, napi_value *args,
                          BitmapPixelsState *&state) {
    size_t argc = expected + 1;
    void *data = nullptr;
    if (napi_get_cb_info(env, info, &argc, args, nullptr, &data) != napi_ok || argc != expected || data == nullptr) {
        napi_throw_type_error(env, nullptr, "Invalid surface producer arguments");
        return false;
    }
    state = static_cast<BitmapPixelsState *>(data);
    return true;
}

// 要求 ArkTS number 是可精确表示的正整数。allowZero 用于已经清零的句柄。
bool GetProducerInteger(napi_env env, napi_value value, uint64_t &number, bool allowZero = false) {
    double parsed = 0;
    if (napi_get_value_double(env, value, &parsed) != napi_ok || !std::isfinite(parsed) ||
        parsed < (allowZero ? 0 : 1) || parsed > static_cast<double>(MAX_SAFE_POINTER) || std::floor(parsed) != parsed) {
        napi_throw_type_error(env, nullptr, "Expected an exact positive surface producer integer");
        return false;
    }
    number = static_cast<uint64_t>(parsed);
    return true;
}

// 把 NativeWindow 错误码转成 NAPI 异常。
napi_value ThrowSurfaceError(napi_env env, const char *operation, int32_t error) {
    char message[160];
    std::snprintf(message, sizeof(message), "%s failed (surface error %d)", operation, error);
    return ThrowNapiError(env, message);
}

// 绑定 surface 并返回句柄。注销纹理前必须先 releaseSurfaceProducer。
napi_value NapiCreateSurfaceProducer(napi_env env, napi_callback_info info) {
    napi_value args[4] = {};
    BitmapPixelsState *state = nullptr;
    uint64_t surfaceId = 0, width = 0, height = 0;
    if (!GetProducerArguments(env, info, 3, args, state) || !GetProducerInteger(env, args[0], surfaceId) ||
        !GetProducerInteger(env, args[1], width) || !GetProducerInteger(env, args[2], height)) {
        return nullptr;
    }
    if (width > static_cast<uint64_t>(std::numeric_limits<int32_t>::max()) ||
        height > static_cast<uint64_t>(std::numeric_limits<int32_t>::max())) {
        return ThrowNapiError(env, "Surface producer dimensions are too large");
    }
    try {
        int32_t error = 0;
        auto producer = sijia_image::SurfaceProducer::Create(surfaceId, static_cast<int32_t>(width),
                                                            static_cast<int32_t>(height), error);
        if (producer == nullptr) {
            return ThrowSurfaceError(env, "Create surface producer", error);
        }
        std::lock_guard<std::mutex> guard(state->mutex);
        if (state->nextProducerHandle > MAX_SAFE_POINTER) {
            return ThrowNapiError(env, "Surface producer handles exhausted");
        }
        const uint64_t handle = state->nextProducerHandle++;
        napi_value response = nullptr;
        if (napi_create_int64(env, static_cast<int64_t>(handle), &response) != napi_ok) {
            return ThrowNapiError(env, "Unable to return surface producer handle");
        }
        state->producers.emplace(handle, std::move(producer));
        return response;
    } catch (const std::bad_alloc &) {
        return ThrowNapiError(env, "Unable to allocate surface producer");
    }
}

// 把一帧写入队列。句柄无效时返回 false，不抛错。
napi_value NapiDrawSurfaceProducer(napi_env env, napi_callback_info info) {
    napi_value args[3] = {};
    BitmapPixelsState *state = nullptr;
    uint64_t handle = 0;
    if (!GetProducerArguments(env, info, 2, args, state) || !GetProducerInteger(env, args[0], handle)) {
        return nullptr;
    }
    try {
        bool drawn = false;
        bool available = false;
        {
            std::lock_guard<std::mutex> guard(state->mutex);
            available = state->producers.find(handle) != state->producers.end();
        }
        BitmapPixels pixels;
        if (available && !CopyBitmapPixels(env, args[1], pixels)) {
            return nullptr;
        }
        {
            std::lock_guard<std::mutex> guard(state->mutex);
            auto producer = state->producers.find(handle);
            // 元数据查询可以重入并释放句柄，拷贝后必须重新查找。
            if (available && producer != state->producers.end()) {
                int32_t error = 0;
                drawn = producer->second->Draw(pixels.bytes.get(), pixels.length, pixels.width, pixels.height,
                    pixels.rowBytes, pixels.flutterPixelFormat == FLUTTER_BGRA_8888, error);
                if (error != 0) {
                    return ThrowSurfaceError(env, "Draw surface producer", error);
                }
            }
        }
        napi_value response = nullptr;
        if (napi_get_boolean(env, drawn, &response) != napi_ok) {
            return ThrowNapiError(env, "Unable to return surface draw result");
        }
        return response;
    } catch (const std::bad_alloc &) {
        return ThrowNapiError(env, "Unable to allocate texture frame");
    }
}

// 释放生产者。未知句柄没有副作用。
napi_value NapiReleaseSurfaceProducer(napi_env env, napi_callback_info info) {
    napi_value args[2] = {};
    BitmapPixelsState *state = nullptr;
    uint64_t handle = 0;
    if (!GetProducerArguments(env, info, 1, args, state) || !GetProducerInteger(env, args[0], handle, true)) {
        return nullptr;
    }
    {
        std::lock_guard<std::mutex> guard(state->mutex);
        state->producers.erase(handle);
    }
    napi_value response = nullptr;
    if (napi_get_undefined(env, &response) != napi_ok) {
        return ThrowNapiError(env, "Unable to finish releasing surface producer");
    }
    return response;
}

// 引擎退出时释放该环境仍持有的像素缓冲和生产者。
void CleanupBitmapPixelsState(void *callbackData) {
    delete static_cast<BitmapPixelsState *>(callbackData);
}

// 注册导出函数，并把缓冲表挂到 NAPI 环境清理钩子上。
napi_value Init(napi_env env, napi_value exports) {
    std::unique_ptr<BitmapPixelsState> state(new (std::nothrow) BitmapPixelsState());
    if (state == nullptr || napi_add_env_cleanup_hook(env, CleanupBitmapPixelsState, state.get()) != napi_ok) {
        return ThrowNapiError(env, "Unable to initialize image byte storage");
    }
    BitmapPixelsState *callbackState = state.release();
    napi_property_descriptor properties[] = {
        {"napiGetBitmapPixelsPtr", nullptr, NapiGetBitmapPixelsPtr, nullptr, nullptr, nullptr, napi_default,
         callbackState},
        {"napiReleaseBitmapPixelsPtr", nullptr, NapiReleaseBitmapPixelsPtr, nullptr, nullptr, nullptr, napi_default,
         callbackState},
        {"createSurfaceProducer", nullptr, NapiCreateSurfaceProducer, nullptr, nullptr, nullptr, napi_default,
         callbackState},
        {"drawSurfaceProducer", nullptr, NapiDrawSurfaceProducer, nullptr, nullptr, nullptr, napi_default,
         callbackState},
        {"releaseSurfaceProducer", nullptr, NapiReleaseSurfaceProducer, nullptr, nullptr, nullptr, napi_default,
         callbackState},
    };
    if (napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties) != napi_ok) {
        return ThrowNapiError(env, "Unable to export image byte functions");
    }
    return exports;
}
} // namespace

static napi_module NativeSijiaImageModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "sijia_image",
    .nm_priv = nullptr,
    .reserved = {0},
};

// 模块加载时注册 sijia_image。
extern "C" __attribute__((constructor)) void RegisterModule(void) {
    napi_module_register(&NativeSijiaImageModule);
}
