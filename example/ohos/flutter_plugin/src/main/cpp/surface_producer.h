#ifndef SIJIA_IMAGE_SURFACE_PRODUCER_H
#define SIJIA_IMAGE_SURFACE_PRODUCER_H

#include <cstddef>
#include <cstdint>
#include <memory>

struct NativeWindow;

namespace sijia_image {

// 只持有生产者端。已提交的缓冲归 surface 队列所有，直到 Flutter 的 GPU 消费者归还 release fence。
class SurfaceProducer {
public:
    static std::unique_ptr<SurfaceProducer> Create(uint64_t surfaceId, int32_t width, int32_t height,
                                                   int32_t &error);
    ~SurfaceProducer();
    bool Draw(const uint8_t *pixels, size_t length, uint32_t width, uint32_t height, size_t rowBytes,
              bool bgra, int32_t &error);

private:
    SurfaceProducer(NativeWindow *window, int32_t width, int32_t height);
    SurfaceProducer(const SurfaceProducer &) = delete;
    SurfaceProducer &operator=(const SurfaceProducer &) = delete;
    NativeWindow *window_;
    int32_t width_;
    int32_t height_;
};

} // namespace sijia_image
#endif
