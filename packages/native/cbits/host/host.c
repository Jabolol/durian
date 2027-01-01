#include "durian/host/host.h"

#include <assert.h>
#include <fcntl.h>
#include <limits.h>
#include <mach/mach_time.h>
#include <string.h>
#include <sys/event.h>
#include <time.h>
#include <unistd.h>

#define SETTLE_TIME 50000

void durian_host_thread(const char *name)
{
    pthread_setname_np(name);
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
}

static void *enter(void *run)
{
    ((void (*)(void)) run)();
    return NULL;
}

pthread_t durian_host_spawn(void (*run)(void))
{
    pthread_t thread;
    int ret = pthread_create(&thread, NULL, enter, (void *) run);
    assert(ret == 0 && "failed to start a thread");
    return thread;
}

dispatch_queue_t durian_host_queue(const char *name)
{
    return dispatch_queue_create(name,
        dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
}

uint64_t durian_host_time(void)
{
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

void durian_host_sleep(uint64_t until)
{
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    mach_wait_until(until * base.denom / base.numer);
}

static int watch_part(int queue, const char *path)
{
    int part = open(path, O_EVTONLY | O_CLOEXEC);
    struct kevent event;
    EV_SET(&event, part, EVFILT_VNODE, EV_ADD | EV_CLEAR,
        NOTE_WRITE | NOTE_EXTEND | NOTE_DELETE | NOTE_RENAME, 0, NULL);
    kevent(queue, &event, 1, NULL, 0, NULL);
    return part;
}

void durian_file_follow(const char *path, void (*changed)(void))
{
    assert(strlen(path) < PATH_MAX && "the path is too long");
    for (;;) {
        int queue = kqueue();
        assert(queue >= 0 && "failed to create the queue of file events");
        int parts[PATH_MAX];
        uint32_t count = 0;
        char part[PATH_MAX];
        for (const char *end = path; (end = strchr(end + 1, '/'));) {
            strlcpy(part, path, (size_t) (end - path) + 1);
            parts[count++] = watch_part(queue, part);
        }
        parts[count++] = watch_part(queue, path);

        changed();
        struct kevent event;
        kevent(queue, NULL, 0, &event, 1, NULL);
        usleep(SETTLE_TIME);
        close(queue);
        while (count) {
            close(parts[--count]);
        }
    }
}
