// The sherpa-onnx library is opened with `dlopen` at load time and not linked, so a test binary needs no
// LD_LIBRARY_PATH or rpath, and a missing library is an error instead of a program that does not start.
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include "library.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <limits.h>
#include <mach-o/dyld.h>
#define LIBRARY_NAME "libsherpa-onnx-c-api.dylib"
#else
#include <linux/limits.h>
#define LIBRARY_NAME "libsherpa-onnx-c-api.so"
#endif

char *library_text(const uint8_t *s, size_t n) {
  char *out = malloc(n + 1);
  if (!out) return NULL;
  if (n) memcpy(out, s, n);
  out[n] = 0;
  return out;
}

int library_has(const char *path) {
  struct stat st;
  return stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, R_OK) == 0;
}

static void *open_in(const char *dir, const char *below) {
  char path[PATH_MAX + 64];
  if (snprintf(path, sizeof path, "%s%s/%s", dir, below, LIBRARY_NAME) >= (int)sizeof path) return NULL;
  return dlopen(path, RTLD_NOW | RTLD_LOCAL);
}

void *library_open(const char *dir) {
  if (*dir) return open_in(dir, "");
  char raw[PATH_MAX], path[PATH_MAX];
#ifdef __APPLE__
  uint32_t size = sizeof raw;
  if (_NSGetExecutablePath(raw, &size) != 0) return NULL;
#else
  strcpy(raw, "/proc/self/exe");
#endif
  if (!realpath(raw, path)) return NULL;
  char *slash = strrchr(path, '/');
  if (!slash) return NULL;
  *slash = 0;
  void *lib = open_in(path, "");
  return lib ? lib : open_in(path, "/../Frameworks");
}
