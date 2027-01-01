#include "durian/window/power.h"

#import <Foundation/Foundation.h>
#include <IOKit/ps/IOPowerSources.h>
#include <stdatomic.h>

#include "durian/kernel/kernel.h"

static struct {
    _Atomic uint32_t wanted;
    _Atomic bool small;
    _Atomic bool saving;
    _Atomic bool handheld;
    _Atomic(struct object *) watcher;
} power;

static bool on_battery(void)
{
    id sources = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
    CFStringRef source =
        IOPSGetProvidingPowerSourceType((__bridge CFTypeRef) sources);
    return [(__bridge NSString *) source isEqual:@kIOPMBatteryPowerKey];
}

static bool should_save(void)
{
    uint32_t wanted = power.wanted;
    return wanted == DURIAN_POWER_SAVING
        || (wanted == DURIAN_POWER_AUTOMATIC
            && (on_battery()
                || NSProcessInfo.processInfo.lowPowerModeEnabled));
}

static void update(__unused void *context)
{
    bool saving = should_save();
    bool handheld = saving && power.small;
    struct object *watcher = power.watcher;
    power.saving = saving;
    if (atomic_exchange(&power.handheld, handheld) != handheld && watcher) {
        durian_event_signal(watcher);
    }
}

void durian_power_follow(void)
{
    CFRunLoopSourceRef source =
        IOPSCreateLimitedPowerNotification(update, NULL);
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CFRelease(source);
    [NSNotificationCenter.defaultCenter
        addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                    object:nil
                     queue:nil
                usingBlock:^(__unused NSNotification *note) {
                    update(NULL);
                }];
    update(NULL);
}

void durian_power_set(uint32_t wanted, bool small)
{
    power.wanted = wanted;
    power.small = small;
    update(NULL);
}

void durian_power_watch(struct object *event)
{
    power.watcher = event;
}

bool durian_power_saving(void)
{
    return power.saving;
}

bool durian_power_handheld(void)
{
    return power.handheld;
}

uint32_t durian_power_spin(uint32_t wanted)
{
    return durian_power_saving() ? 0 : wanted;
}
