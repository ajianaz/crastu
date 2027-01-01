// Supertonic 3, text to speech, through the sherpa-onnx C API, behind a handle.
//
// sherpa-onnx ends the process on a file it cannot use, so each one is checked here first, as in
// sherpa_shim.c. The calls on one handle take turns.
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "library.h"
#include "sherpa-onnx/c-api/c-api.h"

// Kept in step with `voice_load_failure` in supertonic.blood.
enum {
  LOAD_OK = 0,
  LOAD_MISSING = 1, // a file is not there
  LOAD_DAMAGED = 2, // or is not what it should be
  LOAD_NO_LIBRARY = 5,
  LOAD_WRONG_LIBRARY = 6,
  LOAD_REJECTED = 7,
  LOAD_MEMORY = 8,
};

// The files of a model folder. The last two are written by supertonic.blood.
enum { DURATION, TEXT, VECTOR, VOCODER, MODELS, CONFIG = MODELS, INDEXER, VOICES, FILES };
static const char *const NAMES[FILES] = {"duration_predictor.onnx", "text_encoder.onnx", "vector_estimator.onnx",
                                         "vocoder.onnx", "tts.json", "unicode_indexer.bin", "voices.bin"};

// One number per UTF-16 unit, and ten voices: six sizes, then two tables of floats.
enum { INDEXER_BYTES = 65536 * 4, VOICE_COUNT = 10, VOICES_BYTES = 48 + VOICE_COUNT * (50 * 256 + 8 * 16) * 4 };

// Supertonic is as fast with two threads as with more, and this leaves the others to dictation.
enum { DEFAULT_THREADS = 2 };

typedef struct {
  __typeof__(&SherpaOnnxGetVersionStr) version;
  __typeof__(&SherpaOnnxCreateOfflineTts) create;
  __typeof__(&SherpaOnnxDestroyOfflineTts) destroy;
  __typeof__(&SherpaOnnxOfflineTtsNumSpeakers) speakers;
  __typeof__(&SherpaOnnxOfflineTtsGenerateWithConfig) generate;
  __typeof__(&SherpaOnnxDestroyOfflineTtsGeneratedAudio) destroy_audio;
} Api;

typedef struct {
  char *library_dir, *files[FILES];
  int32_t threads;
  pthread_mutex_t turn; // everything below belongs to its holder
  Api api;
  const SherpaOnnxOfflineTts *model; // NULL until loaded
} Tts;

typedef struct {
  float *samples;
  size_t count;
  int32_t rate;
} Spoken;

static void free_tts(Tts *h) {
  free(h->library_dir);
  for (int i = 0; i < FILES; i++) free(h->files[i]);
  pthread_mutex_destroy(&h->turn);
  free(h);
}

// Remembers the configuration and loads nothing. Returns 0 only when memory runs out.
uint64_t crastu_tts_open(const uint8_t *library_dir, size_t library_dir_len, const uint8_t *model_dir,
                         size_t model_dir_len, int32_t threads) {
  Tts *h = calloc(1, sizeof *h);
  if (!h) return 0;
  pthread_mutex_init(&h->turn, NULL);
  h->threads = threads > 0 ? threads : DEFAULT_THREADS;
  h->library_dir = library_text(library_dir, library_dir_len);
  int ok = h->library_dir != NULL;
  for (int i = 0; ok && i < FILES; i++) {
    size_t room = model_dir_len + strlen(NAMES[i]) + 2;
    ok = (h->files[i] = malloc(room)) != NULL;
    if (ok) snprintf(h->files[i], room, "%.*s/%s", (int)model_dir_len, (const char *)model_dir, NAMES[i]);
  }
  if (ok) return (uint64_t)(uintptr_t)h;
  free_tts(h);
  return 0;
}

static void unload(Tts *h) {
  if (h->model) h->api.destroy(h->model);
  h->model = NULL;
}

// Gives the memory of the model back. It is loaded again when it is needed.
void crastu_tts_unload(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return;
  pthread_mutex_lock(&h->turn);
  unload(h);
  pthread_mutex_unlock(&h->turn);
}

// Nobody may use the handle any more.
void crastu_tts_close(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return;
  unload(h);
  free_tts(h);
}

static int read_varint(FILE *f, uint64_t *out) {
  *out = 0;
  for (int shift = 0; shift < 64; shift += 7) {
    int c = getc(f);
    if (c == EOF) return 0;
    *out |= (uint64_t)(c & 0x7f) << shift;
    if (!(c & 0x80)) return 1;
  }
  return 0;
}

// Whether the outer fields of an ONNX file fill it to the last byte, and a graph is one of them. ONNX
// Runtime throws on a file that was cut off, and nobody catches that.
static int is_whole_model(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f) return 0;
  int graph = 0, ok = fseeko(f, 0, SEEK_END) == 0;
  off_t size = ok ? ftello(f) : 0;
  ok = ok && fseeko(f, 0, SEEK_SET) == 0;
  for (off_t at = 0; ok && at < size; at = ftello(f)) {
    uint64_t tag, value;
    ok = read_varint(f, &tag) && read_varint(f, &value) && (tag >> 3) != 0;
    if (!ok || (tag & 7) == 0) continue; // a number
    off_t here = ftello(f);
    ok = (tag & 7) == 2 && value <= (uint64_t)(size - here) && fseeko(f, here + (off_t)value, SEEK_SET) == 0;
    graph |= ok && tag >> 3 == 7 && value > 1000;
  }
  fclose(f);
  return ok && graph;
}

static int has_size(const char *path, off_t size) {
  FILE *f = fopen(path, "rb");
  if (!f) return 0;
  int ok = fseeko(f, 0, SEEK_END) == 0 && ftello(f) == size;
  fclose(f);
  return ok;
}

static int has_voices(const char *path) {
  static const int64_t wanted[6] = {VOICE_COUNT, 50, 256, VOICE_COUNT, 8, 16};
  int64_t sizes[6];
  FILE *f = fopen(path, "rb");
  if (!f) return 0;
  int ok = fread(sizes, sizeof sizes, 1, f) == 1 && memcmp(sizes, wanted, sizeof sizes) == 0;
  fclose(f);
  return ok && has_size(path, VOICES_BYTES);
}

static int bind_api(void *lib, Api *api) {
#define BIND(field, name) (*(void **)&api->field = dlsym(lib, name)) != NULL
  return BIND(version, "SherpaOnnxGetVersionStr") && strcmp(api->version(), SHERPA_VERSION) == 0 &&
         BIND(create, "SherpaOnnxCreateOfflineTts") && BIND(destroy, "SherpaOnnxDestroyOfflineTts") &&
         BIND(speakers, "SherpaOnnxOfflineTtsNumSpeakers") &&
         BIND(generate, "SherpaOnnxOfflineTtsGenerateWithConfig") &&
         BIND(destroy_audio, "SherpaOnnxDestroyOfflineTtsGeneratedAudio");
#undef BIND
}

static int32_t load(Tts *h) {
  if (h->model) return LOAD_OK;
  for (int i = 0; i < FILES; i++)
    if (!library_has(h->files[i])) return LOAD_MISSING;
  for (int i = 0; i < MODELS; i++)
    if (!is_whole_model(h->files[i])) return LOAD_DAMAGED;
  if (!has_size(h->files[INDEXER], INDEXER_BYTES) || !has_voices(h->files[VOICES])) return LOAD_DAMAGED;
  void *lib = library_open(h->library_dir);
  if (!lib) return LOAD_NO_LIBRARY;
  if (!bind_api(lib, &h->api)) {
    dlclose(lib);
    return LOAD_WRONG_LIBRARY;
  }
  SherpaOnnxOfflineTtsConfig c;
  memset(&c, 0, sizeof c);
  c.model.supertonic.duration_predictor = h->files[DURATION];
  c.model.supertonic.text_encoder = h->files[TEXT];
  c.model.supertonic.vector_estimator = h->files[VECTOR];
  c.model.supertonic.vocoder = h->files[VOCODER];
  c.model.supertonic.tts_json = h->files[CONFIG];
  c.model.supertonic.unicode_indexer = h->files[INDEXER];
  c.model.supertonic.voice_style = h->files[VOICES];
  c.model.num_threads = h->threads;
  c.model.provider = "cpu";
  h->model = h->api.create(&c);
  if (h->model && h->api.speakers(h->model) != VOICE_COUNT) unload(h);
  return h->model ? LOAD_OK : LOAD_REJECTED;
}

// Loads the model once; later calls return at once. Returns one of the LOAD codes. The caller has to
// have checked tts.json.
int32_t crastu_tts_load(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return LOAD_MEMORY;
  pthread_mutex_lock(&h->turn);
  int32_t code = load(h);
  pthread_mutex_unlock(&h->turn);
  return code;
}

int32_t crastu_tts_is_loaded(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return 0;
  pthread_mutex_lock(&h->turn);
  int32_t is = h->model != NULL;
  pthread_mutex_unlock(&h->turn);
  return is;
}

// Speaks one sentence with the loaded model and returns the sound, or 0. `language` is one of the
// model's codes, `seed` any number: the same one gives the same sound.
uint64_t crastu_tts_speak(uint64_t handle, const uint8_t *text, size_t text_len, const uint8_t *language,
                          size_t language_len, int32_t voice, int32_t steps, float speed, int32_t seed) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h || !text_len || language_len == 0 || language_len > 2 || voice < 0 || voice >= VOICE_COUNT) return 0;
  if (steps < 1 || steps > 64 || !(speed >= 0.1f && speed <= 10) || seed < 0) return 0;
  for (size_t i = 0; i < language_len; i++)
    if (language[i] < 'a' || language[i] > 'z') return 0;
  char *copy = library_text(text, text_len);
  Spoken *out = calloc(1, sizeof *out);
  const SherpaOnnxGeneratedAudio *audio = NULL;
  if (copy && out) {
    // The text is cut into sentences before, so the model shall not cut it again.
    char extra[96];
    snprintf(extra, sizeof extra, "{\"lang\":\"%.*s\",\"seed\":%d,\"max_len\":100000}", (int)language_len,
             (const char *)language, (int)seed);
    SherpaOnnxGenerationConfig c;
    memset(&c, 0, sizeof c);
    c.speed = speed;
    c.sid = voice;
    c.num_steps = steps;
    c.extra = extra;
    pthread_mutex_lock(&h->turn);
    if (h->model) audio = h->api.generate(h->model, copy, &c, NULL, NULL);
    if (audio && audio->n > 0 && audio->sample_rate > 0 && (out->samples = malloc(audio->n * sizeof(float)))) {
      memcpy(out->samples, audio->samples, audio->n * sizeof(float));
      out->count = audio->n;
      out->rate = audio->sample_rate;
    }
    if (audio) h->api.destroy_audio(audio);
    pthread_mutex_unlock(&h->turn);
  }
  free(copy);
  if (out && out->samples) return (uint64_t)(uintptr_t)out;
  free(out);
  return 0;
}

uint64_t crastu_tts_count(uint64_t sound) { return ((Spoken *)(uintptr_t)sound)->count; }

int32_t crastu_tts_rate(uint64_t sound) { return ((Spoken *)(uintptr_t)sound)->rate; }

// Copies the sound and frees it. `out` has to have room for all of it.
void crastu_tts_take(uint64_t sound, float *out, size_t cap) {
  Spoken *s = (Spoken *)(uintptr_t)sound;
  if (cap >= s->count) memcpy(out, s->samples, s->count * sizeof(float));
  free(s->samples);
  free(s);
}
