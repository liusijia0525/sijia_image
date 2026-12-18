//
//  SJImageTexture.m
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import "SJImageTexture.h"
#import "SJImage.h"
#include <math.h>
#include <limits.h>

@interface SJImageTexture()

/**
 * Flutter Texture Registry
 */
@property (nonatomic, weak) NSObject<FlutterTextureRegistry> *textureRegistry;

/**
 * Flutter Texture
 */
@property (nonatomic, assign) int64_t textureId;
@property (nonatomic, assign) int64_t textureWidth;
@property (nonatomic, assign) int64_t textureHeight;
@property (nonatomic, assign) CVPixelBufferRef texturePixelBufferRef;
@property (nonatomic, strong) NSLock *drawLock;

/**
 * Dispose
 */
@property (atomic, assign) BOOL isDisposed;

@end

@implementation SJImageTexture

#pragma mark - init

- (nullable instancetype)initWithTextureRegistry:(NSObject<FlutterTextureRegistry> *)textureRegistry
                                       viewWidth:(NSInteger)viewWidth
                                      viewHeight:(NSInteger)viewHeight
                                     bitmapWidth:(NSInteger)bitmapWidth
                                    bitmapHeight:(NSInteger)bitmapHeight
                                           scale:(CGFloat)scale {
    self = [super init];
    if (self) {
        // Check
        if (textureRegistry == nil || bitmapWidth <= 0 || bitmapHeight <= 0 ||
            viewWidth < 0 || viewHeight < 0 || !isfinite(scale) || scale <= 0) {
            return nil;
        }
        
        // Texture Scale
        CGFloat textureScale = scale;
        if (textureScale >= 1.0 && bitmapWidth > 120 && bitmapHeight > 120) { // 120以下的图片，不压缩
            CGFloat w = (CGFloat) viewWidth / (CGFloat) bitmapWidth;
            CGFloat h = (CGFloat) viewHeight / (CGFloat) bitmapHeight;
            textureScale = MAX(w, h);
            if (textureScale <= 0) {
                textureScale = 1.0;
            }
            if (textureScale > 1.0) {
                textureScale = 1.0;
            }
        }
        CGFloat textureWidth = textureScale * bitmapWidth;
        CGFloat textureHeight = textureScale * bitmapHeight;
        if (!isfinite(textureWidth) || !isfinite(textureHeight) ||
            textureWidth < 1 || textureHeight < 1 ||
            textureWidth > INT_MAX || textureHeight > INT_MAX) {
            return nil;
        }
        self.textureWidth = (int64_t)textureWidth;
        self.textureHeight = (int64_t)textureHeight;
        
        // Lock
        self.drawLock = [[NSLock alloc] init];
        
        // Dispose
        self.isDisposed = NO;
        // 向 Flutter 注册。
        self.textureRegistry = textureRegistry;
        self.textureId = [textureRegistry registerTexture:self];
    }
    return self;
}

- (BOOL)isInBackground {
    if (self.getBackgroundState) {
        return self.getBackgroundState();
    }
    return NO;
}

#pragma mark - dispose

- (void)dispose:(BOOL)unregisterTexture {
    @try {
        [self.drawLock lock];
        // 释放标记
        self.isDisposed = YES;
        // 释放纹理
        if (self.texturePixelBufferRef) {
            CVPixelBufferRelease(self.texturePixelBufferRef);
            self.texturePixelBufferRef = nil;
        }
        // 注销纹理
        if (self.textureRegistry && unregisterTexture) {
            [self.textureRegistry unregisterTexture:self.textureId];
            self.textureRegistry = nil;
        }
    } @catch (NSException *exception) {
        NSLog(@"SJImage:: SJImageTexture: dispose() exception=%@", exception);
    } @finally {
        [self.drawLock unlock];
    }
}

#pragma mark - draw

- (void)draw:(SJImageResponse *)image completion:(on_draw_completion)completion {
    if (image.image) {
        [self _drawSingleFrame:image.image completion:completion];
    } else if (image.multiFrameImage && image.multiFrameImage.count > 0) {
        [self _drawMultiFrame:image.multiFrameImage
                        index:0
                    loopCount:0
                 maxLoopCount:image.multiFrameLoopCount
                   completion:completion];
    } else if (completion) {
        [SJImage runInMainThread:^{ completion(NO); }];
    }
}

- (void)_drawSingleFrame:(NSImage *)image completion:(on_draw_completion)completion {
    if ([self isInBackground]) {
        if (completion) {
            [SJImage runInMainThread:^{ completion(NO); }];
        }
        return;
    }
    [SJImage runInWorkThread:^{
        BOOL ok = NO;
        @try {
            [self.drawLock lock];
            // 已停止
            if (!self.isDisposed && ![self isInBackground] && self.textureRegistry) {
                // 创建下一帧
                CVPixelBufferRef next = [self createPixelBufferForImage:image];
                if (next) {
                    // 释放上一帧
                    if (self.texturePixelBufferRef) {
                        CVPixelBufferRelease(self.texturePixelBufferRef);
                    }
                    // 通知更新
                    self.texturePixelBufferRef = next;
                    [self.textureRegistry textureFrameAvailable:self.textureId];
                    ok = YES;
                }
            }
        } @catch (NSException *exception) {
            NSLog(@"SJImage:: SJImageTexture: draw() exception=%@", exception);
        } @finally {
            [self.drawLock unlock];
        }
        if (completion) {
            [SJImage runInMainThread:^{ completion(ok); }];
        }
    }];
}

- (void)_drawMultiFrame:(NSArray<SJImageFrame *> *)list
                  index:(NSUInteger)index
              loopCount:(NSUInteger)loopCount
           maxLoopCount:(NSUInteger)maxLoopCount
             completion:(on_draw_completion)completion {
    // 已停止
    if (self.isDisposed) {
        if (completion) {
            [SJImage runInMainThread:^{ completion(NO); }];
        }
        return;
    }
    
    // 循环次数
    if (index >= list.count) {
        index = 0;
        loopCount++;
        if (maxLoopCount > 0 && loopCount > maxLoopCount) {
            return;
        }
    }
    
    // 绘制当前帧
    SJImageFrame *frame = list[index];
    [self _drawSingleFrame:frame.image completion:completion];
    
    // 下一帧
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(frame.duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self _drawMultiFrame:list index:(index+1) loopCount:loopCount maxLoopCount:maxLoopCount completion:nil];
    });
}

#pragma mark - <FlutterTexture>

/**
 * Copy the contents of the texture into a `CVPixelBuffer`.
 */
- (CVPixelBufferRef _Nullable)copyPixelBuffer {
    @try {
        [self.drawLock lock];
        return self.texturePixelBufferRef ? CVPixelBufferRetain(self.texturePixelBufferRef) : NULL;
    } @catch (NSException *exception) {
        NSLog(@"SJImage:: SJImageTexture: copyPixelBuffer() exception=%@", exception);
    } @finally {
        [self.drawLock unlock];
    }
    return NULL;
}

/**
 * Called when the texture is unregistered.
 *
 * Called on the raster thread.
 */
- (void)onTextureUnregistered:(NSObject<FlutterTexture>*)texture {
    
}

#pragma mark -

- (CVPixelBufferRef)createPixelBufferForImage:(NSImage *)image {
    // NSImage 按实际目标区域取图，避免 CGRectZero 选择到空的 representation。
    if (image == nil || image.size.width <= 0 || image.size.height <= 0) {
        return NULL;
    }
    NSRect proposedRect = NSMakeRect(0, 0, image.size.width, image.size.height);
    CGImageRef imageRef = [image CGImageForProposedRect:&proposedRect context:nil hints:nil];
    if (imageRef == NULL || self.textureWidth <= 0 || self.textureHeight <= 0) {
        return NULL;
    }
    
    size_t width = self.textureWidth; // CGImageGetWidth(imageRef);
    size_t height = self.textureHeight; // CGImageGetHeight(imageRef);
    
    NSDictionary *options = @{
        (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey : @{},
        (__bridge NSString *)kCVPixelBufferCGImageCompatibilityKey: @NO,
        (__bridge NSString *)kCVPixelBufferCGBitmapContextCompatibilityKey: @NO
    };
    
    CVPixelBufferRef pixelBufferRef = NULL;
    CVReturn status = CVPixelBufferCreate(kCFAllocatorDefault,
                                          width,
                                          height,
                                          kCVPixelFormatType_32BGRA,
                                          (__bridge CFDictionaryRef) options,
                                          &pixelBufferRef);
    
    if (status != kCVReturnSuccess || pixelBufferRef == NULL) {
        if (pixelBufferRef) {
            CVPixelBufferRelease(pixelBufferRef);
        }
        return NULL;
    }
    
    //
    if (CVPixelBufferLockBaseAddress(pixelBufferRef, 0) != kCVReturnSuccess) {
        CVPixelBufferRelease(pixelBufferRef);
        return NULL;
    }
    
    void *pixelBufferData = CVPixelBufferGetBaseAddress(pixelBufferRef);
    CGColorSpaceRef rgbColorSpace = CGColorSpaceCreateDeviceRGB();
    
    CGContextRef context = NULL;
    if (rgbColorSpace != NULL) {
        size_t bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBufferRef);
        CGBitmapInfo bitmapInfo = (CGBitmapInfo)kCGBitmapByteOrder32Host | (CGBitmapInfo)kCGImageAlphaPremultipliedFirst;
        context = CGBitmapContextCreate(pixelBufferData,
                                        width,
                                        height,
                                        8,
                                        bytesPerRow,
                                        rgbColorSpace,
                                        bitmapInfo);
    }
    if (context == NULL) {
        if (rgbColorSpace) {
            CGColorSpaceRelease(rgbColorSpace);
        }
        CVPixelBufferUnlockBaseAddress(pixelBufferRef, 0);
        CVPixelBufferRelease(pixelBufferRef);
        return NULL;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), imageRef);
    
    CGColorSpaceRelease(rgbColorSpace);
    CGContextRelease(context);
    
    CVPixelBufferUnlockBaseAddress(pixelBufferRef, 0);
    
    return pixelBufferRef;
}

@end
