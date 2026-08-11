//
//  MLeaksFinderHooker.h
//  MyApp2
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MLeaksFinderHooker : NSObject

+ (void)hook;
+ (void)unhook;

@end

NS_ASSUME_NONNULL_END
