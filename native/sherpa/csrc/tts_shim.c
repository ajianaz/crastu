// Supertonic 3, text to speech, through the sherpa-onnx C API, behind a handle.
//
// sherpa-onnx ends the process on a file it cannot use, so each one is checked here first, as in
// sherpa_shim.c. The calls on one handle take turns.
//
// Everything that is done with the model happens on one thread of the handle. It has a low priority, which
// the threads that the library starts on it take over, so a dictation goes first. And it gives the memory of
// the model back when nobody has spoken for a while.
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <pthread/qos.h>
#else
#include <sys/resource.h>
#endif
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
  float *samples;
  size_t count;
  int32_t rate;
} Spoken;

enum { NOTHING, LOAD, UNLOAD, SPEAK, STOP };

typedef struct {
  char *library_dir, *files[FILES];
  int32_t threads;
  uint64_t idle_ms;     // 0 keeps the model
  pthread_mutex_t turn; // one caller at a time
  pthread_t worker;     // belongs to the holder of the turn, as has_worker
  int has_worker;
  // Everything below belongs to the holder of the lock. The worker has it while it works.
  pthread_mutex_t lock;
  pthread_cond_t asked, answered;
  int wish;
  int32_t code;                     // what LOAD came to
  const char *text;                 // what SPEAK is to say
  const SherpaOnnxGenerationConfig *how;
  Spoken *out;
  Api api;
  const SherpaOnnxOfflineTts *model; // NULL until loaded
} Tts;

static void free_tts(Tts *h) {
  free(h->library_dir);
  for (int i = 0; i < FILES; i++) free(h->files[i]);
  pthread_mutex_destroy(&h->turn);
  pthread_mutex_destroy(&h->lock);
  pthread_cond_destroy(&h->asked);
  pthread_cond_destroy(&h->answered);
  free(h);
}

// Remembers the configuration and loads nothing. Returns 0 only when memory runs out.
uint64_t crastu_tts_open(const uint8_t *library_dir, size_t library_dir_len, const uint8_t *model_dir,
                         size_t model_dir_len, int32_t threads, uint64_t idle_ms) {
  Tts *h = calloc(1, sizeof *h);
  if (!h) return 0;
  pthread_mutex_init(&h->turn, NULL);
  pthread_mutex_init(&h->lock, NULL);
  pthread_cond_init(&h->asked, NULL);
  pthread_cond_init(&h->answered, NULL);
  h->idle_ms = idle_ms;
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

static void speak(Tts *h) {
  if (!h->model) return;
  const SherpaOnnxGeneratedAudio *audio = h->api.generate(h->model, h->text, h->how, NULL, NULL);
  if (!audio) return;
  if (audio->n > 0 && audio->sample_rate > 0 && (h->out->samples = malloc(audio->n * sizeof(float)))) {
    memcpy(h->out->samples, audio->samples, audio->n * sizeof(float));
    h->out->count = audio->n;
    h->out->rate = audio->sample_rate;
  }
  h->api.destroy_audio(audio);
}

// Waits for a wish and returns it, or UNLOAD when none came in the idle time.
static int next_wish(Tts *h) {
  struct timespec until;
  clock_gettime(CLOCK_REALTIME, &until);
  until.tv_sec += (time_t)(h->idle_ms / 1000);
  until.tv_nsec += (long)(h->idle_ms % 1000) * 1000000;
  if (until.tv_nsec >= 1000000000) {
    until.tv_sec++;
    until.tv_nsec -= 1000000000;
  }
  while (h->wish == NOTHING) {
    if (!h->model || !h->idle_ms) pthread_cond_wait(&h->asked, &h->lock);
    else if (pthread_cond_timedwait(&h->asked, &h->lock, &until) == ETIMEDOUT && h->wish == NOTHING) return UNLOAD;
  }
  return h->wish;
}

static void *work(void *handle) {
  Tts *h = handle;
#ifdef __APPLE__
  pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0);
#else
  setpriority(PRIO_PROCESS, 0, 10); // On Linux this is the thread alone.
#endif
  pthread_mutex_lock(&h->lock);
  for (int wish = NOTHING; wish != STOP;) {
    wish = next_wish(h);
    if (wish == LOAD) h->code = load(h);
    if (wish == SPEAK) speak(h);
    if (wish == UNLOAD || wish == STOP) unload(h);
    if (h->wish != NOTHING) {
      h->wish = NOTHING;
      pthread_cond_signal(&h->answered);
    }
  }
  pthread_mutex_unlock(&h->lock);
  return NULL;
}

// Starts the worker with the first wish. The turn has to be held.
static int has_worker(Tts *h) {
  if (h->has_worker) return 1;
  pthread_attr_t attributes;
  if (pthread_attr_init(&attributes) != 0) return 0;
  // ONNX Runtime goes deep into a graph, and a thread of macOS has half a megabyte otherwise.
  pthread_attr_setstacksize(&attributes, 8 << 20);
  h->has_worker = pthread_create(&h->worker, &attributes, work, h) == 0;
  pthread_attr_destroy(&attributes);
  return h->has_worker;
}

// Has the worker do `wish` and waits for it. The lock has to be held, and the turn.
static void ask(Tts *h, int wish) {
  h->wish = wish;
  pthread_cond_signal(&h->asked);
  while (h->wish != NOTHING) pthread_cond_wait(&h->answered, &h->lock);
}

// Loads the model once; later calls return at once. Returns one of the LOAD codes. The caller has to
// have checked tts.json.
int32_t crastu_tts_load(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  int32_t code = LOAD_MEMORY;
  if (!h) return code;
  pthread_mutex_lock(&h->turn);
  if (has_worker(h)) {
    pthread_mutex_lock(&h->lock);
    ask(h, LOAD);
    code = h->code;
    pthread_mutex_unlock(&h->lock);
  }
  pthread_mutex_unlock(&h->turn);
  return code;
}

int32_t crastu_tts_is_loaded(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return 0;
  pthread_mutex_lock(&h->lock);
  int32_t is = h->model != NULL;
  pthread_mutex_unlock(&h->lock);
  return is;
}

// Gives the memory of the model back. It is loaded again when it is needed.
void crastu_tts_unload(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return;
  pthread_mutex_lock(&h->turn);
  if (h->has_worker) {
    pthread_mutex_lock(&h->lock);
    ask(h, UNLOAD);
    pthread_mutex_unlock(&h->lock);
  }
  pthread_mutex_unlock(&h->turn);
}

// Nobody may use the handle any more.
void crastu_tts_close(uint64_t handle) {
  Tts *h = (Tts *)(uintptr_t)handle;
  if (!h) return;
  if (h->has_worker) {
    pthread_mutex_lock(&h->lock);
    ask(h, STOP);
    pthread_mutex_unlock(&h->lock);
    pthread_join(h->worker, NULL);
  }
  free_tts(h);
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
  if (copy && out) {
    // The library stops at a zero, so the rest would be missing without a word.
    for (size_t i = 0; i < text_len; i++)
      if ((unsigned char)copy[i] < 0x20) copy[i] = ' ';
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
    if (h->has_worker) {
      pthread_mutex_lock(&h->lock);
      h->text = copy;
      h->how = &c;
      h->out = out;
      ask(h, SPEAK);
      pthread_mutex_unlock(&h->lock);
    }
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
