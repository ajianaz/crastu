#include "queue.h"

#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define CACHE_LINE 64

/* Positions count frames and only grow; `position & mask` is the slot. The release store of
 * `written` publishes the frames before it, the one of `taken` gives their slots back. */
struct crastu_queue {
    float *samples;
    uint64_t mask;
    uint64_t limit;
    _Atomic bool ending, ended;

    /* Written by the producer. */
    _Alignas(CACHE_LINE) _Atomic uint64_t written;

    /* Written by the consumer. */
    _Alignas(CACHE_LINE) _Atomic uint64_t taken;
    _Atomic uint64_t underruns;
    uint32_t rise;  /* frames of the fade-in that are done */
    uint32_t decay; /* frames left of the fade from `last` to silence */
    float last[2];
};

crastu_queue *crastu_queue_create(uint32_t max_frames) {
    if (max_frames == 0 || max_frames > (1u << 28)) return NULL;
    uint64_t capacity = 1;
    while (capacity < max_frames) capacity <<= 1;
    crastu_queue *queue = aligned_alloc(CACHE_LINE, sizeof *queue);
    if (queue == NULL) return NULL;
    memset(queue, 0, sizeof *queue);
    size_t bytes = (size_t)capacity * 2 * sizeof(float);
    queue->samples = malloc(bytes);
    if (queue->samples == NULL) {
        free(queue);
        return NULL;
    }
    memset(queue->samples, 0, bytes); /* now, so that the audio thread takes no page faults */
    queue->mask = capacity - 1;
    crastu_queue_reset(queue, max_frames);
    return queue;
}

void crastu_queue_destroy(crastu_queue *queue) {
    if (queue == NULL) return;
    free(queue->samples);
    free(queue);
}

void crastu_queue_reset(crastu_queue *queue, uint32_t frames) {
    queue->limit = frames <= queue->mask ? frames : queue->mask + 1;
    atomic_store(&queue->written, 0);
    atomic_store(&queue->taken, 0);
    atomic_store(&queue->underruns, 0);
    atomic_store(&queue->ending, false);
    atomic_store(&queue->ended, false);
    queue->rise = queue->decay = 0;
    queue->last[0] = queue->last[1] = 0.0f;
}

size_t crastu_queue_write(crastu_queue *queue, const float *samples, size_t count) {
    uint64_t written = atomic_load_explicit(&queue->written, memory_order_relaxed);
    uint64_t taken = atomic_load_explicit(&queue->taken, memory_order_acquire);
    uint64_t room = queue->limit - (written - taken);
    size_t frames = count / 2 < room ? count / 2 : (size_t)room;
    for (size_t i = 0; i < frames; i++) {
        size_t slot = (size_t)((written + i) & queue->mask);
        queue->samples[2 * slot] = samples[2 * i];
        queue->samples[2 * slot + 1] = samples[2 * i + 1];
    }
    atomic_store_explicit(&queue->written, written + frames, memory_order_release);
    return frames;
}

void crastu_queue_end(crastu_queue *queue) { atomic_store(&queue->ending, true); }

bool crastu_queue_ended(const crastu_queue *queue) { return atomic_load(&queue->ended); }

void crastu_queue_fade_in(crastu_queue *queue) {
    queue->rise = 0;
    queue->decay = 0;
}

void crastu_queue_read(crastu_queue *queue, float *out, size_t count) {
    size_t frames = count / 2;
    uint64_t written = atomic_load_explicit(&queue->written, memory_order_acquire);
    uint64_t taken = atomic_load_explicit(&queue->taken, memory_order_relaxed);
    bool ending = atomic_load(&queue->ending);
    uint64_t ready = ending ? 0 : written - taken;
    size_t playing = frames < ready ? frames : (size_t)ready;
    for (size_t i = 0; i < playing; i++) {
        size_t slot = (size_t)((taken + i) & queue->mask);
        float gain = 1.0f;
        if (queue->rise < CRASTU_QUEUE_FADE) gain = (float)++queue->rise / (float)CRASTU_QUEUE_FADE;
        out[2 * i] = queue->last[0] = queue->samples[2 * slot] * gain;
        out[2 * i + 1] = queue->last[1] = queue->samples[2 * slot + 1] * gain;
    }
    if (playing > 0) queue->decay = CRASTU_QUEUE_FADE;
    for (size_t i = playing; i < frames; i++) {
        float gain = 0.0f;
        if (queue->decay > 0) gain = (float)--queue->decay / (float)CRASTU_QUEUE_FADE;
        out[2 * i] = queue->last[0] * gain;
        out[2 * i + 1] = queue->last[1] * gain;
        queue->rise = 0;
    }
    if (count % 2 == 1) out[count - 1] = 0.0f;
    atomic_store_explicit(&queue->taken, taken + playing, memory_order_release);
    if (ending) {
        if (queue->decay == 0) atomic_store(&queue->ended, true);
    } else if (written > 0 && playing < frames) {
        atomic_fetch_add_explicit(&queue->underruns, frames - playing, memory_order_relaxed);
    }
}

uint64_t crastu_queue_taken(const crastu_queue *queue) {
    return atomic_load_explicit(&queue->taken, memory_order_acquire);
}

uint64_t crastu_queue_underruns(const crastu_queue *queue) {
    return atomic_load_explicit(&queue->underruns, memory_order_relaxed);
}
