#include "audio/output/sound/sound.h"

#include <assert.h>
#include <pthread.h>

#include "audio/render/renderer.h"
#include "durian/host/host.h"

#define LATE_TICKS 8
#define LEAD       (2 * TICK)

struct sound sound = {.lock = OS_UNFAIR_LOCK_INIT};

void durian_sound_set_volume(float volume)
{
    speaker.volume = volume;
}

static void play(struct durian_renderer *player)
{
    if (player && player->active) {
        durian_renderer_render(player);
        stream_write(player->stream, player->samples, FRAME);
        durian_event_signal(player->event);
    }
}

static void tick(void)
{
    os_unfair_lock_lock(&sound.lock);
    for (uint32_t i = 0; i < PLAYERS; i++) {
        play(sound.players[i]);
    }
    for (uint32_t i = 0; i < OUTPUTS; i++) {
        output_play(&sound.outputs[i]);
    }
    os_unfair_lock_unlock(&sound.lock);
}

static void run(void)
{
    durian_host_thread("sound");
    uint64_t next = speaker_clock();
    for (;;) {
        next += TICK;
        speaker_wait(next);
        uint64_t clock = speaker_clock();
        next = clock > next + LATE_TICKS * TICK ? clock : next;
        if (!durian_kernel_paused()) {
            tick();
        }
    }
}

static void start(void)
{
    speaker_open();
    durian_host_spawn(run);
}

void sound_start(void)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, start);
}

struct durian_renderer *durian_player_create(
    const void *parameters, struct object *event)
{
    sound_start();
    struct durian_renderer *player = durian_renderer_create(parameters);
    player->event = event;

    os_unfair_lock_lock(&sound.lock);
    uint32_t index = 0;
    while (index < PLAYERS && sound.players[index]) {
        index++;
    }
    assert(index < PLAYERS && "too many audio renderers");
    sound.players[index] = player;
    player->stream = stream_open(SAMPLE_CHANNELS, LEAD);
    assert(player->stream && "failed to open a stream for a renderer");
    os_unfair_lock_unlock(&sound.lock);
    return player;
}

void durian_player_destroy(struct durian_renderer *player)
{
    os_unfair_lock_lock(&sound.lock);
    for (uint32_t i = 0; i < PLAYERS; i++) {
        if (sound.players[i] == player) {
            sound.players[i] = NULL;
        }
    }
    os_unfair_lock_unlock(&sound.lock);
    player->stream->state = STREAM_CLOSING;
    durian_renderer_destroy(player);
}

void durian_player_run(struct durian_renderer *player, bool running)
{
    os_unfair_lock_lock(&sound.lock);
    os_unfair_lock_lock(&player->lock);
    player->active = running;
    player->stream->running = running;
    os_unfair_lock_unlock(&player->lock);
    os_unfair_lock_unlock(&sound.lock);
}
