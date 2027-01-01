#pragma once

#include "durian/gpu/gpu.h"

struct action {
    bool syncpoint;
    bool timestamp;
    uint32_t id;
    uint64_t address;
    uint64_t payload;
    uint32_t first;
    uint32_t last;
};

void backend_begin(void);
void backend_end_frame(void);
void backend_submit(void);
void backend_wait(uint64_t serial);
void backend_settle(uint64_t offset, uint64_t size);
uint64_t backend_owed(uint64_t offset, uint64_t size);
void backend_finish(void);
void textures_evict(uint64_t offset, uint64_t size);
void backend_after(struct action action);
const struct action *backend_releasing(uint64_t address);
void backend_present(const struct durian_surface *surface);
void backend_ahead(void);
void ram_prepare(void);
void semaphore_write(const struct action *action);
