//
//  SJImageBytesManager.h
//  sijia_image
//
//  Created by Sijia on 2023/11/15.
//

#import <Foundation/Foundation.h>
#import "SJImageRequest.h"
#import "SJImageBytes.h"

NS_ASSUME_NONNULL_BEGIN

@interface SJImageBytesManager : NSObject

/**
 * Plugin ID
 */
@property (nonatomic, strong, readonly) NSString *pluginId;

#pragma mark - init
- (id)initWithPluginId:(NSString *)pluginId;

#pragma mark - get
- (SJImageBytes *)getImageBytesForKey:(SJImageRequest *)request;

#pragma mark - put
- (void)putImageBytes:(SJImageBytes *)imageBytes forKey:(SJImageRequest *)request;

#pragma mark - remove
- (void)removeImageBytesForKey:(SJImageRequest *)request;

#pragma mark - clear
- (void)clear;

@end

NS_ASSUME_NONNULL_END
