/* Pictures with 10 bits and wide colours, by a table. */
#include <math.h>
#include <stdlib.h>

#include "mac_media.h"
#include "pixels.h"

typedef struct {
    uint32_t first, count;
    uint32_t chroma, chroma_next;
    float share; /* of chroma_next */
} Source;

/* As in pixels.c: luma is a mean of the pixels covered, chroma lies on every second pixel across and
 * between two rows down. */
static void map_axis(Source *map, uint32_t out, uint32_t in, double chroma_offset) {
    uint32_t last = (in + 1) / 2 - 1;
    for (uint32_t i = 0; i < out; i++) {
        uint32_t first = (uint32_t)((uint64_t)i * in / out);
        uint32_t end = (uint32_t)(((uint64_t)(i + 1) * in + out - 1) / out);
        if (end > in) end = in;
        double at = (((double)i + 0.5) * in / out - 0.5 - chroma_offset) / 2.0;
        if (at < 0.0) at = 0.0;
        if (at > last) at = last;
        map[i].first = first;
        map[i].count = end > first ? end - first : 1;
        map[i].chroma = (uint32_t)at;
        map[i].chroma_next = map[i].chroma < last ? map[i].chroma + 1 : last;
        map[i].share = (float)(at - floor(at));
    }
}

static const uint16_t *row_of(const uint16_t *plane, size_t stride, uint32_t row) {
    return (const uint16_t *)((const uint8_t *)plane + row * stride);
}

/* 0 to 1 for the 10 bits, which are the upper ones of 16. */
static float luma_of(const crastu_p010 *in, float value) {
    return in->video_range ? (value / 64.0f - 64.0f) / 876.0f : value / (1023.0f * 64.0f);
}

static float luma_at(const crastu_p010 *in, Source row, Source column) {
    uint64_t sum = 0;
    for (uint32_t y = 0; y < row.count; y++) {
        const uint16_t *line = row_of(in->luma, in->luma_stride, row.first + y) + column.first;
        for (uint32_t x = 0; x < column.count; x++) sum += line[x];
    }
    return luma_of(in, (float)((double)sum / ((double)row.count * column.count)));
}

static float chroma_at(const crastu_p010 *in, Source row, Source column, uint32_t which) {
    const uint16_t *top = row_of(in->chroma, in->chroma_stride, row.chroma) + which;
    const uint16_t *low = row_of(in->chroma, in->chroma_stride, row.chroma_next) + which;
    float left = top[column.chroma * 2] * (1.0f - row.share) + low[column.chroma * 2] * row.share;
    float right = top[column.chroma_next * 2] * (1.0f - row.share) + low[column.chroma_next * 2] * row.share;
    float value = (left * (1.0f - column.share) + right * column.share) / 64.0f - 512.0f;
    return value / (in->video_range ? 896.0f : 1023.0f);
}

/* Between the four entries around a colour that share its order of channels, as FFmpeg does it. */
static void look_up(const uint16_t *table, const float colour[3], float out[3]) {
    static const size_t steps[3] = {3, 3 * CRASTU_TABLE_STEPS, 3 * CRASTU_TABLE_STEPS * CRASTU_TABLE_STEPS};
    float part[3];
    size_t at = 0;
    for (int c = 0; c < 3; c++) {
        float v = colour[c] > 0.0f ? colour[c] < 1.0f ? colour[c] : 1.0f : 0.0f;
        v *= CRASTU_TABLE_STEPS - 1;
        int whole = (int)v;
        if (whole > CRASTU_TABLE_STEPS - 2) whole = CRASTU_TABLE_STEPS - 2;
        part[c] = v - (float)whole;
        at += (size_t)whole * steps[c];
    }
    int most = 0, least = 2;
    for (int c = 1; c < 3; c++) if (part[c] > part[most]) most = c;
    for (int c = 1; c >= 0; c--) if (part[c] < part[least]) least = c;
    if (most == least) most = 0, least = 2; /* all the same */
    int middle = 3 - most - least;
    const uint16_t *a = table + at, *b = a + steps[most], *c = b + steps[middle], *d = c + steps[least];
    for (int i = 0; i < 3; i++) {
        out[i] = a[i] + (b[i] - a[i]) * part[most] + (c[i] - b[i]) * part[middle] + (d[i] - c[i]) * part[least];
    }
}

static uint8_t byte_of(float value) { return (uint8_t)(value * (255.0f / 65535.0f) + 0.5f); }

int crastu_pixels_read_deep(const crastu_p010 *in, uint32_t matrix, const uint16_t *table, uint32_t rotation, uint32_t rgba,
                            uint32_t width, uint32_t height, uint8_t *out) {
    int sideways = rotation == 90 || rotation == 270;
    uint32_t across = sideways ? height : width; /* the size before the turn */
    uint32_t down = sideways ? width : height;
    Source *columns = malloc(((size_t)across + down) * sizeof *columns);
    if (columns == NULL) return 0;
    Source *rows = columns + across;
    map_axis(columns, across, in->width, 0.0);
    map_axis(rows, down, in->height, 0.5);
    float kr = 0.2126f, kb = 0.0722f;
    if (matrix == CRASTU_MATRIX_601) kr = 0.299f, kb = 0.114f;
    if (matrix == CRASTU_MATRIX_2020) kr = 0.2627f, kb = 0.0593f;
    size_t bytes = rgba ? 4 : 1;
    for (uint32_t y = 0; y < down; y++) {
        for (uint32_t x = 0; x < across; x++) {
            size_t to_x = x, to_y = y;
            if (rotation == 90) to_x = width - 1 - y, to_y = x;
            if (rotation == 180) to_x = width - 1 - x, to_y = height - 1 - y;
            if (rotation == 270) to_x = y, to_y = height - 1 - x;
            uint8_t *to = out + (to_y * width + to_x) * bytes;
            float luma = luma_at(in, rows[y], columns[x]);
            float colour[3], shown[3];
            colour[0] = luma + 2.0f * (1.0f - kr) * chroma_at(in, rows[y], columns[x], 1);
            colour[2] = luma + 2.0f * (1.0f - kb) * chroma_at(in, rows[y], columns[x], 0);
            colour[1] = (luma - kr * colour[0] - kb * colour[2]) / (1.0f - kr - kb);
            look_up(table, colour, shown);
            if (!rgba) {
                *to = byte_of(0.2126f * shown[0] + 0.7152f * shown[1] + 0.0722f * shown[2]);
                continue;
            }
            for (int c = 0; c < 3; c++) to[c] = byte_of(shown[c]);
            to[3] = 255;
        }
    }
    free(columns);
    return 1;
}

int crastu_pixels_read_deep_packed(const uint16_t *p010, uint32_t in_width, uint32_t in_height, uint32_t matrix,
                                   uint32_t video_range, const uint16_t *table, uint32_t rotation, uint32_t rgba, uint32_t width, uint32_t height,
                                   uint8_t *out) {
    const crastu_p010 in = {
        p010, (size_t)in_width * 2, p010 + (size_t)in_width * in_height, ((size_t)in_width + 1) / 2 * 4, in_width, in_height, video_range,
    };
    return crastu_pixels_read_deep(&in, matrix, table, rotation, rgba, width, height, out);
}
