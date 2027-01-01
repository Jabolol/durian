#include <assert.h>
#include <sched.h>
#include <stdio.h>

#include "durian/host/host.h"
#include "durian/window/power.h"
#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define CLASS_CALL       0x15
#define CLASS_HYPERVISOR 0x16
#define CLASS_CODE_FAULT 0x20
#define CLASS_DATA_FAULT 0x24
#define CLASS_SHIFT      26
#define BACKTRACE_DEPTH  24

void core_kick(struct core *core)
{
    if (core->in_guest) {
        hv_return_t ret = hv_vcpus_exit(&core->cpu, 1);
        assert(ret == HV_SUCCESS && "failed to interrupt a core");
    } else if (core->idle) {
        core->idle = false;
        dispatch_semaphore_signal(core->wake);
    }
}

static void sleep_core(struct core *core)
{
    uint64_t until = durian_host_time() + durian_power_spin(SPIN_NANOSECONDS);
    kernel_unlock();
    while (durian_host_time() < until
        && !__atomic_load_n(&core->selected, __ATOMIC_ACQUIRE)) {
        __builtin_arm_yield();
    }

    kernel_lock();
    if (core->selected || kernel.stopping) {
        return;
    }

    core->idle = true;
    kernel_unlock();
    dispatch_semaphore_wait(core->wake, DISPATCH_TIME_FOREVER);
    kernel_lock();
}

static uint32_t guest_enter(struct core *core)
{
    for (;;) {
        hv_return_t ret = hv_vcpu_run(core->cpu);
        assert(ret == HV_SUCCESS && "failed to run a core");
        if (core->exit->reason != HV_EXIT_REASON_EXCEPTION) {
            ret = hv_vcpu_set_pending_interrupt(
                core->cpu, HV_INTERRUPT_TYPE_IRQ, true);
            assert(ret == HV_SUCCESS && "failed to raise an interrupt");
            continue;
        }

        uint64_t syndrome = core->exit->exception.syndrome;
        uint64_t class = syndrome >> CLASS_SHIFT;
        if (class == CLASS_DATA_FAULT
            && machine_unwatch(core->exit->exception.physical_address)) {
            continue;
        }

        return class == CLASS_HYPERVISOR ? syndrome & 0xffff : EXIT_UNEXPECTED;
    }
}

void print_backtrace(const struct context *context)
{
    uint64_t frame = context->x[29];
    fprintf(stderr, "  called from %010llx", context->x[30]);
    for (int i = 0; i < BACKTRACE_DEPTH; i++) {
        const uint64_t *link = durian_memory_pointer(frame, 16);
        if (!link || frame & 7) {
            break;
        }

        fprintf(stderr, " %010llx", link[1]);
        frame = link[0];
    }
    fprintf(stderr, "\n");
}

void crash(struct thread *thread, const char *reason)
{
    const struct context *context = thread->context;
    fprintf(stderr, "thread %llu: %s at %010llx, address %010llx, esr %llx\n",
        thread->id, reason, context->pc, context->far, context->esr);
    for (int i = 0; i < 31; i++) {
        fprintf(stderr, "  x%-2d %016llx%s", i, context->x[i],
            i % 4 == 3 ? "\n" : "");
    }
    fprintf(stderr, "  sp  %016llx\n", context->sp);
    print_backtrace(context);
    request_post(thread, DURIAN_REQUEST_STOP, 1, 0);
}

static void crash_core(struct core *core, struct thread *thread)
{
    struct context *context = thread->context;
    hv_vcpu_get_sys_reg(core->cpu, HV_SYS_REG_ELR_EL1, &context->pc);
    hv_vcpu_get_sys_reg(core->cpu, HV_SYS_REG_ESR_EL1, &context->esr);
    hv_vcpu_get_sys_reg(core->cpu, HV_SYS_REG_FAR_EL1, &context->far);
    crash(thread, "unexpected exit");
}

static void guest_exit(struct core *core, struct thread *thread, uint32_t exit)
{
    if (exit == EXIT_INTERRUPT) {
        return;
    }
    if (exit == EXIT_UNEXPECTED) {
        crash_core(core, thread);
        return;
    }

    uint64_t syndrome = thread->context->esr;
    switch (syndrome >> CLASS_SHIFT) {
        case CLASS_CALL: call_dispatch(thread, syndrome & 0xffff); break;
        case CLASS_CODE_FAULT: crash(thread, "jump to a bad address"); break;
        case CLASS_DATA_FAULT: crash(thread, "access to a bad address"); break;
        default: crash(thread, "bad instruction");
    }
}

static void follow_clock(struct core *core)
{
    uint64_t lag = clock_lag();
    if (core->lag != lag) {
        hv_return_t ret = hv_vcpu_set_vtimer_offset(core->cpu, lag);
        assert(ret == HV_SUCCESS && "failed to set the clock of a core");
        core->lag = lag;
    }
}

static void run_core(struct core *core)
{
    struct thread *thread = core->selected;
    if (!thread) {
        sleep_core(core);
        return;
    }
    if (thread->active) {
        kernel_unlock();
        sched_yield();
        kernel_lock();
        return;
    }

    follow_clock(core);
    thread->active = true;
    machine_set_context((uint32_t) (core - kernel.cores), thread->context);
    core->in_guest = true;
    kernel_unlock();
    uint32_t exit = guest_enter(core);
    kernel_lock();
    core->in_guest = false;
    thread->active = false;
    if (kernel.stopping) {
        return;
    }

    guest_exit(core, thread, exit);
    schedule();
}

static void core_main(void)
{
    static _Atomic uint32_t started;
    uint32_t index = started++;
    struct core *core = &kernel.cores[index];
    core->wake = dispatch_semaphore_create(0);
    char name[16];
    snprintf(name, sizeof(name), "durian core %u", index);
    durian_host_thread(name);

    hv_return_t ret = hv_vcpu_create(&core->cpu, &core->exit, NULL);
    assert(ret == HV_SUCCESS && "failed to create a core");
    machine_prepare_cpu(core->cpu, index);

    kernel_lock();
    while (!kernel.stopping) {
        run_core(core);
    }
    kernel_unlock();

    ret = hv_vcpu_destroy(core->cpu);
    assert(ret == HV_SUCCESS && "failed to destroy a core");
}

void cores_create(void)
{
    for (uint32_t i = 0; i < CORE_COUNT; i++) {
        kernel.cores[i].host = durian_host_spawn(core_main);
    }
}
