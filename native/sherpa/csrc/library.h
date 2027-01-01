// What both shims need to open sherpa-onnx and its model files.
#ifndef CRASTU_LIBRARY_H
#define CRASTU_LIBRARY_H

#include <stddef.h>
#include <stdint.h>

// The version in pins.json. Another one may lay out the config structs differently.
#define SHERPA_VERSION "2.0.1"

// The bytes with a zero after them, to be freed, or NULL without memory.
char *library_text(const uint8_t *s, size_t n);

// Whether `path` is a file that can be read.
int library_has(const char *path);

// The library in the configured folder. Without one it is looked for next to the program, then in the
// `Frameworks` folder of its bundle. NULL when it is not there.
void *library_open(const char *dir);

#endif
