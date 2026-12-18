//
//  SJImagePlugin.m
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import "SJImagePlugin.h"
#import "SJImage.h"
#import "SJImageLoader.h"
#import "SJImageTextureManager.h"
#import "SJImageBytesManager.h"
#import <sijia_base_kit/SJFlutterLifecycle.h>
#include <math.h>

@interface SJImagePlugin()

/**
 * Flutter Texture Registry
 */
@property (nonatomic, weak) NSObject<FlutterTextureRegistry> *textureRegistry;

/**
 * Plugin ID
 */
@property (nonatomic, strong, readonly) NSString *pluginId;

/**
 * 请求管理
 */
@property (nonatomic, strong, readonly) NSMutableDictionary<NSString *, SJImageRequest *> *requestManager;

/**
 * 纹理管理
 */
@property (nonatomic, strong, readonly) SJImageTextureManager *imageTextureManager;

/**
 * 图片管理
 */
@property (nonatomic, strong, readonly) SJImageBytesManager *imageBytesManager;

/// 以下来源状态在主线程更新，App 状态与当前 Dart 引擎的暂停提示互不覆盖。
@property (nonatomic, strong) SJFlutterLifecycle *lifecycle;
@property (atomic, assign) BOOL isAppInBackground;
@property (atomic, assign) BOOL isDartInBackground;

/// 返回的 CGImage 始终由调用方持有 +1，使用后必须 CGImageRelease。
+ (CGImageRef _Nullable)copyFlutterImageRef:(CGImageRef _Nullable)imageRef CF_RETURNS_RETAINED;

@end

@implementation SJImagePlugin

#pragma mark - <FlutterPlugin>

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
    SJImagePlugin *instance = [[SJImagePlugin alloc] initWithRegistrar:registrar];
    FlutterMethodChannel *methodChannel = [FlutterMethodChannel methodChannelWithName:@"com.sijia.flutter/ImageMethodChannel" binaryMessenger:[registrar messenger]];
    [registrar addMethodCallDelegate:instance channel:methodChannel];
    [registrar publish:instance];
}

+ (SJImagePlugin *)getImagePluginForEngine:(FlutterEngine *)engine {
    NSObject *value = [engine valuePublishedByPlugin:@"SJImagePlugin"];
    if (value && [value isKindOfClass:[SJImagePlugin class]]) {
        SJImagePlugin *plugin = (SJImagePlugin *)value;
        return plugin;
    }
    return nil;
}

+ (void)clear:(FlutterEngine *)engine {
    SJImagePlugin *plugin =  [SJImagePlugin getImagePluginForEngine:engine];
    if (plugin) {
        [plugin.requestManager removeAllObjects];
        [[plugin imageTextureManager] clear:YES];
        [[plugin imageBytesManager] clear];
    }
}

#pragma mark - 实例

- (void)dealloc {
    NSLog(@"dealloc:: %@", NSStringFromClass([self class]));
    [self.imageTextureManager clear:NO];
    [self.imageBytesManager clear];
}

- (id)initWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    self = [super init];
    if (self) {
        /**
         * Flutter Texture Registry
         */
        _textureRegistry = [registrar textures];
        
        /**
         * Plugin ID
         */
        _pluginId = [[NSUUID UUID] UUIDString];
        
        /**
         * 请求管理
         */
        _requestManager = [NSMutableDictionary dictionary];
        
        /**
         * 纹理管理
         */
        _imageTextureManager = [[SJImageTextureManager alloc] initWithPluginId:self.pluginId];
        
        /**
         * 图片管理
         */
        _imageBytesManager = [[SJImageBytesManager alloc] initWithPluginId:self.pluginId];

        // 初始状态同步完成前暂停；后台创建的引擎也不会短暂放行请求。
        _isAppInBackground = YES;
        _isDartInBackground = NO;
        __weak SJImagePlugin *weakSelf = self;
        _lifecycle = [[SJFlutterLifecycle alloc] initWithAppBackgroundListener:^(BOOL appInBackground) {
            SJImagePlugin *plugin = weakSelf;
            if (!plugin) return;
            plugin.isAppInBackground = appInBackground;
        } pageLifecycleListener:nil];
        [_lifecycle onAttachedToEngine:registrar];
    }
    return self;
}

- (void)detachFromEngineForRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
    if (![self.lifecycle isCurrentEngineBinding:registrar]) return;
    [self.lifecycle onDetachedFromEngine:registrar];
    [self.requestManager removeAllObjects];
    [self.imageTextureManager clear:YES];
    [self.imageBytesManager clear];
    self.textureRegistry = nil;
}

#pragma mark - Background State

- (BOOL)isInBackground {
    return self.isAppInBackground || self.isDartInBackground;
}

#pragma mark - Flutter call

- (void)handleMethodCall:(FlutterMethodCall*)call result:(FlutterResult)result {
    if ([@"preload" isEqualToString:call.method]) {
        // Arguments
        NSString *requestId = [SJArgumentParser getStringFromArgs:call.arguments key:@"requestId" value:@""];
        NSString *url = [SJArgumentParser getStringFromArgs:call.arguments key:@"url" value:@""];
        NSInteger width = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"width" value:0];
        NSInteger height = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"height" value:0];
        CGFloat scale = [SJArgumentParser getFloatFromArgs:call.arguments key:@"scale" value:1.0];
        NSString *package = [SJArgumentParser getStringFromArgs:call.arguments key:@"package" value:@""];
        
        // Check
        if (requestId.length == 0) {
            NSLog(@"SJImage:: SJImagePlugin: preload(), requestId is null");
            result(@(NO));
            return;
        }
        if (url == nil || url.length == 0) {
            NSLog(@"SJImage:: SJImagePlugin: preload(), url is null");
            result(@(NO));
            return;
        }
        
        // Request
        SJImageRequest *request = [[SJImageRequest alloc] init];
        request.pluginId = self.pluginId;
        request.requestId = requestId;
        request.url = url;
        request.width = width;
        request.height = height;
        request.scale = scale;
        request.flutterPackageName = package;
        NSLog(@"SJImage:: SJImagePlugin: preload(), url=%@", url);
        
        // Load
        if ([SJImageLoader shared].loadImageDelegate == nil) {
            NSLog(@"SJImage:: SJImagePlugin: preload(), loadImageDelegate is null");
            result(@(NO));
            return;
        }
        __block BOOL replied = NO;
        [[SJImageLoader shared].loadImageDelegate request:request callback:^(SJImageResponse *response) {
            [SJImage runInMainThread:^{
                if (replied) {
                    return;
                }
                replied = YES;
                result([NSNumber numberWithBool:response != nil && response.error == nil]);
            }];
        }];
    } else if ([@"getImageLocalPath" isEqualToString:call.method]) {
        // Arguments
        NSString *requestId = [SJArgumentParser getStringFromArgs:call.arguments key:@"requestId" value:@""];
        NSString *url = [SJArgumentParser getStringFromArgs:call.arguments key:@"url" value:@""];
        NSInteger width = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"width" value:0];
        NSInteger height = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"height" value:0];
        CGFloat scale = [SJArgumentParser getFloatFromArgs:call.arguments key:@"scale" value:1.0];
        NSString *package = [SJArgumentParser getStringFromArgs:call.arguments key:@"package" value:@""];
        
        // Check
        if (requestId.length == 0) {
            result(@{@"error": @"requestId is null."});
            return;
        }
        if (url == nil || url.length == 0) {
            result(@{@"error": @"url is null."});
            return;
        }
        
        // Request
        SJImageRequest *request = [[SJImageRequest alloc] init];
        request.pluginId = self.pluginId;
        request.requestId = requestId;
        request.url = url;
        request.width = width;
        request.height = height;
        request.scale = scale;
        request.flutterPackageName = package;
        
        // Load
        if ([SJImageLoader shared].getImageLocalPathDelegate == nil) {
            result(@{@"error": @"getImageLocalPathDelegate is nil"});
            return;
        }
        __block BOOL replied = NO;
        [[SJImageLoader shared].getImageLocalPathDelegate request:request callback:^(NSString *path) {
            [SJImage runInMainThread:^{
                if (replied) {
                    return;
                }
                replied = YES;
                // 缺失文件是正常结果；字典中不能直接放入 nil。
                result(@{@"path": [path isKindOfClass:NSString.class] ? path : @""});
            }];
        }];
    } else if ([@"requestImageTexture" isEqualToString:call.method] || [@"requestImageBytes" isEqualToString:call.method]) {
        if ([self isInBackground]) {
            result(@{@"error": @"app is in background."});
            return;
        }
        
        // Arguments
        NSString *requestId = [SJArgumentParser getStringFromArgs:call.arguments key:@"requestId" value:@""];
        NSString *url = [SJArgumentParser getStringFromArgs:call.arguments key:@"url" value:@""];
        NSInteger width = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"width" value:0];
        NSInteger height = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"height" value:0];
        CGFloat scale = [SJArgumentParser getFloatFromArgs:call.arguments key:@"scale" value:1.0];
        NSString *package = [SJArgumentParser getStringFromArgs:call.arguments key:@"package" value:@""];
        
        // Check
        if (requestId.length == 0) {
            result(@{@"error": @"requestId is null."});
            return;
        }
        if (url == nil || url.length == 0) {
            result(@{@"error": @"url is null."});
            return;
        }
        if (!isfinite(scale) || scale <= 0 || width < 0 || height < 0) {
            result(@{@"error": @"Invalid image size or scale."});
            return;
        }
        
        // Request
        SJImageRequest *request = [[SJImageRequest alloc] init];
        request.pluginId = self.pluginId;
        request.requestId = requestId;
        request.url = url;
        request.width = width;
        request.height = height;
        request.scale = scale;
        request.flutterPackageName = package;
        //NSLog(@"SJImage:: SJImagePlugin: requestImage() 111 url=%@", url);
        
        // Load
        if ([SJImageLoader shared].loadImageDelegate == nil) {
            result(@{@"error": @"loadImageDelegate is nil"});
            return;
        }
        self.requestManager[requestId] = request;
        __weak SJImagePlugin *weakSelf = self;
        __block BOOL responseReceived = NO;
        __block BOOL replied = NO;
        FlutterResult complete = ^(id value) {
            [SJImage runInMainThread:^{
                if (replied) {
                    return;
                }
                replied = YES;
                SJImagePlugin *plugin = weakSelf;
                if (plugin.requestManager[requestId] == request) {
                    [plugin.requestManager removeObjectForKey:requestId];
                }
                result(value);
            }];
        };
        [[SJImageLoader shared].loadImageDelegate request:request callback:^(SJImageResponse *response) {
            [SJImage runInMainThread:^{
                if (responseReceived) {
                    return;
                }
                responseReceived = YES;
                SJImagePlugin *plugin = weakSelf;
                if (plugin == nil) {
                    complete(@{@"error": @"Image plugin is detached."});
                } else if ([plugin isInBackground]) {
                    // 加载期间进入后台时，bytes 与 texture 都不再转换或创建资源。
                    complete(@{@"error": @"app is in background."});
                } else if ([@"requestImageTexture" isEqualToString:call.method]) {
                    [plugin onRequestImageTexture:request success:response result:complete];
                } else {
                    [plugin onRequestImageBytes:request success:response result:complete];
                }
            }];
        }];
    } else if ([@"releaseImageTexture" isEqualToString:call.method] || [@"releaseImageBytes" isEqualToString:call.method]) {
        // Arguments
        NSString *requestId = [SJArgumentParser getStringFromArgs:call.arguments key:@"requestId" value:@""];
        NSString *url = [SJArgumentParser getStringFromArgs:call.arguments key:@"url" value:@""];
        NSInteger width = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"width" value:0];
        NSInteger height = [SJArgumentParser getIntegerFromArgs:call.arguments key:@"height" value:0];
        CGFloat scale = [SJArgumentParser getFloatFromArgs:call.arguments key:@"scale" value:1.0];
        NSString *package = [SJArgumentParser getStringFromArgs:call.arguments key:@"package" value:@""];
        
        // Check
        if (requestId.length == 0) {
            result(@{@"error": @"requestId is null."});
            return;
        }
        
        // Request
        SJImageRequest *request = [[SJImageRequest alloc] init];
        request.pluginId = self.pluginId;
        request.requestId = requestId;
        request.url = url;
        request.width = width;
        request.height = height;
        request.scale = scale;
        request.flutterPackageName = package;
        //NSLog(@"SJImage:: SJImagePlugin: releaseImage() 222 url=%@", url);
        
        // release
        [self.requestManager removeObjectForKey:requestId];
        if ([@"releaseImageTexture" isEqualToString:call.method]) {
            [self.imageTextureManager removeImageTextureForKey:request];
        } else if ([@"releaseImageBytes" isEqualToString:call.method]) {
            [self.imageBytesManager removeImageBytesForKey:request];
        }
        // 先移除本轮资源；外部 cancel 可能同步回调并开始同 ID 的新请求。
        if ([SJImageLoader shared].loadImageDelegate) {
            [[SJImageLoader shared].loadImageDelegate cancel:request];
        }
        
        // result
        result(@{@"success": @(true)});
    } else if ([@"setAppInBackground" isEqualToString:call.method]) {
        // Dart detached/paused 只影响当前引擎，不能改写原生 App 状态。
        self.isDartInBackground = [SJArgumentParser getBooleanFromArgs:call.arguments key:@"isAppInBackground" value:NO];
        result(@(YES));
    } else {
        result(FlutterMethodNotImplemented);
    }
}

- (void)onRequestImageTexture:(SJImageRequest *)request success:(SJImageResponse*)response result:(FlutterResult)result {
    // check
    if (self.requestManager[request.requestId] != request) {
        result(@{@"error": @"requestId is invalid."});
        return;
    }
    if (response == nil) {
        result(@{@"error": @"response is nil"});
        return;
    }
    if (response.error) {
        result(@{@"error": response.error});
        return;
    }
    if (self.textureRegistry == nil) {
        result(@{@"error": @"textureRegistry is nil"});
        return;
    }
    
    // draw
    NSInteger bitmapWidth = 0;
    NSInteger bitmapHeight = 0;
    if (response.image) {
        bitmapWidth = (NSInteger)(response.image.size.width);
        bitmapHeight = (NSInteger)(response.image.size.height);
    } else if (response.multiFrameImage && response.multiFrameImage.count > 0) {
        SJImageFrame *frame = [response.multiFrameImage firstObject];
        bitmapWidth = (NSInteger)(frame.image.size.width);
        bitmapHeight = (NSInteger)(frame.image.size.height);
    }
    if (bitmapWidth == 0 || bitmapHeight == 0) {
        result(@{@"error": @"image is nil"});
        return;
    }
    SJImageTexture *texture = [[SJImageTexture alloc] initWithTextureRegistry:self.textureRegistry
                                                                    viewWidth:request.width
                                                                   viewHeight:request.height
                                                                  bitmapWidth:bitmapWidth
                                                                 bitmapHeight:bitmapHeight
                                                                        scale:request.scale];
    if (texture == nil) {
        result(@{@"error": @"Invalid texture dimensions."});
        return;
    }

    __weak SJImagePlugin *weakSelf = self;
    texture.getBackgroundState = ^BOOL {
        SJImagePlugin *plugin = weakSelf;
        return !plugin || plugin.isInBackground;
    };

    [self.imageTextureManager putImageTexture:texture forKey:request];
    [texture draw:response completion:^(BOOL ok) {
        if (!ok || self.requestManager[request.requestId] != request) {
            // release/clear 可能发生在绘制期间，只清理本次纹理。
            if ([self.imageTextureManager getImageTextureForKey:request] == texture) {
                [self.imageTextureManager removeImageTextureForKey:request];
            } else {
                [texture dispose:YES];
            }
            result(@{@"error": @"Image drawing failed or the request was released."});
            return;
        }
        
        // result
        NSMutableDictionary *event = [NSMutableDictionary dictionary];
        event[@"textureId"] = @(texture.textureId);
        event[@"textureWidth"] = @(texture.textureWidth);
        event[@"textureHeight"] = @(texture.textureHeight);
        event[@"isMultiFrameImage"] = @(response.multiFrameImage && response.multiFrameImage.count > 0);
        result(event);
    }];
}

- (void)onRequestImageBytes:(SJImageRequest *)request success:(SJImageResponse*)response result:(FlutterResult)result {
    // check
    if (self.requestManager[request.requestId] != request) {
        result(@{@"error": @"requestId is invalid."});
        return;
    }
    if (response == nil) {
        result(@{@"error": @"response is nil"});
        return;
    }
    if (response.error) {
        result(@{@"error": response.error});
        return;
    }
    if (self.textureRegistry == nil) {
        result(@{@"error": @"textureRegistry is nil"});
        return;
    }
    
    // UIImage
    UIImage *image = nil;
    if (response.image) {
        image = response.image;
    } else if (response.multiFrameImage && response.multiFrameImage.count > 0) {
        SJImageFrame *frame = [response.multiFrameImage firstObject];
        image = frame.image;
    }
    if (image == nil) {
        result(@{@"error": @"image is nil"});
        return;
    }
    
    // CGImage
    CGImageRef imageRef = [SJImagePlugin copyFlutterImageRef:image.CGImage];
    if (imageRef == NULL) {
        result(@{@"error": @"Cannot convert image pixels."});
        return;
    }
    size_t bitmapWidth = CGImageGetWidth(imageRef);
    size_t bitmapHeight = CGImageGetHeight(imageRef);
    size_t bytesPerRow = CGImageGetBytesPerRow(imageRef);
    SJFlutterPixelFormat pixelFormat = [SJImagePlugin flutterPixelFormat:imageRef];
    
    // Pointer
    CGDataProviderRef imageDataProviderRef = CGImageGetDataProvider(imageRef);
    CFDataRef imageDataRef = imageDataProviderRef ? CGDataProviderCopyData(imageDataProviderRef) : NULL;
    // 字节副本拥有独立的存储，及时释放原图
    CGImageRelease(imageRef);
    if (imageDataRef == NULL) {
        result(@{@"error": @"Cannot copy image pixels."});
        return;
    }
    
    // Data
    NSData *data = CFBridgingRelease(imageDataRef);
    
    // SJImageBytes
    SJImageBytes *imageBytes = [[SJImageBytes alloc] init];
    imageBytes.data = data;
    imageBytes.pointer = (long)data.bytes;
    imageBytes.length = data.length;
    imageBytes.width = bitmapWidth;
    imageBytes.height = bitmapHeight;
    imageBytes.rowBytes = bytesPerRow;
    imageBytes.flutterPixelFormat = pixelFormat;
    
    // cache
    [self.imageBytesManager putImageBytes:imageBytes forKey:request];
    
    // result
    result([imageBytes toJson]);
}

+ (CGImageRef)copyFlutterImageRef:(CGImageRef)imageRef {
    if (imageRef == NULL) {
        return NULL;
    }
    SJBitmapPixelFormat pixelFormat = [SJBitmapHelper pixelFormatOfImageRef:imageRef];
    
    if (pixelFormat == SJBitmapPixelFormatRGBA) {
        return CGImageRetain(imageRef);
    } else if (pixelFormat == SJBitmapPixelFormatBGRA) {
        return CGImageRetain(imageRef);
    }
    
    CGImageRef bgraImageRef = [SJBitmapHelper createBGRAFormatImageFromImageRef:imageRef];
    return bgraImageRef;
}

+ (SJFlutterPixelFormat)flutterPixelFormat:(CGImageRef)imageRef {
    SJBitmapPixelFormat pixelFormat = [SJBitmapHelper pixelFormatOfImageRef:imageRef];
    
    if (pixelFormat == SJBitmapPixelFormatRGBA) {
        return SJFlutterPixelFormatRGBA8888;
    } else if (pixelFormat == SJBitmapPixelFormatBGRA) {
        return SJFlutterPixelFormatBGRA8888;
    }
    
    return SJFlutterPixelFormatRGBA8888;
}

@end
