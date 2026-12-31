/* Platforms without the macOS shim: everything links and nothing is supported. */
#include "mac_vision.h"

int64_t crastu_sense_faces(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap) {
    (void)width; (void)height; (void)rgba; (void)rgba_len; (void)boxes; (void)boxes_cap;
    return CRASTU_SENSE_UNSUPPORTED;
}

int64_t crastu_sense_texts(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap, uint8_t *text, size_t text_cap) {
    (void)width; (void)height; (void)rgba; (void)rgba_len; (void)boxes; (void)boxes_cap; (void)text; (void)text_cap;
    return CRASTU_SENSE_UNSUPPORTED;
}

int64_t crastu_sense_sounds(const float *samples, size_t count, uint32_t rate, float *windows, size_t windows_cap) {
    (void)samples; (void)count; (void)rate; (void)windows; (void)windows_cap;
    return CRASTU_SENSE_UNSUPPORTED;
}
