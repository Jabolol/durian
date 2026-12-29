#include <Hypervisor/Hypervisor.h>

#include "durian/cpu.h"

bool durian_probe_hypervisor(void)
{
    if (hv_vm_create(NULL) != HV_SUCCESS) {
        return false;
    }

    hv_vm_destroy();
    return true;
}
