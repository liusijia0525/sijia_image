//
//  SJImageTextureManager.m
//  sijia_image
//
//  Created by Sijia on 2023/5/16.
//

#import "SJImageTextureManager.h"

@interface SJImageTextureManager()

/**
 * Plugin ID
 */
@property (nonatomic, strong, readwrite) NSString *pluginId;

/**
 * Cache
 */
@property (nonatomic, strong, readwrite) NSMutableDictionary<NSString *, SJImageTexture *> *cached;

@end

@implementation SJImageTextureManager

#pragma mark - init

- (id)initWithPluginId:(NSString *)pluginId {
    self = [super init];
    if (self) {
        _pluginId = pluginId;
        _cached = [NSMutableDictionary dictionary];
    }
    return self;
}

#pragma mark - get

- (SJImageTexture *)getImageTextureForKey:(SJImageRequest *)request {
    if (request == nil) {
        return nil;
    }
    
    // Get
    SJImageTexture *texture = [self.cached objectForKey:[request uniqueKey]];
    return texture;
}

#pragma mark - put

- (void)putImageTexture:(SJImageTexture *)texture forKey:(SJImageRequest *)request {
    if (request == nil || texture == nil) {
        return;
    }
    
    // Remove old
    if ([self.cached objectForKey:[request uniqueKey]]) {
        [self removeImageTextureForKey:request];
    }
    
    // Put new
    [self.cached setObject:texture forKey:[request uniqueKey]];
    //NSLog(@"SJImage:: SJImageTextureManager: put() url=%@", request.url);
    //NSLog(@"SJImage:: SJImageTextureManager: put() cached.count=%@", @(self.cached.count));
}

#pragma mark - remove

- (void)removeImageTextureForKey:(SJImageRequest *)request {
    if (request == nil) {
        return;
    }
    
    // Get
    SJImageTexture *texture = [self getImageTextureForKey:request];
    if (texture) {
        [texture dispose:YES];
    }
    
    // Remove
    [self.cached removeObjectForKey:[request uniqueKey]];
    //NSLog(@"SJImage:: SJImageTextureManager: remove() url=%@", request.url);
    //NSLog(@"SJImage:: SJImageTextureManager: remove() cached.count=%@", @(self.cached.count));
}

#pragma mark - clear

- (void)clear:(BOOL)unregisterTexture {
    NSLog(@"SJImage:: SJImageTextureManager: clear() cached.count=%@, %@", @(self.cached.count), self.pluginId);
    NSMutableArray<NSString *> *removeKeys = [NSMutableArray array];
    NSArray *allKeys = [self.cached allKeys];
    for (NSString *key in allKeys) {
        // 移除缓存
        [removeKeys addObject:key];
        
        // 释放纹理
        SJImageTexture *texture = [self.cached objectForKey:key];
        [texture dispose:unregisterTexture];
    }
    [self.cached removeObjectsForKeys:removeKeys];
}

@end
