//
//  SJGetImageLocalPath.m
//  Runner
//
//  Created by Sijia on 2025/1/16.
//

#import "SJGetImageLocalPath.h"
#import <Flutter/Flutter.h>
#import <SDWebImage/SDWebImage.h>

@implementation SJGetImageLocalPath

- (void)request:(SJImageRequest *)request callback:(GetImageLocalPathCallback)callback {
    // Check
    if (callback == nil) {
        return;
    }
    if (request == nil) {
        callback(nil);
        return;
    }
    if (request.url == nil || request.url.length == 0) {
        callback(nil);
        return;
    }
    
    // Load
    if ([request.url hasPrefix:@"http"]) {
        // 1.网络图片
        NSURL *url = [NSURL URLWithString:request.url];
        SDWebImageOptions options = SDWebImageRetryFailed | SDWebImageWaitStoreCache;
        [[SDWebImageManager sharedManager] loadImageWithURL:url options:options context:nil progress:nil completed:^(UIImage *image, NSData *data, NSError *error, SDImageCacheType cacheType, BOOL finished, NSURL *imageURL) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *key = [[SDWebImageManager sharedManager] cacheKeyForURL:imageURL];
                NSString *path = [[SDImageCache sharedImageCache] cachePathForKey:key];
                callback(path);
            });
        }];
    } else if ([request.url hasPrefix:@"file://"]) {
        // 2.本地文件
        NSString *file = [request.url substringFromIndex:7];
        if (![file hasPrefix:@"/"]) {
            file = [NSString stringWithFormat:@"/%@", file];
        }
        if ([[NSFileManager defaultManager] fileExistsAtPath:file]) {
            callback(file);
        } else {
            NSLog(@"文件不存在, url=%@", request.url);
            callback(nil);
        }
    } else if ([request.url hasPrefix:@"asset://"]) {
        // 3.Native asset
        NSString *name = [request.url substringFromIndex:8];
        if ([name hasPrefix:@"/"]) {
            name = [name substringFromIndex:1];
        }
        NSString *path = [self lookupPathForName:name];
        callback(path);
    } else {
        // 4.Flutter asset
        NSString *path = [self lookupPathForAsset:request.url fromPackage:request.flutterPackageName];
        callback(path);
    }
}

- (NSString *)lookupPathForName:(NSString *)name {
    // Check parameters
    if (name == nil || name.length == 0) {
        return nil;
    }
    
    // Load
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:nil];
    if (path && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return path;
    }
    return nil;
}

- (NSString *)lookupPathForAsset:(NSString *)asset fromPackage:(NSString *)package {
    // Lookup
    NSString *key;
    if (package && package.length > 0) {
        key = [FlutterDartProject lookupKeyForAsset:asset fromPackage:package];
    } else {
        key = [FlutterDartProject lookupKeyForAsset:asset];
    }
    
    // Check
    NSString *path = [[NSBundle mainBundle] pathForResource:key ofType:nil];
    if (path == nil) {
        return nil;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return nil;
    }
    return path;
}
@end
