#include "ring.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define CACHE_LINE 64
#define LEVEL_WINDOWS_PER_SECOND 20u

typedef struct {
    uint64_t at; /* position of the first sample with this rate */
    uint32_t rate;
} rate_mark;

/* Positions only grow; `position & mask` is the slot. The release store of `written` publishes
 * the samples before it, the one of `consumed` gives their slots back. */
struct crastu_ring {
    float *samples;
    uint64_t mask;
    rate_mark marks[CRASTU_RING_MARKS];

    /* Written by the producer. */
    _Alignas(CACHE_LINE) _Atomic uint64_t written;
    _Atomic uint32_t marks_written;
    _Atomic uint64_t dropped;
    _Atomic float level;
    float window_peak, last_peak;
    uint32_t window_length, window_seen;

    /* Written by the consumer. */
    _Alignas(CACHE_LINE) _Atomic uint64_t consumed;
    _Atomic uint32_t marks_consumed;
    uint32_t rate;
};

crastu_ring *crastu_ring_create(uint32_t min_samples) {
    if (min_samples == 0 || min_samples > (1u << 30)) return NULL;
    uint64_t capacity = 1;
    while (capacity < min_samples) capacity <<= 1;
    crastu_ring *ring = aligned_alloc(CACHE_LINE, sizeof *ring);
    if (ring == NULL) return NULL;
    memset(ring, 0, sizeof *ring);
    ring->samples = malloc((size_t)capacity * sizeof(float));
    if (ring->samples == NULL) {
        free(ring);
        return NULL;
    }
    /* Touch every page now, so that the audio thread does not take the page faults. */
    volatile float *touch = ring->samples;
    for (uint64_t i = 0; i < capacity; i += 1024) touch[i] = 0.0f;
    ring->mask = capacity - 1;
    crastu_ring_reset(ring);
    return ring;
}

void crastu_ring_destroy(crastu_ring *ring) {
    if (ring == NULL) return;
    free(ring->samples);
    free(ring);
}

uint32_t crastu_ring_capacity(const crastu_ring *ring) { return (uint32_t)(ring->mask + 1); }

static void reset_level(crastu_ring *ring, uint32_t rate) {
    ring->window_peak = ring->last_peak = 0.0f;
    ring->window_seen = 0;
    ring->window_length = rate / LEVEL_WINDOWS_PER_SECOND + 1;
    atomic_store_explicit(&ring->level, 0.0f, memory_order_relaxed);
}

void crastu_ring_reset(crastu_ring *ring) {
    atomic_store(&ring->written, 0);
    atomic_store(&ring->consumed, 0);
    atomic_store(&ring->marks_written, 0);
    atomic_store(&ring->marks_consumed, 0);
    atomic_store(&ring->dropped, 0);
    ring->rate = 0;
    reset_level(ring, 0);
}

bool crastu_ring_set_rate(crastu_ring *ring, uint32_t rate) {
    if (rate == 0 || rate > CRASTU_RING_MAX_RATE) return false;
    uint32_t mark = atomic_load_explicit(&ring->marks_written, memory_order_relaxed);
    uint32_t seen = atomic_load_explicit(&ring->marks_consumed, memory_order_acquire);
    if (mark - seen >= CRASTU_RING_MARKS) return false;
    ring->marks[mark % CRASTU_RING_MARKS] = (rate_mark){
        .at = atomic_load_explicit(&ring->written, memory_order_relaxed),
        .rate = rate,
    };
    atomic_store_explicit(&ring->marks_written, mark + 1, memory_order_release);
    reset_level(ring, rate);
    return true;
}

static void meter(crastu_ring *ring, float sample) {
    float magnitude = fabsf(sample);
    if (magnitude > ring->window_peak) ring->window_peak = magnitude;
    if (++ring->window_seen >= ring->window_length) {
        ring->last_peak = ring->window_peak;
        ring->window_peak = 0.0f;
        ring->window_seen = 0;
    }
}

size_t crastu_ring_push(crastu_ring *ring, const float *data, size_t count, uint32_t channels) {
    if (channels == 0) return 0;
    size_t frames = count / channels;
    uint64_t written = atomic_load_explicit(&ring->written, memory_order_relaxed);
    uint64_t consumed = atomic_load_explicit(&ring->consumed, memory_order_acquire);
    uint64_t room = ring->mask + 1 - (written - consumed);
    size_t stored = frames < room ? frames : (size_t)room;
    for (size_t frame = 0; frame < frames; frame++) {
        float sum = 0.0f;
        for (uint32_t channel = 0; channel < channels; channel++) sum += *data++;
        float mono = sum / (float)channels;
        if (!isfinite(mono)) mono = 0.0f;
        meter(ring, mono);
        if (frame < stored) ring->samples[(written + frame) & ring->mask] = mono;
    }
    atomic_store_explicit(&ring->written, written + stored, memory_order_release);
    float peak = fmaxf(ring->window_peak, ring->last_peak);
    atomic_store_explicit(&ring->level, fminf(peak, 1.0f), memory_order_relaxed);
    if (stored < frames) crastu_ring_add_dropped(ring, frames - stored);
    return stored;
}

void crastu_ring_add_dropped(crastu_ring *ring, uint64_t frames) {
    atomic_fetch_add_explicit(&ring->dropped, frames, memory_order_relaxed);
}

size_t crastu_ring_read(crastu_ring *ring, float *out, size_t cap, uint32_t *rate) {
    /* `written` first: whoever sees a sample then also sees the mark that was set before it. */
    uint64_t written = atomic_load_explicit(&ring->written, memory_order_acquire);
    uint64_t consumed = atomic_load_explicit(&ring->consumed, memory_order_relaxed);
    uint32_t marks = atomic_load_explicit(&ring->marks_written, memory_order_acquire);
    uint32_t mark = atomic_load_explicit(&ring->marks_consumed, memory_order_relaxed);
    uint64_t end = written;
    for (; mark != marks; mark++) {
        rate_mark next = ring->marks[mark % CRASTU_RING_MARKS];
        if (next.at > consumed) {
            if (next.at < end) end = next.at;
            break;
        }
        ring->rate = next.rate;
    }
    atomic_store_explicit(&ring->marks_consumed, mark, memory_order_release);
    size_t count = (size_t)(end - consumed);
    if (count > cap) count = cap;
    for (size_t i = 0; i < count; i++) out[i] = ring->samples[(consumed + i) & ring->mask];
    atomic_store_explicit(&ring->consumed, consumed + count, memory_order_release);
    *rate = ring->rate;
    return count;
}

uint64_t crastu_ring_dropped(const crastu_ring *ring) {
    return atomic_load_explicit(&ring->dropped, memory_order_relaxed);
}

float crastu_ring_level(const crastu_ring *ring) {
    return atomic_load_explicit(&ring->level, memory_order_relaxed);
}
