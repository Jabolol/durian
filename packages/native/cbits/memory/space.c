#include "memory/space.h"

#include <assert.h>
#include <string.h>
#include <sys/mman.h>

#include "durian/kernel/memory.h"

#define CORES_OFFSET   0x4000ull
#define CONTEXT_OFFSET 0x8000ull
#define FRAME_COUNT    (DURIAN_ADDRESS_SPACE / DURIAN_PAGE_SIZE)

#define MAIR_NORMAL     0xffull
#define TCR_TWO_HALVES  0x1b5193519ull
#define CPACR_FLOATS    (3ull << 20)
#define SCTLR_TRANSLATE 0x34d5d805ull
#define STATE_KERNEL    0x3c5ull

struct space space;

static void *reserve(uint64_t size)
{
    void *bytes = mmap(NULL, size, PROT_READ | PROT_WRITE,
        MAP_ANON | MAP_PRIVATE | MAP_NORESERVE, -1, 0);
    assert(bytes != MAP_FAILED && "failed to reserve memory");
    return bytes;
}

static void expose(uint8_t *bytes, uint64_t address, uint64_t size)
{
    hv_return_t ret = hv_vm_map(bytes, address, size,
        HV_MEMORY_READ | HV_MEMORY_WRITE | HV_MEMORY_EXEC);
    assert(ret == HV_SUCCESS && "failed to map memory into the vm");
}

static void copy_vectors(void)
{
    size_t size = (size_t) (durian_vectors_end - durian_vectors);
    memcpy(space.kernel, durian_vectors, size);
    __builtin___clear_cache(
        (char *) space.kernel, (char *) space.kernel + size);
}

void durian_memory_create(void)
{
    hv_return_t ret = hv_vm_create(NULL);
    assert(ret == HV_SUCCESS && "failed to create the vm");

    space.ram = reserve(DURIAN_RAM_SIZE);
    space.kernel = reserve(KERNEL_SIZE);
    space.frames = reserve(FRAME_COUNT * sizeof(uint32_t));
    tables_create();
    copy_vectors();
    expose(space.ram, RAM_BASE, DURIAN_RAM_SIZE);
    expose(space.kernel, KERNEL_BASE, KERNEL_SIZE);
}

uint8_t *durian_memory_ram(void)
{
    return space.ram;
}

struct context *machine_context(uint32_t index)
{
    return (struct context *) (space.kernel + CONTEXT_OFFSET) + index;
}

struct core_block *core_block(uint32_t core)
{
    return (struct core_block *) (space.kernel + CORES_OFFSET) + core;
}

void machine_set_context(uint32_t core, const struct context *context)
{
    core_block(core)->next = KERNEL_ADDRESS + kernel_offset(context);
}

static void set_system(hv_vcpu_t cpu, hv_sys_reg_t reg, uint64_t value)
{
    hv_return_t ret = hv_vcpu_set_sys_reg(cpu, reg, value);
    assert(ret == HV_SUCCESS && "failed to set a system register");
}

void machine_prepare_cpu(hv_vcpu_t cpu, uint32_t core)
{
    set_system(cpu, HV_SYS_REG_MAIR_EL1, MAIR_NORMAL);
    set_system(cpu, HV_SYS_REG_TCR_EL1, TCR_TWO_HALVES);
    set_system(cpu, HV_SYS_REG_TTBR0_EL1,
        KERNEL_BASE + kernel_offset(space.user_root));
    set_system(cpu, HV_SYS_REG_TTBR1_EL1,
        KERNEL_BASE + kernel_offset(space.kernel_root));
    set_system(cpu, HV_SYS_REG_VBAR_EL1, KERNEL_ADDRESS);
    set_system(cpu, HV_SYS_REG_CPACR_EL1, CPACR_FLOATS);
    set_system(cpu, HV_SYS_REG_CNTKCTL_EL1, 0);
    set_system(cpu, HV_SYS_REG_SCTLR_EL1, SCTLR_TRANSLATE);
    set_system(cpu, HV_SYS_REG_TPIDR_EL1,
        KERNEL_ADDRESS + kernel_offset(core_block(core)));

    uint64_t resume = (uint64_t) (durian_resume - durian_vectors);
    hv_return_t ret = hv_vcpu_set_reg(cpu, HV_REG_PC, KERNEL_ADDRESS + resume);
    assert(ret == HV_SUCCESS && "failed to set pc");
    ret = hv_vcpu_set_reg(cpu, HV_REG_CPSR, STATE_KERNEL);
    assert(ret == HV_SUCCESS && "failed to set cpsr");
    ret = hv_vcpu_set_vtimer_mask(cpu, true);
    assert(ret == HV_SUCCESS && "failed to mask the timer");
}
