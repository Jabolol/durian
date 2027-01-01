#pragma once

#define CONTEXT_SP   248
#define CONTEXT_PC   256
#define CONTEXT_TLS  272
#define CONTEXT_FPCR 288
#define CONTEXT_ESR  304
#define CONTEXT_V    320

#define CORE_COUNT 4
#define CORE_FLUSH 8

#define EXIT_SYNC       0
#define EXIT_INTERRUPT  1
#define EXIT_UNEXPECTED 2

#ifndef __ASSEMBLER__

#include <Hypervisor/Hypervisor.h>
#include <stdbool.h>
#include <stdint.h>

struct context {
    uint64_t x[31];
    uint64_t sp;
    uint64_t pc;
    uint64_t state;
    uint64_t tls;
    uint64_t block;
    uint64_t fpcr;
    uint64_t fpsr;
    uint64_t esr;
    uint64_t far;
    __uint128_t v[32];
};

_Static_assert(offsetof(struct context, sp) == CONTEXT_SP, "sp");
_Static_assert(offsetof(struct context, pc) == CONTEXT_PC, "pc");
_Static_assert(offsetof(struct context, tls) == CONTEXT_TLS, "tls");
_Static_assert(offsetof(struct context, fpcr) == CONTEXT_FPCR, "fpcr");
_Static_assert(offsetof(struct context, esr) == CONTEXT_ESR, "esr");
_Static_assert(offsetof(struct context, v) == CONTEXT_V, "v");

struct context *machine_context(uint32_t index);
void machine_set_context(uint32_t core, const struct context *context);
void machine_prepare_cpu(hv_vcpu_t cpu, uint32_t core);
bool machine_unwatch(uint64_t address);

#endif
