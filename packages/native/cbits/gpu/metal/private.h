#pragma once

#import "gpu/metal/metal.h"

void batches_create(void);
void compiler_create(void);

void metal_retire(void);
void metal_break_frame(void);

void garbage_end_frame(void);
void garbage_collect(void);

void uploads_create(void);
uint64_t uploads_end(void);
void uploads_release(uint64_t end);

void pages_create(void);
void ram_follow(void);
