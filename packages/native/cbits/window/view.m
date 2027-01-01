#include <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

#include "durian/kernel/kernel.h"
#include "durian/window/display.h"
#include "window/window.h"

static NSCursor *create_empty_cursor(void)
{
    NSImage *image = [NSImage imageWithSize:NSMakeSize(1, 1)
                                    flipped:NO
                             drawingHandler:^(__unused NSRect rect) {
                                 return YES;
                             }];
    return [[NSCursor alloc] initWithImage:image hotSpot:NSZeroPoint];
}

@implementation DurianView

- (CALayer *)makeBackingLayer
{
    return [CAMetalLayer layer];
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (void)keyDown:(NSEvent *)event
{
    if (event.keyCode == kVK_Escape && !event.isARepeat) {
        pause_open();
    } else if (event.modifierFlags & NSEventModifierFlagCommand) {
        [super keyDown:event];
    }
}

- (void)resetCursorRects
{
    if (window_is_full(self.window) && !durian_kernel_paused()) {
        [self addCursorRect:self.bounds cursor:create_empty_cursor()];
    }
}

- (void)setHud:(BOOL)hud
{
    _hud = hud;
    ((CAMetalLayer *) self.layer).developerHUDProperties =
        @{@"mode" : hud ? @"default" : @"disabled"};
}

- (void)resize
{
    CAMetalLayer *layer = (CAMetalLayer *) self.layer;
    CGFloat scale = self.window.backingScaleFactor;
    layer.contentsScale = scale;
    layer.drawableSize = CGSizeMake(
        self.bounds.size.width * scale, self.bounds.size.height * scale);
}

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self resize];
}

- (void)viewDidChangeBackingProperties
{
    [super viewDidChangeBackingProperties];
    [self resize];
}

- (void)followRefresh:(uint32_t)rate
{
    CADisplayLink *link = [self displayLinkWithTarget:self
                                             selector:@selector(refresh:)];
    link.preferredFrameRateRange =
        CAFrameRateRangeMake((float) rate, (float) rate, (float) rate);
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)refresh:(CADisplayLink *)link
{
    durian_display_follow((uint64_t) (link.targetTimestamp * NSEC_PER_SEC),
        (uint64_t) (link.duration * NSEC_PER_SEC));
}

@end
