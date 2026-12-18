//
//  SJImageTextureManager.h
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import <Foundation/Foundation.h>
#import "SJImageRequest.h"
#import "SJImageTexture.h"

NS_ASSUME_NONNULL_BEGIN

@interface SJImageTextureManager : NSObject

/**
 * Plugin ID
 */
@property (nonatomic, strong, readonly) NSString *pluginId;

#pragma mark - init
- (id)initWithPluginId:(NSString *)pluginId;

#pragma mark - get
- (SJImageTexture *)getImageTextureForKey:(SJImageRequest *)request;

#pragma mark - put
- (void)putImageTexture:(SJImageTexture *)texture forKey:(SJImageRequest *)request;

#pragma mark - remove
- (void)removeImageTextureForKey:(SJImageRequest *)request;

#pragma mark - clear
- (void)clear:(BOOL)unregisterTexture;

@end

NS_ASSUME_NONNULL_END
