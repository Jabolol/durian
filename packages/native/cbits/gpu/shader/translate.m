#import "gpu/shader/translate.h"

#include <assert.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#import "gpu/metal/metal.h"
#import "gpu/shader/script.h"

#define AHEAD_LIMIT 4

static struct {
    pthread_mutex_t lock;
    pthread_cond_t wanted;
    pthread_cond_t finished;
    struct translation *first;
    struct translation **ahead;
    uint32_t running;
} service = {
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .wanted = PTHREAD_COND_INITIALIZER,
    .finished = PTHREAD_COND_INITIALIZER,
    .ahead = &service.first,
};

void translate_place(struct translation **at, struct translation *translation)
{
    while (*at && (*at)->turn <= translation->turn) {
        at = &(*at)->next;
    }
    translation->next = *at;
    *at = translation;
}

void translate_later(struct translation *translation, bool ahead)
{
    translation->request.id = (uint64_t) translation;
    pthread_mutex_lock(&service.lock);
    if (ahead) {
        translate_place(service.ahead, translation);
    } else {
        translation->next = *service.ahead;
        *service.ahead = translation;
        service.ahead = &translation->next;
    }
    pthread_cond_signal(&service.wanted);
    pthread_mutex_unlock(&service.lock);
}

static void hurry(struct translation *translation)
{
    struct translation **at = &service.first;
    while (*at && *at != translation) {
        at = &(*at)->next;
    }
    if (!*at) {
        return;
    }

    if (service.ahead == &translation->next) {
        service.ahead = at;
    }
    *at = translation->next;
    translation->next = service.first;
    service.first = translation;
    if (service.ahead == &service.first) {
        service.ahead = &translation->next;
    }
    pthread_cond_signal(&service.wanted);
}

void translate_wait(struct translation *translation)
{
    pthread_mutex_lock(&service.lock);
    hurry(translation);
    while (!atomic_load(&translation->done)) {
        pthread_cond_wait(&service.finished, &service.lock);
    }
    pthread_mutex_unlock(&service.lock);
}

static bool has_turn(void)
{
    return service.first
        && (service.ahead != &service.first || service.running < AHEAD_LIMIT);
}

void durian_shader_next(struct durian_shader_request *request)
{
    pthread_mutex_lock(&service.lock);
    while (!has_turn()) {
        pthread_cond_wait(&service.wanted, &service.lock);
    }
    struct translation *translation = service.first;
    translation->ahead = service.ahead == &service.first;
    service.running += translation->ahead;
    service.first = translation->next;
    if (service.ahead == &translation->next) {
        service.ahead = &service.first;
    }
    *request = translation->request;
    pthread_mutex_unlock(&service.lock);
}

static void finish(struct translation *translation)
{
    if (translation->finished) {
        translation->finished(translation);
    }
    pthread_mutex_lock(&service.lock);
    service.running -= translation->ahead;
    atomic_store(&translation->done, true);
    pthread_cond_broadcast(&service.finished);
    pthread_cond_signal(&service.wanted);
    pthread_mutex_unlock(&service.lock);
}

void durian_shader_finish(uint64_t id, const uint8_t *bytes, uint32_t size,
    const struct durian_shader_function *functions, uint32_t count)
{
    struct translation *translation = (struct translation *) id;
    struct durian_shader_function *kept = malloc(count * sizeof(*kept));
    assert(kept && "failed to keep shader functions");
    memcpy(kept, functions, count * sizeof(*kept));
    for (uint32_t i = 0; i < count; i++) {
        translation->functions[kept[i].role] = &kept[i];
        if (kept[i].script) {
            translation->script = script_keep(&kept[i]);
            kept[i].script = NULL;
        }
    }
    translation->wants_tables = false;
    @autoreleasepool {
        NSError *error = nil;
        dispatch_data_t data = dispatch_data_create(
            bytes, size, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
        translation->library = [metal.device newLibraryWithData:data
                                                          error:&error];
        if (!translation->library) {
            gpu_report("%s", error.localizedDescription.UTF8String);
        }
        finish(translation);
    }
}

void durian_shader_fail(
    uint64_t id, const uint8_t *reason, uint32_t size, bool jump_table)
{
    struct translation *translation = (struct translation *) id;
    bool half = translation->request.environment.kind == DURIAN_SHADER_HALF;
    if (!jump_table && !half) {
        gpu_report("shader: %.*s", (int) size, (const char *) reason);
    }
    translation->wants_tables = jump_table;
    finish(translation);
}
