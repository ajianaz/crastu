/* The flat C interface of the macOS picture and sound shim. Blood calls it; nothing here calls
 * Blood, keeps anything or logs. Every call works on its own and may run on any thread. */
#ifndef CRASTU_MAC_VISION_H
#define CRASTU_MAC_VISION_H

#include <stddef.h>
#include <stdint.h>

/* Every function returns a count, or one of these. Blood mirrors them in mac_vision.blood. */
enum { CRASTU_SENSE_UNSUPPORTED = -1, CRASTU_SENSE_FAILED = -2, CRASTU_SENSE_BAD_INPUT = -3 };

/* `rgba` is `width` x `height` pixels of 4 bytes without padding; alpha is ignored. A box is four
 * floats: x, y, width and height in fractions of the picture, from its bottom left, as Vision
 * gives them. What does not fit into the buffers is left out. */
int64_t crastu_sense_faces(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap);
/* `text` gets the UTF-8 text of each box with a zero after it. */
int64_t crastu_sense_texts(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap, uint8_t *text, size_t text_cap);

/* One window of sound: when it starts and ends in seconds, then how sure macOS is, 0 to 1, of
 * speech, music, laughter, applause and silence. */
enum { CRASTU_SENSE_WINDOW = 7 };

/* Classifies mono samples in windows of one second, one every half second. Returns the number of
 * windows, each CRASTU_SENSE_WINDOW floats in `windows`. */
int64_t crastu_sense_sounds(const float *samples, size_t count, uint32_t rate, float *windows, size_t windows_cap);

#endif
