//
//  SJImageBytesManager.m
//  sijia_image
//
//  Created by Sijia on 2023/11/15.
//

#import "SJImageBytesManager.h"

@interface SJImageBytesManager()

/**
 * Plugin ID
 */
@property (nonatomic, strong, readwrite) NSString *pluginId;

/**
 * Cache
 */
@property (nonatomic, strong, readwrite) NSMutableDictionary<NSString *, SJImageBytes *> *cached;

@end

@implementation SJImageBytesManager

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

- (SJImageBytes *)getImageBytesForKey:(SJImageRequest *)request {
    if (request == nil) {
        return nil;
    }
    
    // Get
    SJImageBytes *imageBytes = [self.cached objectForKey:[request uniqueKey]];
    return imageBytes;
}

#pragma mark - put

- (void)putImageBytes:(SJImageBytes *)imageBytes forKey:(SJImageRequest *)request {
    if (request == nil || imageBytes == nil) {
        return;
    }
    
    // Remove old
    if ([self.cached objectForKey:[request uniqueKey]]) {
        [self removeImageBytesForKey:request];
    }
    
    // Put new
    [self.cached setObject:imageBytes forKey:[request uniqueKey]];
    //NSLog(@"SJImage:: SJImageBytesManager: put() url=%@", request.url);
    //NSLog(@"SJImage:: SJImageBytesManager: put() cached.count=%@", @(self.cached.count));
}

#pragma mark - remove

- (void)removeImageBytesForKey:(SJImageRequest *)request {
    if (request == nil) {
        return;
    }
    
    // Remove
    [self.cached removeObjectForKey:[request uniqueKey]];
    //NSLog(@"SJImage:: SJImageBytesManager: remove() url=%@", request.url);
    //NSLog(@"SJImage:: SJImageBytesManager: remove() cached.count=%@", @(self.cached.count));
}

#pragma mark - clear

- (void)clear {
    NSLog(@"SJImage:: SJImageBytesManager: clear() cached.count=%@, %@", @(self.cached.count), self.pluginId);
    [self.cached removeAllObjects];
}

@end
