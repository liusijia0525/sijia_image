//
//  SJBitmapHelper.h
//  sijia_image
//
//  Created by Sijia on 2023/11/15.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, SJBitmapPixelFormat) {
    /**
     * Unknown
     */
    SJBitmapPixelFormatUnknown = 0,
    /**
     * RGBA
     */
    SJBitmapPixelFormatRGBA,
    /**
     * BGRA
     */
    SJBitmapPixelFormatBGRA,
    /**
     * ABGR
     */
    SJBitmapPixelFormatABGR,
    /**
     * ARGB
     */
    SJBitmapPixelFormatARGB,
};


@interface SJBitmapHelper : NSObject

/// 创建的 CGImage 由调用方持有，使用后必须 CGImageRelease。
+ (CGImageRef _Nullable)createBGRAFormatImageFromImageRef:(CGImageRef)cgImage CF_RETURNS_RETAINED;

+ (SJBitmapPixelFormat)pixelFormatOfImageRef:(CGImageRef)cgImageRef;

@end

NS_ASSUME_NONNULL_END
