#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <unistd.h>

#include "window/meter/ioreport.h"
#include "window/meter/meter.h"

#define CHANNELS CFSTR("IOReportChannels")

static struct {
    IOReportSubscriptionRef subscription;
    CFMutableDictionaryRef channels;
} report;

static bool is_graphics(CFDictionaryRef channel)
{
    CFStringRef name = IOReportChannelGetChannelName(channel);
    return name && CFEqual(name, CFSTR("GPU Energy"));
}

static void keep_graphics(CFMutableDictionaryRef group)
{
    CFArrayRef all = CFDictionaryGetValue(group, CHANNELS);
    CFMutableArrayRef kept =
        CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; all && i < CFArrayGetCount(all); i++) {
        CFDictionaryRef channel = CFArrayGetValueAtIndex(all, i);
        if (is_graphics(channel)) {
            CFArrayAppendValue(kept, channel);
        }
    }
    CFDictionarySetValue(group, CHANNELS, kept);
    CFRelease(kept);
}

static void subscribe(__unused void *context)
{
    CFMutableDictionaryRef group =
        IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!group) {
        return;
    }
    keep_graphics(group);
    report.subscription =
        IOReportCreateSubscription(NULL, group, &report.channels, 0, NULL);
    CFRelease(group);
}

static double unit_of(CFDictionaryRef channel)
{
    CFStringRef unit = IOReportChannelGetUnitLabel(channel);
    if (!unit) {
        return 0;
    }
    return CFStringHasPrefix(unit, CFSTR("nJ")) ? 1e-9
        : CFStringHasPrefix(unit, CFSTR("uJ"))  ? 1e-6
        : CFStringHasPrefix(unit, CFSTR("mJ"))  ? 1e-3
                                                : 0;
}

double energy_graphics(void)
{
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, subscribe);
    CFDictionaryRef sample = report.subscription
        ? IOReportCreateSamples(report.subscription, report.channels, NULL)
        : NULL;
    if (!sample) {
        return 0;
    }

    double joules = 0;
    CFArrayRef channels = CFDictionaryGetValue(sample, CHANNELS);
    for (CFIndex i = 0; channels && i < CFArrayGetCount(channels); i++) {
        CFDictionaryRef channel = CFArrayGetValueAtIndex(channels, i);
        joules += (double) IOReportSimpleGetIntegerValue(channel, NULL)
            * unit_of(channel);
    }
    CFRelease(sample);
    return joules;
}

static CFTypeRef copy_property(io_registry_entry_t entry, CFStringRef name)
{
    return IORegistryEntryCreateCFProperty(entry, name, NULL, 0);
}

static bool is_ours(io_registry_entry_t client)
{
    CFStringRef creator = copy_property(client, CFSTR("IOUserClientCreator"));
    if (!creator) {
        return false;
    }
    char text[64] = "";
    int owner = 0;
    CFStringGetCString(creator, text, sizeof(text), kCFStringEncodingUTF8);
    CFRelease(creator);
    return sscanf(text, "pid %d", &owner) == 1 && owner == getpid();
}

static uint64_t time_of(io_registry_entry_t client)
{
    CFArrayRef uses = copy_property(client, CFSTR("AppUsage"));
    if (!uses) {
        return 0;
    }
    uint64_t total = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(uses); i++) {
        CFNumberRef number = CFDictionaryGetValue(
            CFArrayGetValueAtIndex(uses, i), CFSTR("accumulatedGPUTime"));
        uint64_t time = 0;
        if (number) {
            CFNumberGetValue(number, kCFNumberSInt64Type, &time);
        }
        total += time;
    }
    CFRelease(uses);
    return total;
}

struct graphics_time graphics_time(void)
{
    struct graphics_time total = {0};
    io_iterator_t clients = 0;
    io_service_t device = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("IOAccelerator"));
    IORegistryEntryGetChildIterator(device, kIOServicePlane, &clients);
    IOObjectRelease(device);

    io_registry_entry_t client;
    while ((client = IOIteratorNext(clients))) {
        uint64_t time = time_of(client);
        total.all += time;
        total.ours += time && is_ours(client) ? time : 0;
        IOObjectRelease(client);
    }
    IOObjectRelease(clients);
    return total;
}
