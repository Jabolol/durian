#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <libproc.h>
#include <math.h>
#include <string.h>

#include "window/meter/meter.h"

#define SENSOR_CALL  2
#define SENSOR_READ  5
#define SENSOR_ABOUT 9
#define SYSTEM_POWER 'PSTR'

#define CELL_FULL    4400
#define CELL_AVERAGE 3820

struct sensor_call {
    uint32_t key;
    uint8_t version[8];
    uint32_t limits[4];
    struct {
        uint32_t size;
        uint32_t type;
        uint8_t attributes;
    } about;
    uint8_t result;
    uint8_t status;
    uint8_t command;
    uint32_t data;
    uint8_t bytes[32];
};

_Static_assert(sizeof(struct sensor_call) == 80, "sensor call layout");

double energy_of(pid_t process)
{
    struct rusage_info_v6 usage = {0};
    proc_pid_rusage(process, RUSAGE_INFO_V6, (rusage_info_t *) &usage);
    return (double) usage.ri_energy_nj / 1e9;
}

static io_service_t find_service(const char *name)
{
    return IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching(name));
}

static io_connect_t open_sensors(void)
{
    io_connect_t port = 0;
    io_service_t service = find_service("AppleSMC");
    IOServiceOpen(service, mach_task_self(), 0, &port);
    IOObjectRelease(service);
    return port;
}

static struct sensor_call ask(struct sensor_call question)
{
    static io_connect_t port;
    if (!port) {
        port = open_sensors();
    }
    struct sensor_call answer = {0};
    size_t size = sizeof(answer);
    IOConnectCallStructMethod(
        port, SENSOR_CALL, &question, sizeof(question), &answer, &size);
    return answer;
}

double energy_system(void)
{
    struct sensor_call question = {
        .key = SYSTEM_POWER,
        .command = SENSOR_ABOUT,
    };
    question.about = ask(question).about;
    question.command = SENSOR_READ;
    struct sensor_call answer = ask(question);
    float watts;
    memcpy(&watts, answer.bytes, sizeof(watts));
    return watts;
}

static double number_in(CFDictionaryRef table, CFStringRef key)
{
    double value = 0;
    CFNumberRef number = CFDictionaryGetValue(table, key);
    if (number) {
        CFNumberGetValue(number, kCFNumberDoubleType, &value);
    }
    return value;
}

static double average_voltage(double voltage)
{
    double cells = ceil(voltage / CELL_FULL);
    return fmin(voltage, cells * CELL_AVERAGE);
}

double energy_stored(void)
{
    CFMutableDictionaryRef battery = NULL;
    io_service_t service = find_service("AppleSmartBattery");
    IORegistryEntryCreateCFProperties(service, &battery, NULL, 0);
    IOObjectRelease(service);
    if (!battery) {
        return 0;
    }

    CFDictionaryRef data = CFDictionaryGetValue(battery, CFSTR("BatteryData"));
    double charge =
        data ? number_in(data, CFSTR("AppleRawCurrentCapacity")) : 0;
    double voltage = number_in(battery, CFSTR("Voltage"));
    CFRelease(battery);
    return charge * average_voltage(voltage) / 1e6;
}
