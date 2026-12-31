/* Video and audio files through Apple's frameworks. Flat calls and opaque handles, no globals.
 * A handle belongs to one thread at a time; different handles may be used at the same time. */
#ifndef CRASTU_MAC_MEDIA_H
#define CRASTU_MAC_MEDIA_H

#include <stddef.h>
#include <stdint.h>

/* What the calls return. mac_media.blood reads the same numbers. */
enum {
    CRASTU_MEDIA_OK = 0,
    CRASTU_MEDIA_END = 1,
    CRASTU_MEDIA_UNSUPPORTED = 2, /* another layer may still read it */
    CRASTU_MEDIA_MISSING = 3,
    CRASTU_MEDIA_EXISTS = 4,
    CRASTU_MEDIA_DAMAGED = 5,
    CRASTU_MEDIA_BEHIND = 6, /* picture or sound waits for the other one */
    CRASTU_MEDIA_FULL = 7,
    CRASTU_MEDIA_FAILED = 8,
};

/* What `matrix` holds. 0 is "the file does not say". */
/* What `primaries` and `transfer` hold, 0 as above. Any other one than these is BT.709 and SDR. */
enum { CRASTU_PRIMARIES_709 = 1, CRASTU_PRIMARIES_2020 = 2, CRASTU_PRIMARIES_P3 = 3 };
enum { CRASTU_TRANSFER_SDR = 1, CRASTU_TRANSFER_HLG = 2, CRASTU_TRANSFER_PQ = 3 };

enum { CRASTU_MATRIX_UNKNOWN = 0, CRASTU_MATRIX_601 = 1, CRASTU_MATRIX_709 = 2, CRASTU_MATRIX_2020 = 3 };

typedef struct crastu_media_facts {
    uint64_t duration_us;
    double nominal_fps;
    uint32_t has_video;
    uint32_t video_codec; /* four characters, first one highest */
    uint32_t width;       /* as shown, after the rotation */
    uint32_t height;
    uint32_t rotation;  /* clockwise degrees */
    uint32_t frame_num; /* the shortest frame in seconds, frame_num / frame_den */
    uint32_t frame_den;
    uint32_t matrix;
    uint32_t full_range;
    uint32_t intra_only;
    uint32_t has_audio;
    uint32_t audio_codec;
    uint32_t audio_rate;
    uint32_t audio_channels;
    uint32_t primaries;
    uint32_t transfer;
} crastu_media_facts;

int32_t crastu_media_probe(const uint8_t *path, size_t path_len, crastu_media_facts *facts);

/* `matrix` is used where neither the frames nor the file name one. Width and height are the size
 * of the frames given, after the rotation. `table` takes the file's red, green and blue to sRGB, as
 * crastu_pixels_read_deep wants it, or has no entries. `max_fps` leaves out frames as crastu_pixels_wanted says. Every open sets `status`, and returns NULL unless it is
 * CRASTU_MEDIA_OK. */
void *crastu_media_open_video(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t rgba,
                              uint32_t matrix, const uint16_t *table, size_t table_len, uint64_t start_us,
                              uint32_t max_fps, int32_t *status);
/* `pixels` holds width * height bytes, times four for RGBA. */
int32_t crastu_media_next_frame(void *reader, uint8_t *pixels, size_t pixels_len, uint64_t *at_us);

void *crastu_media_open_audio(const uint8_t *path, size_t path_len, uint32_t rate, uint32_t channels, uint64_t start_us,
                              int32_t *status);
/* Fills at most `most` interleaved samples, whole frames only, and sets `count`. */
int32_t crastu_media_read_audio(void *reader, float *out, size_t most, uint64_t *count);

/* `bits_per_second` 0 is ProRes 422 Proxy in a QuickTime file, else H.264 in an MP4 file. */
void *crastu_media_create(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t fps_num,
                          uint32_t fps_den, uint32_t bits_per_second, uint32_t audio_rate, int32_t *status);
/* Picture and sound go in side by side. One of the two that falls behind counts as ended when the
 * other has to wait for it: the file goes on without it, and more of it is CRASTU_MEDIA_BEHIND. */
int32_t crastu_media_write_frame(void *writer, const uint8_t *rgba, size_t rgba_len);
int32_t crastu_media_write_audio(void *writer, const float *samples, size_t count);
int32_t crastu_media_finish(void *writer);

/* Width and height as the target shows them, `matrix` as for reading. */
void *crastu_media_open_copy(const uint8_t *source, size_t source_len, const uint8_t *target, size_t target_len,
                             uint32_t width, uint32_t height, uint32_t matrix, int32_t *status);
/* Copies for about a tenth of a second. CRASTU_MEDIA_END when the target is complete. */
int32_t crastu_media_copy_step(void *copy, float *share);

/* Stops what is going on and frees the handle, whatever its kind. An unfinished target may be gone
 * or may stay in part. */
void crastu_media_close(void *handle);

/* Whether the calling thread leaves the processor to work that somebody waits for. */
void crastu_media_give_way(uint32_t on);

#endif
