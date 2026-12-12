//
//  SJImage.m
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import "SJImage.h"

@interface SJImage()

@property (nonatomic, strong) dispatch_queue_t drawImageQueue;

@end

@implementation SJImage

/**
 * 单例
 */
+ (instancetype)shared {
    static SJImage *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instance = [[[self class] alloc] init];
        instance.drawImageQueue = dispatch_queue_create("com.sijia.flutter.sijia_image", NULL);
    });
    return instance;
}

/**
 * 注册图片加载器
 */
+ (void)registerLoadImageDelegate:(id<SJLoadImageDelegate>)delegate {
    [SJImageLoader shared].loadImageDelegate = delegate;
}

/**
 * 获取图片本地路径
 */
+ (void)registerGetImageLocalPathDelegate:(id<SJGetImageLocalPathDelegate>)delegate {
    [SJImageLoader shared].getImageLocalPathDelegate = delegate;
}

/**
 * 运行在主线程
 */
+ (void)runInMainThread:(dispatch_block_t)block {
    if (block) {
        if (NSThread.isMainThread) {
            block();
        } else {
            dispatch_sync(dispatch_get_main_queue(), block);
        }
    }
}

/**
 * 运行在工作线程
 */
+ (void)runInWorkThread:(dispatch_block_t)block {
    if (block) {
        if (strcmp(dispatch_queue_get_label(DISPATCH_CURRENT_QUEUE_LABEL),
                   dispatch_queue_get_label([SJImage shared].drawImageQueue)) == 0) {
            block();
        } else {
            dispatch_async([SJImage shared].drawImageQueue, block);
        }
    }
}

@end
