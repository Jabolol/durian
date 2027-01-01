#include "window/window.h"

#include "durian/gpu/gpu.h"
#include "durian/kernel/kernel.h"
#include "durian/window/power.h"

@interface DurianDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end

static NSWindow *window;
static DurianDelegate *delegate;
static uint32_t wanted_width;
static bool changing;
static dispatch_semaphore_t settled;

bool window_is_full(NSWindow *shown)
{
    return shown.styleMask & NSWindowStyleMaskFullScreen;
}

static NSSize picture_size(uint32_t width)
{
    return NSMakeSize(
        width, width * DURIAN_PICTURE_HEIGHT / DURIAN_PICTURE_WIDTH);
}

static void settle(void)
{
    changing = false;
    dispatch_semaphore_signal(settled);
}

static void follow_width(void)
{
    if (wanted_width && !window_is_full(window)) {
        [window setContentSize:picture_size(wanted_width)];
        wanted_width = 0;
    }
}

@implementation DurianDelegate

- (NSApplicationTerminateReply)applicationShouldTerminate:
    (NSApplication *)application
{
    durian_album_update();
    durian_kernel_stop();
    return NSTerminateCancel;
}

- (void)savePicture:(id)sender
{
    durian_album_save();
}

- (void)toggleHud:(id)sender
{
    DurianView *view = window.contentView;
    view.hud = !view.hud;
}

- (BOOL)windowShouldClose:(NSWindow *)sender
{
    [NSApp terminate:nil];
    return NO;
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification
{
    [window invalidateCursorRectsForView:window.contentView];
    settle();
}

- (void)windowDidFailToEnterFullScreen:(NSWindow *)sender
{
    settle();
}

- (void)windowDidExitFullScreen:(NSNotification *)notification
{
    [window invalidateCursorRectsForView:window.contentView];
    follow_width();
}

@end

static void load_hud(void)
{
    setenv("MTL_HUD_ENABLED", "1", true);
    setenv("MTL_HUD_DISABLE_MENU_BAR", "1", true);
    setenv("MTL_HUD_ELEMENTS",
        "device,layersize,memory,thermal,fps,frameinterval,gputime,"
        "presentdelay,frameintervalgraph,shaders",
        true);
}

static void create_application(void)
{
    [NSApplication sharedApplication];
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    delegate = [DurianDelegate new];
    NSApp.delegate = delegate;
}

static void create_window(NSString *title, NSRect frame)
{
    NSWindowStyleMask style = NSWindowStyleMaskTitled
        | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
        | NSWindowStyleMaskResizable;
    window = [[NSWindow alloc] initWithContentRect:frame
                                         styleMask:style
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    window.title = title;
    window.delegate = delegate;
    window.releasedWhenClosed = NO;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    window.contentAspectRatio = frame.size;
}

static void add_menu(NSString *title)
{
    NSMenu *menu = [NSMenu new];
    NSMenuItem *full = [menu addItemWithTitle:@"Full Screen"
                                       action:@selector(toggleFullScreen:)
                                keyEquivalent:@"f"];
    full.target = window;
    [menu addItemWithTitle:@"Save Picture"
                    action:@selector(savePicture:)
             keyEquivalent:@"s"];
    [menu addItemWithTitle:@"Performance"
                    action:@selector(toggleHud:)
             keyEquivalent:@"p"];
    [menu addItemWithTitle:[@"Quit " stringByAppendingString:title]
                    action:@selector(terminate:)
             keyEquivalent:@"q"];

    NSMenu *bar = [NSMenu new];
    [bar addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu = menu;
    NSApp.mainMenu = bar;
}

void *durian_window_create(
    const char *title, const char *config, uint32_t width, uint32_t rate)
{
    NSString *name = @(title);
    NSRect frame = {.size = picture_size(width)};
    settled = dispatch_semaphore_create(0);
    load_hud();
    create_application();
    create_window(name, frame);

    DurianView *view = [[DurianView alloc] initWithFrame:frame];
    view.wantsLayer = YES;
    view.hud = NO;
    window.contentView = view;
    [view resize];
    [view followRefresh:rate];
    durian_power_follow();
    add_menu(name);
    pause_create(window, @(config));
    [window center];
    [window makeKeyAndOrderFront:nil];
    return (__bridge void *) view.layer;
}

void durian_window_set_width(uint32_t width)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        wanted_width = width;
        follow_width();
    });
}

void durian_window_set_full_screen(bool full_screen)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (window_is_full(window) != full_screen) {
            changing = full_screen;
            [window toggleFullScreen:nil];
        }
    });
}

void durian_window_settle(void)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!changing) {
            settle();
        }
    });
    dispatch_semaphore_wait(settled, DISPATCH_TIME_FOREVER);
}

void durian_window_set_hud(bool shown)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        ((DurianView *) window.contentView).hud = shown;
    });
}

void durian_window_run(void)
{
    [NSApp activate];
    [NSApp run];
}

void durian_window_close(void)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp stop:nil];
        NSEvent *event =
            [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                               location:NSZeroPoint
                          modifierFlags:0
                              timestamp:0
                           windowNumber:0
                                context:nil
                                subtype:0
                                  data1:0
                                  data2:0];
        [NSApp postEvent:event atStart:YES];
    });
}
