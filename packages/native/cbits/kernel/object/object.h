#pragma once

#include <sys/queue.h>

#include "durian/kernel/kernel.h"

TAILQ_HEAD(list, node);

struct node {
    struct thread *thread;
    struct list *list;
    TAILQ_ENTRY(node) link;
};

struct object {
    enum object_kind kind;
    uint32_t references;
    bool signalled;
    uint64_t tag;
    struct list waiters;
    struct object *next_free;
};

struct object *object_create(enum object_kind kind, uint64_t tag);
void object_signal(struct object *object);
void object_release(struct object *object);

uint32_t handle_add(struct object *object);
struct object *handle_object(struct thread *current, uint32_t value);
struct thread *handle_thread(struct thread *current, uint32_t value);
bool handle_close(uint32_t value);
