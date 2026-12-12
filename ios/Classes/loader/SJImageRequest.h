//
//  SJImageRequest.h
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SJImageRequest : NSObject<NSCopying>

/**
 * The identifier of the plugin that owns this request.
 */
@property (nonatomic, copy) NSString *pluginId;

/**
 * The identifier of this request.
 */
@property (nonatomic, copy) NSString *requestId;

/**
 * URL of the image to load.
 */
@property (nonatomic, copy) NSString *url;

/**
 * Maximum width of the loaded image.
 */
@property (nonatomic, assign) NSInteger width;

/**
 * Maximum height of the loaded image.
 */
@property (nonatomic, assign) NSInteger height;

/**
 * Scale of the image.
 */
@property (nonatomic, assign) CGFloat scale;

/**
 * Flutter asset from package
 */
@property (nonatomic, copy) NSString *flutterPackageName;

#pragma mark - 唯一标识
- (NSString *)uniqueKey;

@end

NS_ASSUME_NONNULL_END
