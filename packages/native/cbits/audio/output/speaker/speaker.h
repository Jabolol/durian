#pragma once

#include <os/lock.h>
#include <stdbool.h>
#include <stdint.h>

enum {
    SPEAKER_RATE = 48000,
    STREAMS = 16,
    STREAM_CAPACITY = 16384,
    TICK = 240,
};

enum stream_state {
    STREAM_FREE,
    STREAM_OPEN,
    STREAM_CLOSING,
};

struct durian_stream {
    _Atomic enum stream_state state;
    _Atomic bool running;
    _Atomic float volume;
    _Atomic uint64_t written;
    _Atomic uint64_t played;
    _Atomic uint64_t discarded;
    uint32_t channels;
    uint32_t lead;
    bool filling;
    float gain;
    float tail[2];
    int16_t samples[STREAM_CAPACITY][2];
};

struct moment {
    uint64_t time;
    uint64_t position : 48;
    uint64_t frames : 15;
    uint64_t silent : 1;
};

extern struct speaker {
    os_unfair_lock lock;
    float gain;
    _Atomic float volume;
    _Atomic struct moment moment;
    struct durian_stream streams[STREAMS];
} speaker;

struct durian_stream *stream_open(uint32_t channels, uint32_t lead);

uint32_t stream_write(
    struct durian_stream *stream, const int16_t *samples, uint32_t frames);

void speaker_open(void);

void speaker_open_device(void);

uint64_t speaker_clock(void);

void speaker_wait(uint64_t position);

void speaker_fill(float *out, uint32_t frames);

void speaker_mix(float *out, uint32_t frames);
