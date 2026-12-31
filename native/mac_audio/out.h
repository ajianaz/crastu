/* The default output device, fed with interleaved stereo f32. One opaque handle, no globals.
 * start, write, stop and destroy are called by one thread at a time; the rest by any. */
#ifndef CRASTU_OUT_H
#define CRASTU_OUT_H

#include <stddef.h>
#include <stdint.h>

typedef struct crastu_out crastu_out;

/* What start returns. speaker.blood reads the same numbers. */
enum {
    CRASTU_OUT_STARTED = 0,
    CRASTU_OUT_NO_DEVICE = 1,
    CRASTU_OUT_DEVICE_ERROR = 2,
    CRASTU_OUT_TIMED_OUT = 3,
    CRASTU_OUT_BAD_RATE = 4,
    CRASTU_OUT_UNSUPPORTED = 5,
};

/* NULL when out of memory. Opens nothing. */
crastu_out *crastu_out_create(void);
void crastu_out_destroy(crastu_out *out);

/* Starts the device with an empty queue of one second. `rate` is that of the samples; the system
 * converts. Returns within about five seconds. A second start begins anew. `os_status` is 0 or the
 * system's error number. */
int32_t crastu_out_start(crastu_out *out, uint32_t rate, int32_t *os_status);

/* Never blocks. Returns the frames stored; see crastu_queue_write. */
size_t crastu_out_write(crastu_out *out, const float *samples, size_t count);

/* Fades out and stops the device. The counters keep their values until the next start. */
void crastu_out_stop(crastu_out *out);

/* Frames heard since the last start: those the device took, less its own delay. */
uint64_t crastu_out_position(const crastu_out *out);
/* See crastu_queue_read. */
uint64_t crastu_out_underruns(const crastu_out *out);

#endif
