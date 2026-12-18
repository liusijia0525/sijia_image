//
//  SJImageRequest.m
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import "SJImageRequest.h"

@interface SJImageRequest()

@end

@implementation SJImageRequest

#pragma mark - <NSCopying>

- (id)copyWithZone:(nullable NSZone *)zone {
    SJImageRequest *obj = [[SJImageRequest allocWithZone:zone] init];
    obj.pluginId = self.pluginId;
    obj.requestId = self.requestId;
    obj.url = self.url;
    obj.width = self.width;
    obj.height = self.height;
    obj.scale = self.scale;
    obj.flutterPackageName = self.flutterPackageName;
    return obj;
}

#pragma mark - 唯一标识

- (NSString *)uniqueKey {
    return [NSString stringWithFormat:@"{{%@}}|{{%@}}", self.pluginId, self.requestId];
}

@end
