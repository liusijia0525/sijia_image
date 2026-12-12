//
//  NSImage+Rotate.m
//  sijia_image
//
//  Created by Sijia on 2025/10/23.
//

#if TARGET_OS_OSX

#import "NSImage+Rotate.h"

@implementation NSImage (Rotate)

- (NSImage *)fixOrientation {
    CGImageRef cgImage = [self CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cgImage) return self;

    NSInteger orientation = 1; // 默认方向：Up
    return [self rotate:orientation];
}

- (NSImage *)rotate:(NSInteger)orientation {
    CGImageRef cgImage = [self CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cgImage) return self;

    CGSize size = CGSizeMake(CGImageGetWidth(cgImage), CGImageGetHeight(cgImage));
    NSImage *newImage = [[NSImage alloc] initWithSize:size];

    [newImage lockFocus];

    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    CGContextRef context = (CGContextRef)ctx.CGContext;

    // 默认 transform
    CGAffineTransform transform = CGAffineTransformIdentity;

    switch (orientation) {
        case 1: // Up
            break;
        case 3: // Down
            transform = CGAffineTransformTranslate(transform, size.width, size.height);
            transform = CGAffineTransformRotate(transform, M_PI);
            break;
        case 6: // Right
            transform = CGAffineTransformTranslate(transform, size.width, 0);
            transform = CGAffineTransformRotate(transform, M_PI_2);
            break;
        case 8: // Left
            transform = CGAffineTransformTranslate(transform, 0, size.height);
            transform = CGAffineTransformRotate(transform, -M_PI_2);
            break;
        default:
            break;
    }

    CGContextConcatCTM(context, transform);
    CGContextDrawImage(context, CGRectMake(0, 0, size.width, size.height), cgImage);

    [newImage unlockFocus];

    return newImage;
}

- (NSImage *)flipHorizontal {
    return [self imageRotatedByDegrees:0 flippedHorizontally:YES vertically:NO];
}

- (NSImage *)flipVertical {
    return [self imageRotatedByDegrees:0 flippedHorizontally:NO vertically:YES];
}

- (NSImage *)imageRotatedByRadians:(CGFloat)radians {
    return [self imageRotatedByDegrees:(radians * 180.0 / M_PI)];
}

- (NSImage *)imageRotatedByDegrees:(CGFloat)degrees {
    return [self imageRotatedByDegrees:degrees flippedHorizontally:NO vertically:NO];
}

#pragma mark - Internal

- (NSImage *)imageRotatedByDegrees:(CGFloat)degrees flippedHorizontally:(BOOL)hFlip vertically:(BOOL)vFlip {
    CGImageRef cgImage = [self CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cgImage) return self;

    CGSize size = CGSizeMake(CGImageGetWidth(cgImage), CGImageGetHeight(cgImage));
    NSImage *newImage = [[NSImage alloc] initWithSize:size];

    [newImage lockFocus];
    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    CGContextRef context = (CGContextRef)ctx.CGContext;

    // 平移到中心
    CGContextTranslateCTM(context, size.width / 2, size.height / 2);

    // 旋转
    CGContextRotateCTM(context, degrees * M_PI / 180.0);

    // 翻转
    CGContextScaleCTM(context, hFlip ? -1.0 : 1.0, vFlip ? -1.0 : 1.0);

    // 绘制图片（坐标原点在中心）
    CGContextDrawImage(context, CGRectMake(-size.width / 2, -size.height / 2, size.width, size.height), cgImage);

    [newImage unlockFocus];
    return newImage;
}

@end

#endif
