/* The systems without Apple's frameworks: everything links, and every call says so. */
#include "mac_media.h"

#define UNUSED(x) ((void)(x))

static void *no_handle(int32_t *status) {
    *status = CRASTU_MEDIA_UNSUPPORTED;
    return NULL;
}

int32_t crastu_media_probe(const uint8_t *path, size_t path_len, crastu_media_facts *facts) {
    UNUSED(path), UNUSED(path_len), UNUSED(facts);
    return CRASTU_MEDIA_UNSUPPORTED;
}

void *crastu_media_open_video(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t rgba,
                              uint32_t matrix, const uint16_t *table, size_t table_len, uint64_t start_us,
                              uint32_t max_fps, int32_t *status) {
    UNUSED(table), UNUSED(table_len);
    UNUSED(path), UNUSED(path_len), UNUSED(width), UNUSED(height), UNUSED(rgba), UNUSED(matrix), UNUSED(start_us);
    UNUSED(max_fps);
    return no_handle(status);
}

int32_t crastu_media_next_frame(void *reader, uint8_t *pixels, size_t pixels_len, uint64_t *at_us) {
    UNUSED(reader), UNUSED(pixels), UNUSED(pixels_len), UNUSED(at_us);
    return CRASTU_MEDIA_UNSUPPORTED;
}

void *crastu_media_open_audio(const uint8_t *path, size_t path_len, uint32_t rate, uint32_t channels, uint64_t start_us,
                              int32_t *status) {
    UNUSED(path), UNUSED(path_len), UNUSED(rate), UNUSED(channels), UNUSED(start_us);
    return no_handle(status);
}

int32_t crastu_media_read_audio(void *reader, float *out, size_t most, uint64_t *count) {
    UNUSED(reader), UNUSED(out), UNUSED(most), UNUSED(count);
    return CRASTU_MEDIA_UNSUPPORTED;
}

void *crastu_media_create(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t fps_num,
                          uint32_t fps_den, uint32_t bits_per_second, uint32_t audio_rate, int32_t *status) {
    UNUSED(path), UNUSED(path_len), UNUSED(width), UNUSED(height), UNUSED(fps_num), UNUSED(fps_den);
    UNUSED(bits_per_second), UNUSED(audio_rate);
    return no_handle(status);
}

int32_t crastu_media_write_frame(void *writer, const uint8_t *rgba, size_t rgba_len) {
    UNUSED(writer), UNUSED(rgba), UNUSED(rgba_len);
    return CRASTU_MEDIA_UNSUPPORTED;
}

int32_t crastu_media_write_audio(void *writer, const float *samples, size_t count) {
    UNUSED(writer), UNUSED(samples), UNUSED(count);
    return CRASTU_MEDIA_UNSUPPORTED;
}

int32_t crastu_media_finish(void *writer) {
    UNUSED(writer);
    return CRASTU_MEDIA_UNSUPPORTED;
}

void *crastu_media_open_copy(const uint8_t *source, size_t source_len, const uint8_t *target, size_t target_len,
                             uint32_t width, uint32_t height, uint32_t matrix, int32_t *status) {
    UNUSED(source), UNUSED(source_len), UNUSED(target), UNUSED(target_len);
    UNUSED(width), UNUSED(height), UNUSED(matrix);
    return no_handle(status);
}

int32_t crastu_media_copy_step(void *copy, float *share) {
    UNUSED(copy), UNUSED(share);
    return CRASTU_MEDIA_UNSUPPORTED;
}

void crastu_media_close(void *handle) { UNUSED(handle); }
