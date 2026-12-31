/* A single-producer single-consumer ring of interleaved stereo f32 frames, on their way to the
 * output device. The consumer side never blocks, allocates or takes a lock, so it is safe on an
 * audio thread. Plain C11: tested on every OS. */
#ifndef CRASTU_QUEUE_H
#define CRASTU_QUEUE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct crastu_queue crastu_queue;

/* Frames over which the sound fades in after a start and out before silence. */
#define CRASTU_QUEUE_FADE 128u

/* Room for `max_frames`. NULL when out of memory or 0. */
crastu_queue *crastu_queue_create(uint32_t max_frames);
void crastu_queue_destroy(crastu_queue *queue);

/* Empties the queue and its counters, and lets it hold `frames`, at most what it was created for.
 * Only while neither side is in use. */
void crastu_queue_reset(crastu_queue *queue, uint32_t frames);

/* Producer: stores the whole frames of `samples` that fit and returns how many. */
size_t crastu_queue_write(crastu_queue *queue, const float *samples, size_t count);

/* Any thread: from the next read on, the sound fades out and the queue gives silence. */
void crastu_queue_end(crastu_queue *queue);
/* Any thread: the fade of crastu_queue_end is over. */
bool crastu_queue_ended(const crastu_queue *queue);

/* Consumer: fills `count` samples. When the queue runs dry, the last frame fades to silence and
 * the missing frames count as underruns, unless nothing was ever written. */
void crastu_queue_read(crastu_queue *queue, float *out, size_t count);
/* Consumer, or while it is not in use: the next frame read fades in, because another device
 * plays it. */
void crastu_queue_fade_in(crastu_queue *queue);

/* Any thread. Frames taken, and frames missing, since the last reset. */
uint64_t crastu_queue_taken(const crastu_queue *queue);
uint64_t crastu_queue_underruns(const crastu_queue *queue);

#endif
