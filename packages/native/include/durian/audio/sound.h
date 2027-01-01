#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "durian/kernel/kernel.h"

struct durian_renderer;
struct durian_output;

void durian_sound_set_volume(float volume);

bool durian_renderer_supported(const void *parameters);

uint64_t durian_renderer_work_buffer_size(const void *parameters);

uint32_t durian_renderer_update(struct durian_renderer *renderer,
    const void *in, size_t in_size, void *out, size_t out_size,
    void *performance, size_t performance_size);

struct durian_renderer *durian_player_create(
    const void *parameters, struct object *event);

void durian_player_destroy(struct durian_renderer *player);

void durian_player_run(struct durian_renderer *player, bool running);

struct durian_output *durian_output_create(
    uint32_t channels, struct object *event);

void durian_output_destroy(struct durian_output *output);

void durian_output_run(struct durian_output *output, bool running);

bool durian_output_append(struct durian_output *output, uint64_t tag,
    uint64_t address, uint64_t size);

uint32_t durian_output_release(
    struct durian_output *output, uint64_t *tags, uint32_t capacity);

uint32_t durian_output_pending(struct durian_output *output);

bool durian_output_contains(struct durian_output *output, uint64_t tag);

void durian_output_flush(struct durian_output *output);

void durian_output_set_volume(struct durian_output *output, float volume);

uint64_t durian_output_played(struct durian_output *output);
