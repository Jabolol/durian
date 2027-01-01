#pragma once

#import <AppKit/AppKit.h>

#include "durian/window/window.h"

@interface DurianView : NSView

@property(nonatomic) BOOL hud;

- (void)resize;

- (void)followRefresh:(uint32_t)rate;

@end

bool window_is_full(NSWindow *window);

void pause_create(NSWindow *window, NSString *file);

void pause_open(void);
