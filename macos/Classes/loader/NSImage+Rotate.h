//
//  NSImage+Rotate.h
//  sijia_image
//
//  Created by Sijia on 2025/10/23.
//

#if TARGET_OS_OSX

#import <AppKit/AppKit.h>
#import <Cocoa/Cocoa.h>

@interface NSImage (Rotate)

/// 修复图片方向（从相机或外部图片读取）
- (NSImage *)fixOrientation;

/// 按指定方向旋转
- (NSImage *)rotate:(NSInteger)orientation;

/// 水平翻转
- (NSImage *)flipHorizontal;

/// 垂直翻转
- (NSImage *)flipVertical;

/// 按弧度旋转
- (NSImage *)imageRotatedByRadians:(CGFloat)radians;

/// 按角度旋转
- (NSImage *)imageRotatedByDegrees:(CGFloat)degrees;

@end

#endif
