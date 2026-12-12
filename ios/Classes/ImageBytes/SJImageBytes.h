//
//  SJImageBytes.h
//  sijia_image
//
//  Created by Sijia on 2023/11/15.
//

#import <Foundation/Foundation.h>
#import "SJBitmapHelper.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, SJFlutterPixelFormat) {
    /**
     * rgba8888
     */
    SJFlutterPixelFormatRGBA8888 = 0,
    /**
     * bgra8888
     */
    SJFlutterPixelFormatBGRA8888 = 1,
};

@interface SJImageBytes : NSObject

@property (nonatomic, strong) NSData *data;
@property (nonatomic, assign) long pointer;
@property (nonatomic, assign) long length;
@property (nonatomic, assign) size_t width;
@property (nonatomic, assign) size_t height;
@property (nonatomic, assign) size_t rowBytes;
@property (nonatomic, assign) SJFlutterPixelFormat flutterPixelFormat;

#pragma mark - to Json
- (NSDictionary * _Nonnull)toJson;

@end

NS_ASSUME_NONNULL_END
