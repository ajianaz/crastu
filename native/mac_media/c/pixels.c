#include "pixels.h"

#include <math.h>
#include <stdlib.h>

#include "mac_media.h"

/* Where one output column or row takes its pixels from: two neighbours and the share of the second
 * one in 256ths, for luma as an average over [first, first + count). */
typedef struct {
    uint32_t first;
    uint32_t count;
    uint32_t chroma;
    uint32_t chroma_next;
    int32_t chroma_share;
} Source;

/* Chroma samples sit on every second pixel across, and between two rows down. */
static void map_axis(Source *map, uint32_t out, uint32_t in, double chroma_offset) {
    uint32_t chroma_last = (in + 1) / 2 - 1;
    for (uint32_t i = 0; i < out; i++) {
        uint32_t first = (uint32_t)((uint64_t)i * in / out);
        uint32_t end = (uint32_t)(((uint64_t)(i + 1) * in + out - 1) / out);
        if (end > in) end = in;
        map[i].first = first;
        map[i].count = end > first ? end - first : 1;
        double centre = ((double)i + 0.5) * in / out - 0.5;
        double at = (centre - chroma_offset) / 2.0;
        if (at < 0.0) at = 0.0;
        if (at > chroma_last) at = chroma_last;
        map[i].chroma = (uint32_t)at;
        map[i].chroma_next = map[i].chroma < chroma_last ? map[i].chroma + 1 : chroma_last;
        map[i].chroma_share = (int32_t)lround((at - floor(at)) * 256.0);
    }
}

static int32_t luma_at(const crastu_nv12 *in, Source row, Source column) {
    if (row.count == 1 && column.count == 1) return in->luma[row.first * in->luma_stride + column.first];
    uint64_t sum = 0;
    for (uint32_t y = 0; y < row.count; y++) {
        const uint8_t *line = in->luma + (row.first + y) * in->luma_stride + column.first;
        for (uint32_t x = 0; x < column.count; x++) sum += line[x];
    }
    uint64_t count = (uint64_t)row.count * column.count;
    return (int32_t)((sum + count / 2) / count);
}

/* One of the two chroma values, times 65536. */
static int32_t chroma_at(const crastu_nv12 *in, Source row, Source column, uint32_t which) {
    const uint8_t *top = in->chroma + row.chroma * in->chroma_stride + which;
    const uint8_t *low = in->chroma + row.chroma_next * in->chroma_stride + which;
    int32_t left = top[column.chroma * 2] * (256 - row.chroma_share) + low[column.chroma * 2] * row.chroma_share;
    int32_t right = top[column.chroma_next * 2] * (256 - row.chroma_share) + low[column.chroma_next * 2] * row.chroma_share;
    return left * (256 - column.chroma_share) + right * column.chroma_share;
}

static uint8_t clamp8(int32_t value) { return value < 0 ? 0 : value > 255 ? 255 : (uint8_t)value; }

typedef struct {
    int64_t red_v, green_u, green_v, blue_u;
} Matrix;

static Matrix matrix_of(uint32_t matrix) {
    double kr = 0.2126, kb = 0.0722;
    if (matrix == CRASTU_MATRIX_601) kr = 0.299, kb = 0.114;
    if (matrix == CRASTU_MATRIX_2020) kr = 0.2627, kb = 0.0593;
    double kg = 1.0 - kr - kb;
    Matrix m = {
        llround(2.0 * (1.0 - kr) * 65536.0),
        llround(2.0 * kb * (1.0 - kb) / kg * 65536.0),
        llround(2.0 * kr * (1.0 - kr) / kg * 65536.0),
        llround(2.0 * (1.0 - kb) * 65536.0),
    };
    return m;
}

/* `scaled` is a chroma difference times 65536, `factor` a matrix entry times 65536. */
static int32_t part(int64_t factor, int64_t scaled) { return (int32_t)((factor * scaled + (1LL << 31)) >> 32); }

int crastu_pixels_read(const crastu_nv12 *in, uint32_t matrix, uint32_t rotation, uint32_t rgba, uint32_t width,
                       uint32_t height, uint8_t *out) {
    int sideways = rotation == 90 || rotation == 270;
    uint32_t across = sideways ? height : width; /* the size before the turn */
    uint32_t down = sideways ? width : height;
    Source *columns = malloc(((size_t)across + down) * sizeof *columns);
    if (columns == NULL) return 0;
    Source *rows = columns + across;
    map_axis(columns, across, in->width, 0.0);
    map_axis(rows, down, in->height, 0.5);
    Matrix m = matrix_of(matrix);
    size_t bytes = rgba ? 4 : 1;
    for (uint32_t y = 0; y < down; y++) {
        for (uint32_t x = 0; x < across; x++) {
            size_t to_x = x, to_y = y;
            if (rotation == 90) to_x = width - 1 - y, to_y = x;
            if (rotation == 180) to_x = width - 1 - x, to_y = height - 1 - y;
            if (rotation == 270) to_x = y, to_y = height - 1 - x;
            uint8_t *to = out + (to_y * width + to_x) * bytes;
            int32_t luma = luma_at(in, rows[y], columns[x]);
            if (!rgba) {
                *to = (uint8_t)luma;
                continue;
            }
            int32_t u = chroma_at(in, rows[y], columns[x], 0) - 128 * 65536;
            int32_t v = chroma_at(in, rows[y], columns[x], 1) - 128 * 65536;
            to[0] = clamp8(luma + part(m.red_v, v));
            to[1] = clamp8(luma - part(1, m.green_u * u + m.green_v * v));
            to[2] = clamp8(luma + part(m.blue_u, u));
            to[3] = 255;
        }
    }
    free(columns);
    return 1;
}

/* BT.709 in video range, times 65536. */
static int32_t fixed(double value) { return (int32_t)lround(value * 65536.0); }

int crastu_pixels_read_packed(const uint8_t *nv12, uint32_t in_width, uint32_t in_height, uint32_t matrix, uint32_t rotation,
                              uint32_t rgba, uint32_t width, uint32_t height, uint8_t *out) {
    const crastu_nv12 in = {
        nv12, in_width, nv12 + (size_t)in_width * in_height, ((size_t)in_width + 1) / 2 * 2, in_width, in_height,
    };
    return crastu_pixels_read(&in, matrix, rotation, rgba, width, height, out);
}

void crastu_pixels_write(const uint8_t *rgba, uint32_t width, uint32_t height, uint8_t *luma, size_t luma_stride,
                         uint8_t *chroma, size_t chroma_stride) {
    const double kr = 0.2126, kb = 0.0722, kg = 1.0 - kr - kb;
    const double y_scale = 219.0 / 255.0, c_scale = 224.0 / 255.0;
    const int32_t yr = fixed(kr * y_scale), yg = fixed(kg * y_scale), yb = fixed(kb * y_scale);
    const double u_scale = c_scale / (2.0 * (1.0 - kb)), v_scale = c_scale / (2.0 * (1.0 - kr));
    const int32_t ur = fixed(-kr * u_scale), ug = fixed(-kg * u_scale), ub = fixed((1.0 - kb) * u_scale);
    const int32_t vr = fixed((1.0 - kr) * v_scale), vg = fixed(-kg * v_scale), vb = fixed(-kb * v_scale);
    const int32_t half = 1 << 15;
    for (uint32_t y = 0; y < height; y++) {
        const uint8_t *from = rgba + (size_t)y * width * 4;
        uint8_t *to = luma + y * luma_stride;
        for (uint32_t x = 0; x < width; x++, from += 4) {
            to[x] = (uint8_t)(16 + ((yr * from[0] + yg * from[1] + yb * from[2] + half) >> 16));
        }
    }
    /* Each pair takes its own column twice and both neighbours once, over two rows. */
    for (uint32_t y = 0; y + 1 < height; y += 2) {
        uint8_t *to = chroma + (y / 2) * chroma_stride;
        for (uint32_t x = 0; x + 1 < width; x += 2) {
            uint32_t left = x == 0 ? 0 : x - 1;
            int32_t sum[3] = {0, 0, 0};
            for (uint32_t row = y; row < y + 2; row++) {
                const uint8_t *line = rgba + (size_t)row * width * 4;
                for (int c = 0; c < 3; c++) {
                    sum[c] += line[(size_t)left * 4 + c] + 2 * line[(size_t)x * 4 + c] + line[(size_t)(x + 1) * 4 + c];
                }
            }
            const int64_t bias = (128LL << 19) + (1LL << 18);
            to[x] = clamp8((int32_t)(((int64_t)ur * sum[0] + (int64_t)ug * sum[1] + (int64_t)ub * sum[2] + bias) >> 19));
            to[x + 1] = clamp8((int32_t)(((int64_t)vr * sum[0] + (int64_t)vg * sum[1] + (int64_t)vb * sum[2] + bias) >> 19));
        }
    }
}

int crastu_pixels_wanted(uint64_t before_us, uint64_t at_us, uint32_t max_fps) {
    return max_fps == 0 || (at_us + 1000) * max_fps / 1000000 > (before_us + 1000) * max_fps / 1000000;
}

uint64_t crastu_sound_place(int64_t at, uint64_t frames, int64_t wanted, uint32_t slack, uint64_t *silence) {
    int64_t gap = at - wanted;
    *silence = 0;
    if (gap <= (int64_t)slack && gap >= -(int64_t)slack) return 0;
    if (gap > 0) {
        *silence = (uint64_t)gap;
        return 0;
    }
    return (uint64_t)-gap < frames ? (uint64_t)-gap : frames;
}
