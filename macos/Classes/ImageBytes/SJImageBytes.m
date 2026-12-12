//
//  SJImageBytes.m
//  sijia_image
//
//  Created by Sijia on 2023/11/15.
//

#import "SJImageBytes.h"

@implementation SJImageBytes

#pragma mark - init

- (instancetype)init {
    self = [super init];
    if (self) {
        _data = nil;
        _pointer = 0;
        _length = 0;
        _width = 0;
        _height = 0;
        _rowBytes = 0;
        _flutterPixelFormat = SJFlutterPixelFormatRGBA8888;
    }
    return self;
}

#pragma mark - to Json

- (NSDictionary * _Nonnull)toJson {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"pointer"] = @(self.pointer);
    dict[@"length"] = @(self.length);
    dict[@"width"] = @(self.width);
    dict[@"height"] = @(self.height);
    dict[@"rowBytes"] = @(self.rowBytes);
    dict[@"flutterPixelFormat"] = @(self.flutterPixelFormat);
    return dict;
}

@end



