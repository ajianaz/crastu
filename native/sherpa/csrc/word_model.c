// A copy of a Whisper decoder that sherpa-onnx can take word times from.
//
// sherpa-onnx finds out when a token was said from the decoder's cross-attention, but only when the
// decoder has it as a fourth output, and the released decoders have three. The weights are computed
// inside them all the same. An ONNX file is one protobuf message, and protobuf merges a field that
// comes twice, so a few hundred bytes at the end of the file name those weights as an output. Not
// one byte of the pinned file changes. sherpa-onnx's own export script makes the same output.
#include "word_model.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <sys/clonefile.h>
#endif

// The attention heads that follow the audio, as OpenAI lists them for each model
// (`alignment_heads` in its generation_config.json).
typedef struct {
  int text_layers, text_heads;
  float delay;
  int count;
  unsigned char layer_head[10][2];
} Heads;

static const Heads KNOWN[] = {
    {4, 6, 0.0f, 6, {{2, 2}, {3, 0}, {3, 2}, {3, 3}, {3, 4}, {3, 5}}}, // tiny
    {12, 12, 0.1f, 10, // small
     {{5, 3}, {5, 9}, {8, 0}, {8, 4}, {8, 7}, {8, 8}, {9, 0}, {9, 7}, {9, 9}, {10, 5}}},
    {4, 20, 0.1f, 6, {{2, 4}, {2, 11}, {3, 3}, {3, 6}, {3, 11}, {3, 14}}}, // large-v3-turbo
};

// Protobuf, as far as it is needed. A buffer that is full stays full, which `word_model_tail` sees.
typedef struct {
  unsigned char data[WORD_MODEL_TAIL];
  size_t len;
} Buf;

static void put(Buf *b, const void *data, size_t n) {
  if (n > sizeof b->data - b->len) {
    b->len = sizeof b->data;
    return;
  }
  memcpy(b->data + b->len, data, n);
  b->len += n;
}

static void put_varint(Buf *b, uint64_t v) {
  unsigned char byte;
  do {
    byte = (unsigned char)((v & 0x7f) | (v > 0x7f ? 0x80 : 0));
    put(b, &byte, 1);
    v >>= 7;
  } while (v);
}

static void put_int(Buf *b, int field, uint64_t v) {
  put_varint(b, (uint64_t)field << 3);
  put_varint(b, v);
}

static void put_bytes(Buf *b, int field, const void *data, size_t n) {
  put_varint(b, (uint64_t)field << 3 | 2);
  put_varint(b, n);
  put(b, data, n);
}

static void put_text(Buf *b, int field, const char *s) { put_bytes(b, field, s, strlen(s)); }

// GraphProto.initializer: a list with the one number `value`.
static void put_number(Buf *graph, const char *name, uint64_t value) {
  enum { INT64 = 7 };
  Buf t = {.len = 0};
  put_int(&t, 1, 1); // dims
  put_int(&t, 2, INT64);
  put_int(&t, 7, value);
  put_text(&t, 8, name);
  put_bytes(graph, 5, t.data, t.len);
}

// The attribute of a node: a whole number.
static void put_attribute(Buf *node, const char *name, uint64_t value) {
  enum { INT = 2 };
  Buf a = {.len = 0};
  put_text(&a, 1, name);
  put_int(&a, 3, value);
  put_int(&a, 20, INT);
  put_bytes(node, 5, a.data, a.len);
}

static const Heads *heads_of(int text_layers, int text_heads) {
  for (size_t i = 0; i < sizeof KNOWN / sizeof *KNOWN; i++)
    if (KNOWN[i].text_layers == text_layers && KNOWN[i].text_heads == text_heads) return &KNOWN[i];
  return NULL;
}

float word_model_delay(int text_layers, int text_heads) {
  const Heads *known = heads_of(text_layers, text_heads);
  return known ? known->delay : 0;
}

size_t word_model_tail(int text_layers, int text_heads, unsigned char out[WORD_MODEL_TAIL]) {
  enum { FLOAT = 1 };
  static const char *const OUTPUT = "cross_attention_weights";
  const Heads *known = heads_of(text_layers, text_heads);
  if (!known) return 0;

  Buf graph = {.len = 0}, all = {.len = 0}, cast = {.len = 0};
  char name[64], from[32], to[32];
  for (int i = 0; i < known->count; i++) {
    int layer = known->layer_head[i][0], head = known->layer_head[i][1];
    // One head: Slice(weights, from, to, axis). A layer has two Softmax, its own tokens' first.
    Buf slice = {.len = 0};
    snprintf(name, sizeof name, "/Softmax_%d_output_0", layer * 2 + 1);
    put_text(&slice, 1, name);
    snprintf(from, sizeof from, "crastu_from_%d", i);
    snprintf(to, sizeof to, "crastu_to_%d", i);
    put_number(&graph, from, (uint64_t)head);
    put_number(&graph, to, (uint64_t)head + 1);
    put_text(&slice, 1, from);
    put_text(&slice, 1, to);
    put_text(&slice, 1, "crastu_axis");
    snprintf(name, sizeof name, "crastu_head_%d", i);
    put_text(&slice, 2, name);
    put_text(&slice, 4, "Slice");
    put_bytes(&graph, 1, slice.data, slice.len);
    put_text(&all, 1, name);
  }
  put_number(&graph, "crastu_axis", 1);
  put_text(&all, 2, "crastu_heads");
  put_text(&all, 4, "Concat");
  put_attribute(&all, "axis", 1);
  put_bytes(&graph, 1, all.data, all.len);
  put_text(&cast, 1, "crastu_heads");
  put_text(&cast, 2, OUTPUT);
  put_text(&cast, 4, "Cast");
  put_attribute(&cast, "to", FLOAT);
  put_bytes(&graph, 1, cast.data, cast.len);

  // GraphProto.output: floats of 1 x heads x tokens x audio frames.
  Buf shape = {.len = 0}, tensor = {.len = 0}, type = {.len = 0}, value = {.len = 0};
  for (int i = 0; i < 4; i++) {
    Buf dim = {.len = 0};
    if (i < 2) put_int(&dim, 1, i == 0 ? 1 : (uint64_t)known->count);
    else put_text(&dim, 2, i == 2 ? "crastu_tokens" : "crastu_frames");
    put_bytes(&shape, 1, dim.data, dim.len);
  }
  put_int(&tensor, 1, FLOAT);
  put_bytes(&tensor, 2, shape.data, shape.len);
  put_bytes(&type, 1, tensor.data, tensor.len);
  put_text(&value, 1, OUTPUT);
  put_bytes(&value, 2, type.data, type.len);
  put_bytes(&graph, 12, value.data, value.len);

  Buf model = {.len = 0};
  put_bytes(&model, 7, graph.data, graph.len);
  if (model.len >= sizeof model.data) return 0;
  memcpy(out, model.data, model.len);
  return model.len;
}

// Whether the next `n` bytes of both files are the same.
static int same_bytes(FILE *a, FILE *b, off_t n) {
  enum { STEP = 1 << 20 };
  unsigned char *buf = malloc(2 * STEP);
  int ok = buf != NULL;
  while (ok && n > 0) {
    size_t want = n < STEP ? (size_t)n : STEP;
    ok = fread(buf, 1, want, a) == want && fread(buf + STEP, 1, want, b) == want && memcmp(buf, buf + STEP, want) == 0;
    n -= (off_t)want;
  }
  free(buf);
  return ok;
}

// Reads both files, because neither size nor time tells a damaged copy or a replaced decoder. The
// model is about to be read from the copy anyway, so most of this is not lost.
int word_model_is_ready(const char *decoder, const char *copy, int text_layers, int text_heads) {
  unsigned char tail[WORD_MODEL_TAIL], end[WORD_MODEL_TAIL];
  size_t n = word_model_tail(text_layers, text_heads, tail);
  struct stat from, to;
  if (!n || stat(decoder, &from) != 0 || stat(copy, &to) != 0 || !S_ISREG(to.st_mode)) return 0;
  if (to.st_size != from.st_size + (off_t)n) return 0;
  FILE *original = fopen(decoder, "rb"), *f = fopen(copy, "rb");
  int ok = original && f && same_bytes(original, f, from.st_size) && fread(end, 1, n, f) == n && memcmp(end, tail, n) == 0;
  if (original) fclose(original);
  if (f) fclose(f);
  return ok;
}

static int write_all(int fd, const unsigned char *data, size_t n) {
  while (n) {
    ssize_t done = write(fd, data, n);
    if (done < 0 && errno == EINTR) continue;
    if (done <= 0) return 0;
    data += done;
    n -= (size_t)done;
  }
  return 1;
}

static int copy_bytes(const char *from, int to) {
  int fd = open(from, O_RDONLY | O_CLOEXEC);
  unsigned char *buf = malloc(1 << 20);
  int ok = fd >= 0 && buf;
  while (ok) {
    ssize_t n = read(fd, buf, 1 << 20);
    if (n < 0 && errno == EINTR) continue;
    if (n == 0) break;
    ok = n > 0 && write_all(to, buf, (size_t)n);
  }
  free(buf);
  if (fd >= 0) close(fd);
  return ok;
}

// A new file `path` with the content of `decoder`, open at its end, or -1. On a Mac the two share
// their blocks, so it takes no time and no room.
static int start_copy(const char *decoder, const char *path) {
#ifdef __APPLE__
  if (clonefile(decoder, path, 0) == 0) {
    // The mode comes along, and the original may be read-only.
    return chmod(path, 0600) == 0 ? open(path, O_WRONLY | O_APPEND | O_CLOEXEC) : -1;
  }
#endif
  int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
  if (fd >= 0 && !copy_bytes(decoder, fd)) {
    close(fd);
    return -1;
  }
  return fd;
}

// Removes what programs that ended in the middle of a copy left: `<copy>.<process>.<address>.part`.
static void remove_old_parts(const char *copy) {
  const char *slash = strrchr(copy, '/'), *name = slash ? slash + 1 : copy;
  size_t length = strlen(name), folder = (size_t)(name - copy);
  char path[PATH_MAX];
  if (folder >= sizeof path) return;
  memcpy(path, folder ? copy : ".", folder ? folder : 1);
  path[folder ? folder : 1] = 0;
  DIR *dir = opendir(path);
  if (!dir) return;
  for (struct dirent *e; (e = readdir(dir)) != NULL;) {
    size_t n = strlen(e->d_name);
    if (n < length + 6 || strncmp(e->d_name, name, length) != 0 || e->d_name[length] != '.') continue;
    if (strcmp(e->d_name + n - 5, ".part") != 0) continue;
    char *rest;
    long owner = strtol(e->d_name + length + 1, &rest, 10);
    // A program that still runs may be writing it.
    if (*rest != '.' || owner <= 0 || kill((pid_t)owner, 0) == 0 || errno != ESRCH) continue;
    if (snprintf(path + folder, sizeof path - folder, "%s", e->d_name) < (int)(sizeof path - folder)) unlink(path);
  }
  closedir(dir);
}

int word_model_make(const char *decoder, const char *copy, int text_layers, int text_heads) {
  unsigned char tail[WORD_MODEL_TAIL];
  size_t n = word_model_tail(text_layers, text_heads, tail);
  if (!n) return WORD_MODEL_UNKNOWN;
  remove_old_parts(copy);
  if (word_model_is_ready(decoder, copy, text_layers, text_heads)) return WORD_MODEL_OK;
  size_t room = strlen(copy) + 64;
  char *part = malloc(room);
  if (!part) return WORD_MODEL_NO_ROOM;
  // The address keeps two threads apart.
  snprintf(part, room, "%s.%ld.%p.part", copy, (long)getpid(), (void *)part);
  unlink(part);
  int fd = start_copy(decoder, part);
  int ok = fd >= 0 && write_all(fd, tail, n) && fsync(fd) == 0;
  if (fd >= 0 && close(fd) != 0) ok = 0;
  ok = ok && rename(part, copy) == 0;
  if (!ok) unlink(part);
  free(part);
  return ok ? WORD_MODEL_OK : WORD_MODEL_NO_ROOM;
}
