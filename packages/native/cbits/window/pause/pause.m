#include "durian/kernel/kernel.h"
#include "window/meter/meter.h"
#include "window/pause/menu.h"
#include "window/window.h"

static struct {
    __strong NSWindow *window;
    __strong NSString *title;
    __strong DurianMenu *menu;
    __strong NSTimer *timer;
} scene;

static void measure(__unused NSTimer *timer)
{
    struct measurement reading = meter_read();
    [scene.menu addRate:reading.rate
                slowest:reading.slowest
                shaders:reading.shaders
                 system:reading.system
               graphics:reading.graphics
                   core:reading.core
               compiler:reading.compiler];
    scene.window.title = [NSString
        stringWithFormat:@"%@ (%.0f fps)", scene.title, reading.rate];
}

static void start_measuring(void)
{
    meter_start();
    scene.timer = [NSTimer scheduledTimerWithTimeInterval:1
                                                  repeats:YES
                                                    block:^(NSTimer *timer) {
                                                        measure(timer);
                                                    }];
}

static void resume(void)
{
    [scene.menu close];
    [scene.window makeFirstResponder:scene.window.contentView];
    [scene.window invalidateCursorRectsForView:scene.window.contentView];
    start_measuring();
    durian_kernel_pause(false);
}

void pause_create(NSWindow *window, NSString *file)
{
    scene.window = window;
    scene.title = window.title;
    scene.menu = [[DurianMenu alloc] initWithTitle:window.title
                                              file:file
                                            resume:^{
                                                resume();
                                            }];
    start_measuring();
}

void pause_open(void)
{
    if (durian_kernel_paused()) {
        return;
    }

    durian_kernel_pause(true);
    [scene.timer invalidate];
    scene.window.title = [scene.title stringByAppendingString:@" (paused)"];
    [scene.menu openIn:scene.window.contentView stored:energy_stored()];
    [scene.window invalidateCursorRectsForView:scene.window.contentView];
}
