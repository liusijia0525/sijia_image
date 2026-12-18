//
//  SJImage.h
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import <Foundation/Foundation.h>
#import "SJImageLoader.h"

#if TARGET_OS_IPHONE
#import <Flutter/Flutter.h>
#else
#import <FlutterMacOS/FlutterMacOS.h>
#endif

NS_ASSUME_NONNULL_BEGIN

@interface SJImage : NSObject

/**
 * 单例
 */
+ (instancetype)shared;

/**
 * 注册图片加载器
 */
+ (void)registerLoadImageDelegate:(id<SJLoadImageDelegate>)delegate;

/**
 * 获取图片本地路径
 */
+ (void)registerGetImageLocalPathDelegate:(id<SJGetImageLocalPathDelegate>)delegate;

/**
 * 运行在主线程
 */
+ (void)runInMainThread:(dispatch_block_t)block;

/**
 * 运行在工作线程
 */
+ (void)runInWorkThread:(dispatch_block_t)block;

@end

NS_ASSUME_NONNULL_END
