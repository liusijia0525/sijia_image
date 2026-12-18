//
//  SJLoadImage.m
//  Runner
//
//  Created by Sijia on 2025/1/16.
//

#import "SJLoadImage.h"
#import <Flutter/Flutter.h>
#import <os/log.h>
#import <SDWebImage/SDWebImage.h>
#import <SDWebImageWebPCoder/SDWebImageWebPCoder.h>
#import <SDWebImageHEIFCoder/SDWebImageHEIFCoder.h>
#import <SDWebImageAVIFCoder/SDWebImageAVIFCoder.h>
#import <SDWebImagePDFCoder/SDWebImagePDFCoder.h>
#import <SDWebImageSVGCoder/SDWebImageSVGCoder.h>
#import <SDWebImageLottieCoder/SDWebImageLottieCoder.h>
#import <sijia_image/SJBitmapHelper.h>
#import <CoreGraphics/CoreGraphics.h>

@implementation SJLoadImage

- (void)request:(SJImageRequest *)request callback:(SJLoadImageCallback)callback {
    // Check
    if (callback == nil) {
        return;
    }
    if (request == nil) {
        callback([SJImageResponse failWithError:@"request is nil"]);
        return;
    }
    if (request.url == nil || request.url.length == 0) {
        callback([SJImageResponse failWithError:@"request.url is nil"]);
        return;
    }
    
    // Load
    if ([request.url hasPrefix:@"http"]) {
        // 1.网络图片
        NSURL *url = [NSURL URLWithString:request.url];
        [[SDWebImageManager sharedManager] loadImageWithURL:url options:SDWebImageRetryFailed context:nil progress:nil completed:^(UIImage *image, NSData *data, NSError *error, SDImageCacheType cacheType, BOOL finished, NSURL *imageURL) {
            if (image != nil) {
                if (image.sd_imageFormat == SDImageFormatSVG) {
                    NSData *data = UIImagePNGRepresentation(image);
                    image = [UIImage imageWithData:data];
                }
                [self _request:request image:image callback:callback];
            } else {
                callback([SJImageResponse failWithError:[error localizedDescription] ?: @"加载失败"]);
            }
        }];
    } else if ([request.url hasPrefix:@"file://"]) {
        // 2.本地文件
        // NSURL.path decodes percent escapes while retaining Unicode and literal
        // characters such as spaces, `#`, `+`, and `%` in the source filename.
        NSURL *fileURL = [NSURL URLWithString:request.url];
        NSString *file = fileURL.path;
        if ([[NSFileManager defaultManager] fileExistsAtPath:file]) {
            // 沿用 UIKit 的文件 scale，包括 @2x 等文件名约定。
            UIImage *image = [[UIImage alloc] initWithContentsOfFile:file];
            NSData *data = [[NSData alloc] initWithContentsOfFile:file];
            SDImageFormat format = [NSData sd_imageFormatForImageData:data];
            if (format == SDImageFormatGIF || format == SDImageFormatWebP) {
                // 保留动图全部帧，供纹理逐帧绘制。
                CGFloat scale = image ? image.scale : 1;
                image = [[SDImageCodersManager sharedManager] decodedImageWithData:data
                    options:@{SDImageCoderDecodeFirstFrameOnly: @NO,
                              SDImageCoderDecodeScaleFactor: @(scale)}];
            }
            [self _request:request image:image callback:callback];
        } else {
            callback([SJImageResponse failWithError:[NSString stringWithFormat:@"文件不存在, url=%@", request.url]]);
        }
    } else if ([request.url hasPrefix:@"asset://"]) {
        // 3.Native asset
        NSString *name = [request.url substringFromIndex:8];
        if ([name hasPrefix:@"/"]) {
            name = [name substringFromIndex:1];
        }
        UIImage *image = [self _imageNamed:name request:request];
        [self _request:request image:image callback:callback];
    } else {
        // 4.Flutter asset
        NSString *key = [self _lookupKeyForAsset:request.url fromPackage:request.flutterPackageName];
        UIImage *image = [self _imageNamed:key request:request];
        [self _request:request image:image callback:callback];
    }
}

- (void)cancel:(nonnull SJImageRequest *)request {
    // 只记录释放。下载本身很快，这里不中断正在进行的 SDWebImage 请求。
    os_log_with_type(
        OS_LOG_DEFAULT,
        OS_LOG_TYPE_DEFAULT,
        "[SJLoadImage] cancel requestId=%{public}@ url=%{public}@",
        request.requestId ?: @"",
        request.url ?: @""
    );
}

- (void)_request:(SJImageRequest *)request image:(UIImage *)image callback:(SJLoadImageCallback)callback {
    if (image) {
        // GIF or WebP
        if (image.sd_imageFormat == SDImageFormatGIF || image.sd_imageFormat == SDImageFormatWebP) {
            NSArray<SDImageFrame *> *frames = [SDImageCoderHelper framesFromAnimatedImage:image];
            if (frames != nil && frames.count > 0) {
                NSMutableArray<SJImageFrame *> *array = [NSMutableArray new];
                for (int i = 0; i < frames.count; i++) {
                    SDImageFrame *frame = frames[i];
                    UIImage *resized = [self _resizedImage:frame.image request:request];
                    [array addObject:[[SJImageFrame alloc] initWithImage:resized duration:frame.duration]];
                }
                callback([SJImageResponse successWithMultiFrameImage:array loopCount:image.sd_imageLoopCount]);
                return;
            }
        }
        
        // 单帧
        callback([SJImageResponse successWithImage:[self _resizedImage:image request:request]]);
        return;
    }
    
    // 失败
    callback([SJImageResponse failWithError:[NSString stringWithFormat:@"加载失败, url=%@", request.url]]);
}

- (UIImage *)_resizedImage:(UIImage *)image request:(SJImageRequest *)request {
    CGImageRef source = image.CGImage;
    if (source == NULL) {
        return image;
    }
    size_t sourceWidth = CGImageGetWidth(source);
    size_t sourceHeight = CGImageGetHeight(source);
    CGFloat ratio = 1.0;
    if (request.width > 0) {
        ratio = MIN(ratio, (CGFloat)request.width / (CGFloat)sourceWidth);
    }
    if (request.height > 0) {
        ratio = MIN(ratio, (CGFloat)request.height / (CGFloat)sourceHeight);
    }
    if (ratio >= 1.0) {
        return image;
    }
    size_t targetWidth = MAX((size_t)1, (size_t)llround((CGFloat)sourceWidth * ratio));
    size_t targetHeight = MAX((size_t)1, (size_t)llround((CGFloat)sourceHeight * ratio));
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, targetWidth, targetHeight, 8, 0,
                                                   colorSpace,
                                                   kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (context == NULL) {
        return image;
    }
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, CGRectMake(0, 0, targetWidth, targetHeight), source);
    CGImageRef resizedRef = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (resizedRef == NULL) {
        return image;
    }
    UIImage *resized = [UIImage imageWithCGImage:resizedRef scale:1.0 orientation:image.imageOrientation];
    CGImageRelease(resizedRef);
    return resized;
}

- (UIImage *)_imageNamed:(NSString *)named request:(SJImageRequest *)request {
    // Check parameters
    if (named == nil || named.length == 0) {
        return nil;
    }
    
    // Load
    NSString *path = [[NSBundle mainBundle] pathForResource:named ofType:nil];
    if (path && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSData *data = [[NSData alloc] initWithContentsOfFile:path];
        if (data.length > 0) {
            SDImageFormat format = [NSData sd_imageFormatForImageData:data];
            if (format == SDImageFormatGIF || format == SDImageFormatWebP) {
                UIImage *image = [[SDImageCodersManager sharedManager] decodedImageWithData:data
                    options:@{SDImageCoderDecodeFirstFrameOnly: @NO}];
                return image;
            } else if ([[named lowercaseString] hasSuffix:@".svg"]) {
                UIImage *image = [[SDImageSVGCoder sharedCoder] decodedImageWithData:data options:nil];
                NSData *data = UIImagePNGRepresentation(image);
                return [UIImage imageWithData:data];
            } else {
                UIImage *image = [UIImage imageWithData:data];
                return image;
            }
        }
    }
    return nil;
}

- (NSString *)_lookupKeyForAsset:(NSString *)asset fromPackage:(NSString *)package {
    // Lookup
    NSString *key;
    if (package && package.length > 0) {
        key = [FlutterDartProject lookupKeyForAsset:asset fromPackage:package];
    } else {
        key = [FlutterDartProject lookupKeyForAsset:asset];
    }
    
    // Check
    NSString *path = [[NSBundle mainBundle] pathForResource:key ofType:nil];
    if (path == nil) {
        return nil;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return nil;
    }
    return key;
}

@end
