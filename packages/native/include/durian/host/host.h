#pragma once

#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdint.h>

struct thread;

struct durian_extent {
    uint64_t start;
    uint64_t source;
    uint64_t size;
};

void durian_host_thread(const char *name);

pthread_t durian_host_spawn(void (*run)(void));

dispatch_queue_t durian_host_queue(const char *name);

uint64_t durian_host_time(void);

void durian_host_sleep(uint64_t until);

void durian_file_follow(const char *path, void (*changed)(void));

void durian_storage_create(
    const char *path, const struct durian_extent *extents, uint64_t count);

void durian_storage_read(
    struct thread *thread, uint64_t offset, uint64_t address, uint64_t size);
