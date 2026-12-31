/* The systems without a microphone yet: everything links, and start says so. */
#include "mic.h"

#include <stdlib.h>

struct crastu_mic {
    char unused;
};

crastu_mic *crastu_mic_create(void) { return calloc(1, sizeof(crastu_mic)); }

void crastu_mic_destroy(crastu_mic *mic) { free(mic); }

int32_t crastu_mic_start(crastu_mic *mic, int32_t *os_status) {
    (void)mic;
    *os_status = 0;
    return CRASTU_MIC_UNSUPPORTED;
}

void crastu_mic_stop(crastu_mic *mic) { (void)mic; }

size_t crastu_mic_read(crastu_mic *mic, float *out, size_t cap, uint32_t *rate) {
    (void)mic;
    (void)out;
    (void)cap;
    *rate = 0;
    return 0;
}

float crastu_mic_level(const crastu_mic *mic) {
    (void)mic;
    return 0.0f;
}

uint64_t crastu_mic_dropped(const crastu_mic *mic) {
    (void)mic;
    return 0;
}
