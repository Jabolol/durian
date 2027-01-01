#pragma once

#include <stdbool.h>
#include <stdint.h>

void *durian_window_create(
    const char *title, const char *config, uint32_t width, uint32_t rate);

void durian_window_set_width(uint32_t width);

void durian_window_set_full_screen(bool full_screen);

void durian_window_settle(void);

void durian_window_set_hud(bool shown);

void durian_window_run(void);

void durian_window_close(void);

void durian_album_keep(const char *path);

void durian_album_update(void);

void durian_album_save(void);

void durian_input_bind(uint32_t control, uint16_t key);

void durian_input_create(uint8_t *shared);
