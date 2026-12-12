//
//  SJImageLoader.m
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import "SJImageLoader.h"

@implementation SJImageLoader

+ (instancetype)shared {
    static SJImageLoader *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instance = [[[self class] alloc] init];
    });
    return instance;
}

@end
