//
//  SJImageTexture.h
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import <Foundation/Foundation.h>
#import "SJImageResponse.h"

#if TARGET_OS_IPHONE
#import <Flutter/Flutter.h>
#else
#import <FlutterMacOS/FlutterMacOS.h>
#endif

NS_ASSUME_NONNULL_BEGIN

typedef void (^on_draw_completion)(BOOL ok);

@interface SJImageTexture : NSObject<FlutterTexture>

@property (nonatomic, assign, readonly) int64_t textureId;
@property (nonatomic, assign, readonly) int64_t textureWidth;
@property (nonatomic, assign, readonly) int64_t textureHeight;

/// 插件在首次 draw 前设置；只捕获可跨线程读取的值状态。
@property (nonatomic, copy, nullable) BOOL (^getBackgroundState)(void);

/// 非法尺寸或 scale 返回 nil，且不注册 Flutter 纹理。
- (nullable instancetype)initWithTextureRegistry:(NSObject<FlutterTextureRegistry> *)textureRegistry
                                       viewWidth:(NSInteger)viewWidth
                                      viewHeight:(NSInteger)viewHeight
                                     bitmapWidth:(NSInteger)bitmapWidth
                                    bitmapHeight:(NSInteger)bitmapHeight
                                           scale:(CGFloat)scale;

#pragma mark - dispose
- (void)dispose:(BOOL)unregisterTexture;

#pragma mark - draw
- (void)draw:(SJImageResponse *)image completion:(on_draw_completion)completion;

@end

NS_ASSUME_NONNULL_END
