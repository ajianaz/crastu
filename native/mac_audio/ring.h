/* A single-producer single-consumer ring of mono f32 samples. The producer side never blocks,
 * allocates or takes a lock, so it is safe on an audio thread. Plain C11: tested on every OS. */
#ifndef CRASTU_RING_H
#define CRASTU_RING_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct crastu_ring crastu_ring;

/* Room for at least `min_samples`, rounded up to a power of two. NULL when out of memory or 0. */
crastu_ring *crastu_ring_create(uint32_t min_samples);
void crastu_ring_destroy(crastu_ring *ring);
uint32_t crastu_ring_capacity(const crastu_ring *ring);

/* Empties the ring and its counters. Only while neither side is in use. */
void crastu_ring_reset(crastu_ring *ring);

/* Producer: samples pushed from now on have this rate. False for a rate outside 1..=384000, or
 * when the consumer has not yet read past the last CRASTU_RING_MARKS changes. */
#define CRASTU_RING_MARKS 16u
#define CRASTU_RING_MAX_RATE 384000u
bool crastu_ring_set_rate(crastu_ring *ring, uint32_t rate);

/* Producer: averages interleaved `channels` into mono and stores it. `count` is samples, not
 * frames; a partial last frame is ignored. When the ring is full the newest frames are dropped
 * and counted. Returns the frames stored. */
size_t crastu_ring_push(crastu_ring *ring, const float *data, size_t count, uint32_t channels);

/* Producer: counts frames that never reached the ring. */
void crastu_ring_add_dropped(crastu_ring *ring, uint64_t frames);

/* Consumer: moves up to `cap` samples into `out`, oldest first, and writes their rate. One call
 * never crosses a rate change, so call again until it returns 0. */
size_t crastu_ring_read(crastu_ring *ring, float *out, size_t cap, uint32_t *rate);

/* Any thread. */
uint64_t crastu_ring_dropped(const crastu_ring *ring);
/* Peak of the last 50 to 100 ms of input, 0.0 to 1.0. */
float crastu_ring_level(const crastu_ring *ring);

#endif
