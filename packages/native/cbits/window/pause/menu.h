#pragma once

#import <AppKit/AppKit.h>

__attribute__((objc_subclassing_restricted))
@interface DurianMenu : NSObject

- (instancetype)initWithTitle:(NSString *)title
                         file:(NSString *)file
                       resume:(void (^)(void))resume;

- (void)addRate:(double)rate
        slowest:(double)slowest
        shaders:(double)shaders
         system:(double)system
       graphics:(double)graphics
           core:(double)core
       compiler:(double)compiler;

- (void)openIn:(NSView *)view stored:(double)stored;

- (void)close;

@end
