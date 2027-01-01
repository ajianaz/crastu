/* Between NV12 pictures and the pixels Crastu works with. Plain C, so that it is tested everywhere. */
#ifndef CRASTU_MEDIA_PIXELS_H
#define CRASTU_MEDIA_PIXELS_H

#include <stddef.h>
#include <stdint.h>

/* An NV12 picture as it is stored: 8 bits, full range, one chroma pair for 2 x 2 pixels. */
typedef struct crastu_nv12 {
    const uint8_t *luma;
    size_t luma_stride;
    const uint8_t *chroma;
    size_t chroma_stride;
    uint32_t width;
    uint32_t height;
} crastu_nv12;

/* Turns `in` clockwise by `rotation` degrees and fits it into width * height pixels: RGBA with the
 * given CRASTU_MATRIX, or one luma byte a pixel. Returns 0 when it is out of memory. */
int crastu_pixels_read(const crastu_nv12 *in, uint32_t matrix, uint32_t rotation, uint32_t rgba, uint32_t width,
                       uint32_t height, uint8_t *out);

/* The same for planes without padding, one after the other. The tests use it. */
int crastu_pixels_read_packed(const uint8_t *nv12, uint32_t in_width, uint32_t in_height, uint32_t matrix, uint32_t rotation,
                              uint32_t rgba, uint32_t width, uint32_t height, uint8_t *out);

/* As crastu_pixels_read, for planes of 16-bit values with 10 bits in the high part, and strides in
 * bytes. Red, green and blue go through `table`: CRASTU_TABLE_STEPS steps in each channel, red the
 * fastest, three 16-bit values each. Luma is BT.709 of what comes out. */
#define CRASTU_TABLE_STEPS 64
#define CRASTU_TABLE_LEN (CRASTU_TABLE_STEPS * CRASTU_TABLE_STEPS * CRASTU_TABLE_STEPS * 3)
typedef struct crastu_p010 {
    const uint16_t *luma;
    size_t luma_stride;
    const uint16_t *chroma;
    size_t chroma_stride;
    uint32_t width;
    uint32_t height;
    uint32_t video_range; /* luma from 64 to 940, and not from 0 to 1023 */
} crastu_p010;
int crastu_pixels_read_deep(const crastu_p010 *in, uint32_t matrix, const uint16_t *table, uint32_t rotation, uint32_t rgba,
                            uint32_t width, uint32_t height, uint8_t *out);
/* The same for planes without padding, one after the other. The tests use it. */
int crastu_pixels_read_deep_packed(const uint16_t *p010, uint32_t in_width, uint32_t in_height, uint32_t matrix,
                                   uint32_t video_range, const uint16_t *table, uint32_t rotation, uint32_t rgba, uint32_t width, uint32_t height,
                                   uint8_t *out);

/* RGBA to NV12, BT.709 in video range. Width and height are even. */
void crastu_pixels_write(const uint8_t *rgba, uint32_t width, uint32_t height, uint8_t *luma, size_t luma_stride,
                         uint8_t *chroma, size_t chroma_stride);

/* Whether a frame at `at_us` is given after one at `before_us` with at most `max_fps` in a second of
 * film, 0 for all: only the first of those in the same 1 / max_fps of a second. The same as
 * `media_base.is_wanted`, which says why a time counts as a millisecond later. */
int crastu_pixels_wanted(uint64_t before_us, uint64_t at_us, uint32_t max_fps);

/* Where a run of sound frames goes that starts at `at`, when `wanted` is the next one to give.
 * Returns how many of its frames to leave out, and sets `silence` to the frames missing before it.
 * Once running, differences up to `slack` are rounding in the file's times and change nothing. */
uint64_t crastu_sound_place(int64_t at, uint64_t frames, int64_t wanted, uint32_t slack, uint64_t *silence);

#endif
