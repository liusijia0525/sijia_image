//
//  SJImageResponse.h
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import <Foundation/Foundation.h>
#import "SJImageFrame.h"

NS_ASSUME_NONNULL_BEGIN

@interface SJImageResponse : NSObject

/**
 * 异常
 */
@property (nonatomic, copy, readonly) NSString *error;

/**
 * 单帧图片
 */
@property (nonatomic, strong, readonly) NSImage *image;

/**
 * 多帧图片
 */
@property (nonatomic, strong, readonly) NSArray<SJImageFrame *> *multiFrameImage;
@property (nonatomic, assign, readonly) NSUInteger               multiFrameLoopCount;

/**
 * 失败
 */
+ (id)failWithError:(NSString *)error;

/**
 * 成功（单图）
 */
+ (id)successWithImage:(NSImage *)image;

/**
 * 成功（多帧）
 */
+ (id)successWithMultiFrameImage:(NSArray<SJImageFrame *> *)multiFrame
                       loopCount:(NSUInteger)loopCount;


@end

NS_ASSUME_NONNULL_END
