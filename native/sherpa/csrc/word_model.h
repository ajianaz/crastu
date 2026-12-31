#ifndef CRASTU_WORD_MODEL_H
#define CRASTU_WORD_MODEL_H

#include <stddef.h>

// The most bytes `word_model_tail` writes.
enum { WORD_MODEL_TAIL = 4096 };

enum { WORD_MODEL_OK = 0, WORD_MODEL_UNKNOWN = 1, WORD_MODEL_NO_ROOM = 2 };

// The bytes that make a Whisper decoder also return its cross-attention, or 0 for a decoder whose
// alignment heads are not known here.
size_t word_model_tail(int text_layers, int text_heads, unsigned char out[WORD_MODEL_TAIL]);

// How much earlier than the voice this model's times are, in seconds. Measured, see words.blood.
float word_model_delay(int text_layers, int text_heads);

// Whether `copy` is `decoder` with the tail, byte by byte.
int word_model_is_ready(const char *decoder, const char *copy, int text_layers, int text_heads);

// Writes `copy` unless it is ready. Returns a WORD_MODEL code. Several programs may do this at once.
int word_model_make(const char *decoder, const char *copy, int text_layers, int text_heads);

#endif
