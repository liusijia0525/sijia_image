//
//  SJGetImageLocalPath.h
//  Runner
//
//  Created by Sijia on 2025/1/16.
//

#import <Foundation/Foundation.h>

#if __has_include(<sijia_image/SJImage.h>)
#import <sijia_image/SJImage.h>
#else
@import sijia_image;
#endif

NS_ASSUME_NONNULL_BEGIN

@interface SJGetImageLocalPath : NSObject<SJGetImageLocalPathDelegate>

@end

NS_ASSUME_NONNULL_END
