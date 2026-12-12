//
//  SJImageFrame.h
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SJImageFrame : NSObject

@property (nonatomic, strong, readonly) UIImage *image;
@property (nonatomic, assign, readonly) NSTimeInterval duration;

- (instancetype)initWithImage:(UIImage *)image duration:(NSTimeInterval)duration;

@end

NS_ASSUME_NONNULL_END
