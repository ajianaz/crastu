/* The default input device as mono f32 at the device's own rate. One opaque handle, no globals.
 * start, stop, read and destroy are called by one thread at a time; level and dropped by any. */
#ifndef CRASTU_MIC_H
#define CRASTU_MIC_H

#include <stddef.h>
#include <stdint.h>

typedef struct crastu_mic crastu_mic;

/* What start returns. mac_audio.blood reads the same numbers. */
enum {
    CRASTU_MIC_STARTED = 0,
    CRASTU_MIC_ALREADY_RUNNING = 1,
    CRASTU_MIC_DENIED = 2,
    CRASTU_MIC_NOT_ASKED = 3,
    CRASTU_MIC_NO_DEVICE = 4,
    CRASTU_MIC_DEVICE_ERROR = 5,
    CRASTU_MIC_TIMED_OUT = 6,
    CRASTU_MIC_UNSUPPORTED = 7,
};

/* NULL when out of memory. Never captures and never shows a permission prompt. */
crastu_mic *crastu_mic_create(void);
void crastu_mic_destroy(crastu_mic *mic);

/* Returns within about five seconds, and never shows a permission prompt. CRASTU_MIC_STARTED
 * empties the ring; every other result keeps what it holds. `os_status` is 0 or the system's
 * error number. */
int32_t crastu_mic_start(crastu_mic *mic, int32_t *os_status);

/* Ends the capture. The samples stay readable until the next start. */
void crastu_mic_stop(crastu_mic *mic);

/* See crastu_ring_read. */
size_t crastu_mic_read(crastu_mic *mic, float *out, size_t cap, uint32_t *rate);
/* 0 when nothing is being captured. */
float crastu_mic_level(const crastu_mic *mic);
/* Frames lost since the last start, at the device's rate. */
uint64_t crastu_mic_dropped(const crastu_mic *mic);

#endif
