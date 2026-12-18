#import "AppDelegate.h"
#import "GeneratedPluginRegistrant.h"
#import <SDWebImage/SDWebImage.h>
#import <SDWebImageWebPCoder/SDWebImageWebPCoder.h>
#import <SDWebImageHEIFCoder/SDWebImageHEIFCoder.h>
#import <SDWebImageAVIFCoder/SDWebImageAVIFCoder.h>
#import <SDWebImagePDFCoder/SDWebImagePDFCoder.h>
#import <SDWebImageSVGCoder/SDWebImageSVGCoder.h>
#import <SDWebImageLottieCoder/SDWebImageLottieCoder.h>
#import "SJLoadImage.h"
#import "SJGetImageLocalPath.h"
#import "DeepTest/DeepHost.h"

#if __has_include(<sijia_base_kit/SJPlatformInfoUtils.h>)
#import <sijia_base_kit/SJPlatformInfoUtils.h>
#else
@import sijia_base_kit;
#endif

#if __has_include(<sijia_image/SJImage.h>)
#import <sijia_image/SJImage.h>
#else
@import sijia_image;
#endif

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [GeneratedPluginRegistrant registerWithRegistry:self];
    
    [SDImageCache sharedImageCache].config.maxMemoryCount = 0;
    [SDImageCache sharedImageCache].config.maxMemoryCost = 10 * 1024 * 1024 * 4;
    [SDImageCache sharedImageCache].config.shouldCacheImagesInMemory = NO;
    [SDImageCache sharedImageCache].config.diskCacheReadingOptions = NSDataReadingMappedIfSafe;

    [[SDImageCodersManager sharedManager] addCoder:[SDImageWebPCoder sharedCoder]];
    [[SDImageCodersManager sharedManager] addCoder:[SDImageHEIFCoder sharedCoder]];
    [[SDImageCodersManager sharedManager] addCoder:[SDImageAVIFCoder sharedCoder]];
    [[SDImageCodersManager sharedManager] addCoder:[SDImagePDFCoder sharedCoder]];
    [[SDImageCodersManager sharedManager] addCoder:[SDImageSVGCoder sharedCoder]];
    [[SDImageCodersManager sharedManager] addCoder:[SDImageLottieCoder sharedCoder]];
    
    [SJImage registerLoadImageDelegate:[[SJLoadImage alloc] init]];
    [SJImage registerGetImageLocalPathDelegate:[[SJGetImageLocalPath alloc] init]];
    
    BOOL launched = [super application:application didFinishLaunchingWithOptions:launchOptions];
    FlutterViewController *controller = (FlutterViewController *)self.window.rootViewController;
    if ([controller isKindOfClass:[FlutterViewController class]]) {
        ConfigureDeepHost(controller.engine.binaryMessenger);
    }
    return launched;
}

#pragma mark - 系统通知

- (void)observeApplicationNotifications {
    NSArray<NSNotificationName> *names = @[
        UIApplicationDidFinishLaunchingNotification,
        UIApplicationWillTerminateNotification,
        UIApplicationDidEnterBackgroundNotification,
        UIApplicationWillEnterForegroundNotification,
        UIApplicationDidBecomeActiveNotification,
        UIApplicationWillResignActiveNotification,
        UIApplicationUserDidTakeScreenshotNotification,
    ];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    for (NSNotificationName name in names) {
        [center addObserver:self selector:@selector(onApplicationNotification:) name:name object:nil];
    }
}

- (void)onApplicationNotification:(NSNotification *)notification {
    NSString *name = notification.name;
    NSString *event = nil;
    if ([name isEqualToString:UIApplicationDidFinishLaunchingNotification]) {
        event = @"appDidFinishLaunching";
        // 启动时可能处于后台；插件注册完成后同步实际初始状态。
        BOOL inBackground = [UIApplication sharedApplication].applicationState == UIApplicationStateBackground;
        if (inBackground) {
            [[SJPlatformInfoUtils shared] appEnterBackground];
        } else {
            [[SJPlatformInfoUtils shared] appEnterForeground];
        }
    } else if ([name isEqualToString:UIApplicationDidEnterBackgroundNotification]) {
        [[SJPlatformInfoUtils shared] appEnterBackground];
    } else if ([name isEqualToString:UIApplicationWillEnterForegroundNotification]) {
        [[SJPlatformInfoUtils shared] appEnterForeground];
    } else if ([name isEqualToString:UIApplicationWillTerminateNotification]) {
        event = @"appWillTerminate";
    } else if ([name isEqualToString:UIApplicationDidBecomeActiveNotification]) {
        event = @"appDidBecomeActive";
    } else if ([name isEqualToString:UIApplicationWillResignActiveNotification]) {
        event = @"appWillResignActive";
    } else if ([name isEqualToString:UIApplicationUserDidTakeScreenshotNotification]) {
        event = @"onUserDidTakeScreenshot";
    }

    // 失去焦点不等于进入后台；激活、失焦、退出及截图仅转发各自的系统事件。
    // 使用独立事件名，避免通知工具重发同名原生通知后再次进入此回调。
    // 启动参数可能包含 NSURL 等非 Flutter 编码类型，因此不直接转发 userInfo。
    if (event != nil) {
        NSLog(@"onApplicationNotification:%@",event);
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
