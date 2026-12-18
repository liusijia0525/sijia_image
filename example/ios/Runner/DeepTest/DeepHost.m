#import "DeepHost.h"

@interface SJImageDeepHost : NSObject
@property(nonatomic, copy) NSString *sessionId;
@property(nonatomic, copy) NSString *directory;
@property(nonatomic, assign) NSUInteger eventCount;
@property(nonatomic, assign) NSUInteger reportCount;
@property(nonatomic, strong) FlutterMethodChannel *channel;
@end

static SJImageDeepHost *SJCurrentImageDeepHost;

@implementation SJImageDeepHost

- (instancetype)initWithMessenger:(id<FlutterBinaryMessenger>)messenger {
    self = [super init];
    if (!self) return nil;
    _sessionId = [NSUUID UUID].UUIDString;
    NSString *root = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    _directory = [[root stringByAppendingPathComponent:@"sijia-image-deep"] stringByAppendingPathComponent:_sessionId];
    [[NSFileManager defaultManager] createDirectoryAtPath:_directory withIntermediateDirectories:YES attributes:nil error:nil];
    __weak typeof(self) weakSelf = self;
    _channel = [FlutterMethodChannel methodChannelWithName:@"sj_deep_test/host" binaryMessenger:messenger];
    [_channel setMethodCallHandler:^(FlutterMethodCall *call, FlutterResult result) {
        [weakSelf handle:call result:result];
    }];
    [self event:@"session" fields:@{ @"directory": _directory }];
    return self;
}

- (NSDictionary *)snapshot {
    return @{
        @"package": @"sijia_image",
        @"platform": @"iOS",
        @"sessionId": self.sessionId ?: @"",
        @"eventCount": @(self.eventCount),
        @"reportCount": @(self.reportCount),
        @"directory": self.directory ?: @"",
    };
}

- (void)handle:(FlutterMethodCall *)call result:(FlutterResult)result {
    if ([call.method isEqualToString:@"bootstrap"]) {
        NSString *files = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
        result(@{
            @"package": @"sijia_image",
            @"platform": @"iOS",
            @"sessionId": self.sessionId,
            @"engineId": @"root",
            @"isChild": @NO,
            @"filesDir": files,
            @"reportDirectory": self.directory,
            @"httpBaseUrl": @"http://127.0.0.1",
        });
        return;
    }
    if ([call.method isEqualToString:@"recordEvent"]) {
        if ([call.arguments isKindOfClass:NSDictionary.class]) [self writeJSON:call.arguments name:@"events.jsonl" append:YES];
        result(nil);
        return;
    }
    if ([call.method isEqualToString:@"snapshot"] || [call.method isEqualToString:@"collect"]) {
        result([self snapshot]);
        return;
    }
    if ([call.method isEqualToString:@"finish"]) {
        self.reportCount += 1;
        NSString *name = [NSString stringWithFormat:@"report-%lu.json", (unsigned long)self.reportCount];
        NSString *path = [self writeJSON:call.arguments name:name append:NO];
        [self event:@"report" fields:@{ @"path": path ?: @"" }];
        result(@{ @"reportPath": path ?: @"" });
        return;
    }
    result(FlutterMethodNotImplemented);
}

- (void)event:(NSString *)name fields:(NSDictionary *)fields {
    self.eventCount += 1;
    NSMutableDictionary *value = [NSMutableDictionary dictionaryWithDictionary:@{
        @"package": @"sijia_image",
        @"platform": @"iOS",
        @"sessionId": self.sessionId ?: @"",
        @"event": name ?: @"",
        @"sequence": @(self.eventCount),
        @"time": @((long long)(NSDate.date.timeIntervalSince1970 * 1000)),
    }];
    [value addEntriesFromDictionary:fields ?: @{}];
    [self writeJSON:value name:@"native-events.jsonl" append:YES];
    NSLog(@"[SJDeepHost] %@", value);
}

- (NSString *)writeJSON:(id)value name:(NSString *)name append:(BOOL)append {
    if (name.length == 0 || !self.directory) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:value ?: @{} options:0 error:nil];
    if (!data) return nil;
    NSMutableData *line = [data mutableCopy];
    [line appendBytes:"\n" length:1];
    NSString *path = [self.directory stringByAppendingPathComponent:name];
    if (append && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
        [handle seekToEndOfFile];
        [handle writeData:line];
        [handle closeFile];
    } else {
        [line writeToFile:path atomically:YES];
    }
    return path;
}

@end

void ConfigureDeepHost(id<FlutterBinaryMessenger> messenger) {
    if (!messenger) return;
    SJCurrentImageDeepHost = [[SJImageDeepHost alloc] initWithMessenger:messenger];
}
