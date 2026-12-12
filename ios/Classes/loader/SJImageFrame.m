//
//  SJImageFrame.m
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import "SJImageFrame.h"

@implementation SJImageFrame

- (instancetype)initWithImage:(UIImage *)image duration:(NSTimeInterval)duration {
    self = [super init];
    if (self) {
        _image = image;
        _duration = duration;
    }
    return self;
}

@end
