//
//  SJImagePlugin.h
//  sijia_image
//
//  Created by Sijia on 2023/5/17.
//

#import <Foundation/Foundation.h>

#if TARGET_OS_IPHONE
#import <Flutter/Flutter.h>
#else
#import <FlutterMacOS/FlutterMacOS.h>
#endif

#if __has_include(<sijia_base_kit/SJArgumentParser.h>)
#import <sijia_base_kit/SJArgumentParser.h>
#else
@import sijia_base_kit;
#endif


NS_ASSUME_NONNULL_BEGIN

@interface SJImagePlugin : NSObject<FlutterPlugin>

@end

NS_ASSUME_NONNULL_END
