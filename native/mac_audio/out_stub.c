/* The systems without an output yet: everything links, and start says so. */
#include "out.h"

#include <stdlib.h>

struct crastu_out {
    char unused;
};

crastu_out *crastu_out_create(void) { return calloc(1, sizeof(crastu_out)); }

void crastu_out_destroy(crastu_out *out) { free(out); }

int32_t crastu_out_start(crastu_out *out, uint32_t rate, int32_t *os_status) {
    (void)out;
    (void)rate;
    *os_status = 0;
    return CRASTU_OUT_UNSUPPORTED;
}

size_t crastu_out_write(crastu_out *out, const float *samples, size_t count) {
    (void)out;
    (void)samples;
    (void)count;
    return 0;
}

void crastu_out_stop(crastu_out *out) { (void)out; }

uint64_t crastu_out_position(const crastu_out *out) {
    (void)out;
    return 0;
}

uint64_t crastu_out_underruns(const crastu_out *out) {
    (void)out;
    return 0;
}
