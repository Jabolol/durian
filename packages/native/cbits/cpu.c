#include <Hypervisor/Hypervisor.h>
#include <assert.h>
#include <libkern/OSCacheControl.h>
#include <string.h>

#include "durian/cpu.h"

#define CODE_ADDRESS 0x10000
#define CODE_SIZE    0x4000
#define CPSR_EL1     0x3c5

void durian_machine_create(void)
{
    hv_return_t ret = hv_vm_create(NULL);
    assert(ret == HV_SUCCESS && "failed to create the vm");
}

void durian_machine_destroy(void)
{
    hv_return_t ret = hv_vm_destroy();
    assert(ret == HV_SUCCESS && "failed to destroy the vm");
}

static void *map_code(const uint32_t *instructions, size_t count)
{
    void *code;
    hv_return_t ret = hv_vm_allocate(&code, CODE_SIZE, HV_ALLOCATE_DEFAULT);
    assert(ret == HV_SUCCESS && "failed to allocate the code");

    size_t size = count * sizeof(*instructions);
    memcpy(code, instructions, size);
    sys_icache_invalidate(code, size);

    ret = hv_vm_map(
        code, CODE_ADDRESS, CODE_SIZE, HV_MEMORY_READ | HV_MEMORY_EXEC);
    assert(ret == HV_SUCCESS && "failed to map the code");

    return code;
}

static void unmap_code(void *code)
{
    hv_return_t ret = hv_vm_unmap(CODE_ADDRESS, CODE_SIZE);
    assert(ret == HV_SUCCESS && "failed to unmap the code");

    ret = hv_vm_deallocate(code, CODE_SIZE);
    assert(ret == HV_SUCCESS && "failed to free the code");
}

static hv_vcpu_t create_vcpu(hv_vcpu_exit_t **exit_info)
{
    hv_vcpu_t vcpu;
    hv_return_t ret = hv_vcpu_create(&vcpu, exit_info, NULL);
    assert(ret == HV_SUCCESS && "failed to create the vcpu");

    ret = hv_vcpu_set_reg(vcpu, HV_REG_PC, CODE_ADDRESS);
    assert(ret == HV_SUCCESS && "failed to set pc");

    ret = hv_vcpu_set_reg(vcpu, HV_REG_CPSR, CPSR_EL1);
    assert(ret == HV_SUCCESS && "failed to set cpsr");

    return vcpu;
}

static void destroy_vcpu(hv_vcpu_t vcpu)
{
    hv_return_t ret = hv_vcpu_destroy(vcpu);
    assert(ret == HV_SUCCESS && "failed to destroy the vcpu");
}

static uint64_t read_x0(hv_vcpu_t vcpu)
{
    uint64_t x0;
    hv_return_t ret = hv_vcpu_get_reg(vcpu, HV_REG_X0, &x0);
    assert(ret == HV_SUCCESS && "failed to read x0");

    return x0;
}

void durian_cpu_run(const uint32_t *instructions, size_t count,
    uint32_t *exit_reason, uint64_t *x0)
{
    hv_vcpu_exit_t *exit_info;
    void *code = map_code(instructions, count);
    hv_vcpu_t vcpu = create_vcpu(&exit_info);

    hv_return_t ret = hv_vcpu_run(vcpu);
    assert(ret == HV_SUCCESS && "failed to run the vcpu");

    *exit_reason = exit_info->reason;
    *x0 = read_x0(vcpu);

    destroy_vcpu(vcpu);
    unmap_code(code);
}
