#include <assert.h>
#include <mach/mach.h>
#include <mach/mach_time.h>

#include "durian/host/host.h"
#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define ROTATE_PERIOD   10000000ull
#define ROTATE_PRIORITY 59
#define ROTATE_LAST     63

struct timer {
    uint64_t deadline;
    struct thread *thread;
};

static struct {
    struct timer all[THREAD_COUNT];
    int32_t count;
    uint64_t sleeping_until;
    uint64_t next_rotation;
    dispatch_semaphore_t changed;
    pthread_t host;
} timers;

void timer_start(struct thread *thread, uint64_t timeout)
{
    uint64_t now = durian_kernel_time();
    if (timeout > INT64_MAX - now) {
        return;
    }

    thread->timer = timers.count;
    timers.all[timers.count++] = (struct timer) {now + timeout, thread};
    if (now + timeout < timers.sleeping_until) {
        dispatch_semaphore_signal(timers.changed);
    }
}

void timer_remove(struct thread *thread)
{
    if (thread->timer >= 0) {
        struct timer last = timers.all[--timers.count];
        timers.all[thread->timer] = last;
        last.thread->timer = thread->timer;
        thread->timer = -1;
    }
}

static struct timer earliest(void)
{
    struct timer first = {.deadline = FOREVER};
    for (int32_t i = 0; i < timers.count; i++) {
        if (timers.all[i].deadline < first.deadline) {
            first = timers.all[i];
        }
    }
    return first;
}

static void rotate(uint64_t now)
{
    if (now < timers.next_rotation) {
        return;
    }

    timers.next_rotation = now + ROTATE_PERIOD;
    for (int32_t i = 0; i < CORE_COUNT; i++) {
        int32_t priority = i == CORE_COUNT - 1 ? ROTATE_LAST : ROTATE_PRIORITY;
        const struct node *first =
            TAILQ_FIRST(&kernel.cores[i].ready[priority]);
        if (first && TAILQ_NEXT(first, link)) {
            thread_yield(first->thread);
        }
    }
}

static uint64_t advance(void)
{
    uint64_t now = durian_kernel_time();
    struct timer next = earliest();
    while (next.deadline <= now) {
        bool sleeping = next.thread->state == THREAD_SLEEPING;
        thread_wake(next.thread, sleeping ? RESULT_OK : RESULT_TIMED_OUT);
        next = earliest();
    }
    rotate(now);
    schedule();
    if (durian_kernel_paused()) {
        return now + NSEC_PER_SEC;
    }
    return next.deadline < timers.next_rotation ? next.deadline
                                                : timers.next_rotation;
}

static void be_punctual(void)
{
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    uint32_t millisecond = (uint32_t) (1000000ull * base.denom / base.numer);
    thread_time_constraint_policy_data_t policy = {
        .period = millisecond,
        .computation = millisecond / 10,
        .constraint = millisecond / 2,
        .preemptible = true,
    };
    kern_return_t ret = thread_policy_set(
        pthread_mach_thread_np(pthread_self()), THREAD_TIME_CONSTRAINT_POLICY,
        (thread_policy_t) &policy, THREAD_TIME_CONSTRAINT_POLICY_COUNT);
    assert(ret == KERN_SUCCESS && "failed to set the timer policy");
}

static void timer_main(void)
{
    durian_host_thread("durian timer");
    be_punctual();

    kernel_lock();
    while (!kernel.stopping) {
        uint64_t until = advance();
        timers.sleeping_until = until;
        kernel_unlock();
        int64_t wait = (int64_t) (until - durian_kernel_time());
        dispatch_semaphore_wait(
            timers.changed, dispatch_time(DISPATCH_TIME_NOW, wait));
        kernel_lock();
    }
    kernel_unlock();
}

void timers_create(void)
{
    timers.changed = dispatch_semaphore_create(0);
    timers.host = durian_host_spawn(timer_main);
}

void timers_wake(void)
{
    dispatch_semaphore_signal(timers.changed);
}

void timers_destroy(void)
{
    timers_wake();
    pthread_join(timers.host, NULL);
}
