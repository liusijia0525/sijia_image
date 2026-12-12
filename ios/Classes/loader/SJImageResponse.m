//
//  SJImageResponse.m
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import "SJImageResponse.h"
#import "UIImage+Rotate.h"

@interface SJImageResponse()

/**
 * 异常
 */
@property (nonatomic, copy) NSString *error;

/**
 * 单帧图片
 */
@property (nonatomic, strong) UIImage *image;

/**
 * 多帧图片
 */
@property (nonatomic, strong) NSArray<SJImageFrame *> *multiFrameImage;
@property (nonatomic, assign) NSUInteger               multiFrameLoopCount;

@end

@implementation SJImageResponse

/**
 * 失败
 */
+ (id)failWithError:(NSString *)error {
    SJImageResponse *response = [[SJImageResponse alloc] init];
    response.error = error;
    return response;
}

/**
 * 成功（单图）
 */
+ (id)successWithImage:(UIImage *)image {
    SJImageResponse *response = [[SJImageResponse alloc] init];
    response.image = [image fixOrientation];
    return response;
}

/**
 * 成功（多帧）
 */
+ (id)successWithMultiFrameImage:(NSArray<SJImageFrame *> *)multiFrame
                       loopCount:(NSUInteger)loopCount {
    SJImageResponse *response = [[SJImageResponse alloc] init];
    response.multiFrameImage = multiFrame;
    response.multiFrameLoopCount = loopCount;
    return response;
}

@end
