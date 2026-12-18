//
//  SJImageLoader.h
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import <Foundation/Foundation.h>
#import "SJImageRequest.h"
#import "SJImageResponse.h"
#import "SJImageFrame.h"

NS_ASSUME_NONNULL_BEGIN

typedef void(^SJLoadImageCallback)(SJImageResponse * _Nonnull response);
typedef void(^GetImageLocalPathCallback)(NSString * _Nullable path);

@protocol SJLoadImageDelegate <NSObject>
- (void)request:(SJImageRequest *)request callback:(SJLoadImageCallback)callback;
- (void)cancel:(SJImageRequest *)request;
@end

@protocol SJGetImageLocalPathDelegate <NSObject>
- (void)request:(SJImageRequest *)request callback:(GetImageLocalPathCallback)callback;
@end

@interface SJImageLoader : NSObject

@property (nonatomic, strong) id<SJLoadImageDelegate> loadImageDelegate;
@property (nonatomic, strong) id<SJGetImageLocalPathDelegate> getImageLocalPathDelegate;

+ (instancetype)shared;

@end

NS_ASSUME_NONNULL_END
