#include "audio/output/speaker/speaker.h"

#include <dispatch/dispatch.h>
#include <string.h>

#include "durian/host/host.h"

#define STALL_TIME 100000000
#define POLL_TIME  500000

struct speaker speaker = {.lock = OS_UNFAIR_LOCK_INIT};

static uint64_t position_at(struct moment moment, uint64_t time)
{
    uint64_t elapsed = (time - moment.time) * SPEAKER_RATE / NSEC_PER_SEC;
    return moment.position
        + (elapsed < moment.frames ? elapsed : moment.frames);
}

static uint64_t time_of(struct moment moment, uint64_t frames)
{
    return moment.time + frames * NSEC_PER_SEC / SPEAKER_RATE;
}

static bool has_stalled(struct moment moment, uint64_t time)
{
    uint64_t end = time_of(moment, moment.frames);
    return time >= end + (moment.silent ? 0 : STALL_TIME);
}

static void follow_volume(float *out, uint32_t frames)
{
    float volume = speaker.volume;
    float gain = speaker.gain;
    if (gain == 1 && volume == 1) {
        return;
    }

    float step = (volume - gain) / (float) frames;
    for (uint32_t i = 0; i < frames; i++) {
        gain += step;
        out[i * 2] *= gain;
        out[i * 2 + 1] *= gain;
    }
    speaker.gain = volume;
}

void speaker_fill(float *out, uint32_t frames)
{
    if (!os_unfair_lock_trylock(&speaker.lock)) {
        memset(out, 0, frames * 2 * sizeof(float));
        return;
    }

    struct moment last = speaker.moment;
    uint64_t time = durian_host_time();
    speaker.moment = (struct moment) {
        .time = time,
        .position = last.silent ? position_at(last, time)
                                : last.position + last.frames,
        .frames = frames,
    };
    speaker_mix(out, frames);
    follow_volume(out, frames);
    os_unfair_lock_unlock(&speaker.lock);
}

static void play_silently(void)
{
    float ignored[TICK * 2];
    if (!os_unfair_lock_trylock(&speaker.lock)) {
        return;
    }

    struct moment last = speaker.moment;
    uint64_t time = durian_host_time();
    if (has_stalled(last, time)) {
        uint64_t end = time_of(last, last.frames);
        speaker.moment = (struct moment) {
            .time = last.silent && time - end < STALL_TIME ? end : time,
            .position = last.position + last.frames,
            .frames = TICK,
            .silent = true,
        };
        speaker_mix(ignored, TICK);
    }
    os_unfair_lock_unlock(&speaker.lock);
}

uint64_t speaker_clock(void)
{
    struct moment moment = speaker.moment;
    uint64_t time = durian_host_time();
    return position_at(moment, time > moment.time ? time : moment.time);
}

void speaker_wait(uint64_t position)
{
    while (speaker_clock() < position) {
        struct moment moment = speaker.moment;
        uint64_t time = durian_host_time();
        if (has_stalled(moment, time)) {
            play_silently();
            continue;
        }

        uint64_t left =
            position > moment.position ? position - moment.position : 0;
        uint64_t reached = left <= moment.frames
            ? time_of(moment, left) + 1
            : time_of(moment, moment.frames);
        durian_host_sleep(reached > time ? reached : time + POLL_TIME);
    }
}

void speaker_open(void)
{
    speaker.moment = (struct moment) {.time = durian_host_time()};
    speaker_open_device();
}
