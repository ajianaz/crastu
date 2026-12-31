// Whisper through the sherpa-onnx C API, behind a handle. The library is opened with `dlopen`
// at load time and not linked, so a test binary needs no LD_LIBRARY_PATH or rpath, and a missing
// library is an error instead of a program that does not start.
//
// sherpa-onnx ends the process on some bad input (an unknown language, an ONNX file that is not
// Whisper, no samples), so everything it does not check itself is checked here first.
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <limits.h>
#include <mach-o/dyld.h>
#include <sys/sysctl.h>
#define LIBRARY_NAME "libsherpa-onnx-c-api.dylib"
#else
#include <linux/limits.h>
#define LIBRARY_NAME "libsherpa-onnx-c-api.so"
#endif
#include "sherpa-onnx/c-api/c-api.h"
#include "word_model.h"

// The version in pins.json. Another one may lay out the config structs differently.
#define SHERPA_VERSION "2.0.1"

// Kept in step with `load_failure` in sherpa.blood.
enum {
  LOAD_OK = 0,
  LOAD_NO_ENCODER = 1,
  LOAD_NO_DECODER = 2,
  LOAD_NO_TOKENS = 3,
  LOAD_NOT_WHISPER = 4,
  LOAD_NO_LIBRARY = 5,
  LOAD_WRONG_LIBRARY = 6,
  LOAD_REJECTED = 7,
  LOAD_MEMORY = 8,
  LOAD_NO_WORDS = 9, // this model cannot tell when a word was said
  LOAD_NO_ROOM = 10, // the copy of the decoder for word times could not be written
};
enum { RUN_NOT_LOADED = -1, RUN_LANGUAGE = -2, RUN_FAILED = -3, RUN_TOO_LONG = -4 };

// 100 ms. sherpa-onnx crashes on a clip of a few samples.
enum { MIN_SAMPLES = 1600 };

typedef struct {
  __typeof__(&SherpaOnnxGetVersionStr) version;
  __typeof__(&SherpaOnnxCreateOfflineRecognizer) create;
  __typeof__(&SherpaOnnxDestroyOfflineRecognizer) destroy;
  __typeof__(&SherpaOnnxOfflineRecognizerSetConfig) set_config;
  __typeof__(&SherpaOnnxCreateOfflineStream) create_stream;
  __typeof__(&SherpaOnnxDestroyOfflineStream) destroy_stream;
  __typeof__(&SherpaOnnxAcceptWaveformOffline) accept;
  __typeof__(&SherpaOnnxDecodeOfflineStream) decode;
  __typeof__(&SherpaOnnxGetOfflineStreamResult) result;
  __typeof__(&SherpaOnnxDestroyOfflineRecognizerResult) destroy_result;
} Api;

typedef struct {
  // Set by `open` and never changed.
  char *library_dir, *encoder, *decoder, *word_decoder, *tokens, *provider;
  int32_t threads;
  // Whose turn it is. Somebody who is dictating goes before a long job: `patient` waits for `idle`
  // until no other call does. A plain lock could give the model to the long job again and again.
  pthread_mutex_t turn;
  pthread_cond_t idle;
  int busy, urgent;
  int loaded; // how far, as the last turn left it: 1 for text, 2 for word times too
  // Everything below belongs to the one whose turn it is.
  Api api;
  const SherpaOnnxOfflineRecognizer *recognizer; // NULL until loaded
  int has_words;                                 // whether it runs the decoder with word times
  int times;                                     // whether it is set to give them
  int text_layers, text_heads;
  int refuses_words; // the model did not load with word times, and is not tried again
  char language[16];                             // what the recognizer is set to, "" to detect
  char languages[2048];                          // ",en,id,...," from the model
} Stt;

static void take_turn(Stt *h, int patient) {
  pthread_mutex_lock(&h->turn);
  h->urgent += !patient;
  while (h->busy || (patient && h->urgent)) pthread_cond_wait(&h->idle, &h->turn);
  h->urgent -= !patient;
  h->busy = 1;
  pthread_mutex_unlock(&h->turn);
}

static void end_turn(Stt *h) {
  pthread_mutex_lock(&h->turn);
  h->loaded = h->recognizer ? 1 + h->has_words : 0;
  h->busy = 0;
  pthread_cond_broadcast(&h->idle);
  pthread_mutex_unlock(&h->turn);
}

// Asked before each clip. A turn for the answer alone would let a long job in between.
static int is_loaded(Stt *h, int wanted) {
  pthread_mutex_lock(&h->turn);
  int loaded = h->loaded;
  pthread_mutex_unlock(&h->turn);
  return loaded >= wanted;
}

static char *copy_text(const uint8_t *s, size_t n) {
  char *out = malloc(n + 1);
  if (!out) return NULL;
  if (n) memcpy(out, s, n);
  out[n] = 0;
  return out;
}

static void free_stt(Stt *h) {
  free(h->library_dir);
  free(h->encoder);
  free(h->decoder);
  free(h->word_decoder);
  free(h->tokens);
  free(h->provider);
  pthread_cond_destroy(&h->idle);
  pthread_mutex_destroy(&h->turn);
  free(h);
}

// Remembers the configuration and loads nothing. Returns 0 only when memory runs out.
uint64_t crastu_stt_open(const uint8_t *library_dir, size_t library_dir_len, const uint8_t *encoder,
                         size_t encoder_len, const uint8_t *decoder, size_t decoder_len,
                         const uint8_t *tokens, size_t tokens_len, const uint8_t *provider,
                         size_t provider_len, int32_t threads) {
  Stt *h = calloc(1, sizeof *h);
  if (!h) return 0;
  pthread_mutex_init(&h->turn, NULL);
  pthread_cond_init(&h->idle, NULL);
  h->library_dir = copy_text(library_dir, library_dir_len);
  h->encoder = copy_text(encoder, encoder_len);
  h->decoder = copy_text(decoder, decoder_len);
  h->word_decoder = malloc(decoder_len + sizeof ".words");
  if (h->word_decoder && h->decoder) sprintf(h->word_decoder, "%s.words", h->decoder);
  h->tokens = copy_text(tokens, tokens_len);
  h->provider = copy_text(provider, provider_len);
  h->threads = threads;
  if (!h->library_dir || !h->encoder || !h->decoder || !h->word_decoder || !h->tokens || !h->provider) {
    free_stt(h);
    return 0;
  }
  return (uint64_t)(uintptr_t)h;
}

void crastu_stt_close(uint64_t handle) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return;
  if (h->recognizer) h->api.destroy(h->recognizer);
  // The library stays mapped: ONNX Runtime does not support being unloaded.
  free_stt(h);
}

// Performance cores up to 4. More threads do not make Whisper faster, they only heat the machine.
int32_t crastu_stt_default_threads(void) {
  long n = 0;
#ifdef __APPLE__
  int cores = 0;
  size_t size = sizeof cores;
  if (sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, NULL, 0) == 0) n = cores;
#endif
  if (n < 1) n = sysconf(_SC_NPROCESSORS_ONLN) / 2;
  return n < 1 ? 1 : n > 4 ? 4 : (int32_t)n;
}

static int is_file(const char *path) {
  struct stat st;
  return stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, R_OK) == 0;
}

// The text value of `key` in ONNX metadata: `key 0x12 <length varint> <value>`. False if absent.
static int metadata(const uint8_t *buf, size_t n, const char *key, char *out, size_t cap) {
  size_t k = strlen(key);
  for (size_t i = n; i-- > 0;) {
    if (n - i < k + 2 || buf[i] != (uint8_t)key[0] || memcmp(buf + i, key, k) || buf[i + k] != 0x12)
      continue;
    size_t at = i + k + 1, len = buf[at] & 0x7f;
    if (buf[at++] & 0x80) {
      if (at >= n) return 0;
      len |= (size_t)(buf[at] & 0x7f) << 7;
      if (buf[at++] & 0x80) return 0;
    }
    if (len > n - at || len >= cap) return 0;
    memcpy(out, buf + at, len);
    out[len] = 0;
    return 1;
  }
  return 0;
}

// Whether the encoder is a Whisper one, which sherpa-onnx assumes and ends the process without.
// The exporter's metadata is at the end of the file, and it lists the languages the model knows.
static int read_model_info(Stt *h) {
  enum { TAIL = 64 * 1024 };
  FILE *f = fopen(h->encoder, "rb");
  if (!f) return 0;
  uint8_t *buf = malloc(TAIL);
  size_t n = 0;
  if (buf && fseek(f, 0, SEEK_END) == 0) {
    long size = ftell(f);
    if (size > 0 && fseek(f, size > TAIL ? size - TAIL : 0, SEEK_SET) == 0) n = fread(buf, 1, TAIL, f);
  }
  fclose(f);
  static const char *const needed[] = {"n_text_layer", "n_text_head", "n_text_ctx", "n_text_state", "sot",
                                       "eot", "sot_sequence", "is_multilingual"};
  char value[1024] = "";
  int ok = n && metadata(buf, n, "n_mels", value, sizeof value);
  for (size_t i = 0; ok && i < sizeof needed / sizeof *needed; i++) {
    ok = metadata(buf, n, needed[i], value, sizeof value);
    if (i == 0) h->text_layers = atoi(value);
    if (i == 1) h->text_heads = atoi(value);
  }
  if (ok) {
    if (strcmp(value, "1") == 0) {
      ok = metadata(buf, n, "all_language_codes", value, sizeof value);
    } else {
      strcpy(value, "en");
    }
    snprintf(h->languages, sizeof h->languages, ",%s,", value);
  }
  free(buf);
  return ok;
}

// Every line must be `symbol id`: sherpa-onnx ends the process on anything after the id. A file for
// another model gives empty text, not an error, so the size counts too: Whisper has 50,000 and more.
static int is_whisper_tokens(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f) return 0;
  enum { SYMBOL, GAP, ID } at = SYMBOL;
  char buf[16384];
  size_t n, lines = 0, length = 0; // of the part of the line we are in
  int ok = 1;
  while (ok && (n = fread(buf, 1, sizeof buf, f)) > 0) {
    for (size_t i = 0; ok && i < n; i++) {
      char c = buf[i];
      if (c == '\n') {
        ok = at == ID;
        at = SYMBOL;
        length = 0;
        lines++;
      } else if (c == ' ' || c == '\t') {
        ok = (at == SYMBOL && length > 0) || at == GAP;
        at = GAP;
      } else if (at == SYMBOL) {
        length++;
      } else {
        if (at == GAP) length = 0;
        at = ID;
        ok = c >= '0' && c <= '9' && ++length <= 9;
      }
    }
  }
  ok = ok && !ferror(f) && (at == ID || (at == SYMBOL && length == 0)); // the last line may lack \n
  fclose(f);
  return ok && lines >= 50000;
}

static void *open_in(const char *dir, const char *below) {
  char path[PATH_MAX + 64];
  if (snprintf(path, sizeof path, "%s%s/%s", dir, below, LIBRARY_NAME) >= (int)sizeof path) return NULL;
  return dlopen(path, RTLD_NOW | RTLD_LOCAL);
}

// The configured folder, or the program's own folder and the `Frameworks` folder of its bundle.
static void *open_library(const char *dir) {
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

static int bind_api(void *lib, Api *api) {
#define BIND(field, name) (*(void **)&api->field = dlsym(lib, name)) != NULL
  return BIND(version, "SherpaOnnxGetVersionStr") && strcmp(api->version(), SHERPA_VERSION) == 0 &&
         BIND(create, "SherpaOnnxCreateOfflineRecognizer") &&
         BIND(destroy, "SherpaOnnxDestroyOfflineRecognizer") &&
         BIND(set_config, "SherpaOnnxOfflineRecognizerSetConfig") &&
         BIND(create_stream, "SherpaOnnxCreateOfflineStream") &&
         BIND(destroy_stream, "SherpaOnnxDestroyOfflineStream") &&
         BIND(accept, "SherpaOnnxAcceptWaveformOffline") &&
         BIND(decode, "SherpaOnnxDecodeOfflineStream") &&
         BIND(result, "SherpaOnnxGetOfflineStreamResult") &&
         BIND(destroy_result, "SherpaOnnxDestroyOfflineRecognizerResult");
#undef BIND
}

static SherpaOnnxOfflineRecognizerConfig config_of(const Stt *h) {
  SherpaOnnxOfflineRecognizerConfig c;
  memset(&c, 0, sizeof c);
  c.feat_config.sample_rate = 16000;
  c.feat_config.feature_dim = 80;
  c.model_config.whisper.encoder = h->encoder;
  c.model_config.whisper.decoder = h->has_words ? h->word_decoder : h->decoder;
  c.model_config.whisper.language = h->language;
  c.model_config.whisper.task = "transcribe";
  c.model_config.whisper.enable_token_timestamps = h->times;
  c.model_config.tokens = h->tokens;
  c.model_config.num_threads = h->threads > 0 ? h->threads : crastu_stt_default_threads();
  c.model_config.provider = h->provider;
  c.decoding_method = "greedy_search";
  return c;
}

static int32_t create(Stt *h, int with_words) {
  h->has_words = with_words;
  h->times = 0;
  SherpaOnnxOfflineRecognizerConfig c = config_of(h);
  h->recognizer = h->api.create(&c);
  return h->recognizer ? LOAD_OK : LOAD_REJECTED;
}

// The model for text and, when `words`, for word times too. The second one also serves the first,
// so there is never more than one in memory. It is taken at once when an earlier run prepared it.
static int32_t load(Stt *h, int words) {
  if (h->recognizer && (h->has_words || !words)) return LOAD_OK;
  if (words && h->refuses_words) return LOAD_NO_WORDS;
  if (!is_file(h->encoder)) return LOAD_NO_ENCODER;
  if (!is_file(h->decoder)) return LOAD_NO_DECODER;
  if (!is_file(h->tokens)) return LOAD_NO_TOKENS;
  if (!read_model_info(h) || !is_whisper_tokens(h->tokens)) return LOAD_NOT_WHISPER;
  if (!h->recognizer) {
    void *lib = open_library(h->library_dir);
    if (!lib) return LOAD_NO_LIBRARY;
    if (!bind_api(lib, &h->api)) {
      dlclose(lib);
      return LOAD_WRONG_LIBRARY;
    }
  }
  if (words) {
    int made = word_model_make(h->decoder, h->word_decoder, h->text_layers, h->text_heads);
    if (made != WORD_MODEL_OK) return made == WORD_MODEL_UNKNOWN ? LOAD_NO_WORDS : LOAD_NO_ROOM;
    if (h->recognizer) h->api.destroy(h->recognizer);
    h->recognizer = NULL;
  } else if (!word_model_is_ready(h->decoder, h->word_decoder, h->text_layers, h->text_heads)) {
    return create(h, 0);
  }
  if (create(h, 1) == LOAD_OK) return LOAD_OK;
  unlink(h->word_decoder); // a decoder built in another way
  h->refuses_words = words;
  int32_t code = create(h, 0);
  return words && code == LOAD_OK ? LOAD_NO_WORDS : code;
}

// Loads the model once; later calls return at once. Returns one of the LOAD codes.
int32_t crastu_stt_load(uint64_t handle) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return LOAD_MEMORY;
  if (is_loaded(h, 1)) return LOAD_OK;
  take_turn(h, 0);
  int32_t code = load(h, 0);
  end_turn(h);
  return code;
}

// Loads the model with word times. The first call per model writes a copy of the decoder next to it.
int32_t crastu_stt_load_words(uint64_t handle) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return LOAD_MEMORY;
  if (is_loaded(h, 2)) return LOAD_OK;
  take_turn(h, 1);
  int32_t code = load(h, 1);
  end_turn(h);
  return code;
}

static int knows_language(const Stt *h, const char *code) {
  char key[sizeof h->language + 2];
  snprintf(key, sizeof key, ",%s,", code);
  return *code && !strchr(code, ',') && strstr(h->languages, key) != NULL;
}

// Whether any 100 ms of the clip is louder than -40 dBFS, as speech into a microphone is.
static int is_loud(const float *samples, size_t count) {
  for (size_t at = 0; at + MIN_SAMPLES <= count; at += MIN_SAMPLES) {
    double energy = 0;
    for (size_t i = at; i < at + MIN_SAMPLES; i++) energy += (double)samples[i] * samples[i];
    if (energy > MIN_SAMPLES * 1e-4) return 1;
  }
  return 0;
}

// Decodes one clip in the wanted language. Returns NULL and sets `code` when that is not possible.
static const SherpaOnnxOfflineRecognizerResult *decode(Stt *h, const float *samples, size_t count,
                                                       const uint8_t *language, size_t language_len,
                                                       int times, int64_t *code) {
  *code = RUN_NOT_LOADED;
  if (!h->recognizer || (times && !h->has_words)) return NULL;
  *code = RUN_FAILED;
  if (!samples || count < MIN_SAMPLES || count > INT32_MAX) return NULL;
  char wanted[sizeof h->language] = "";
  *code = RUN_LANGUAGE;
  if (language_len >= sizeof wanted) return NULL;
  if (language_len) memcpy(wanted, language, language_len);
  if (language_len && !knows_language(h, wanted)) return NULL;
  if (strcmp(wanted, h->language) != 0 || times != h->times) {
    memcpy(h->language, wanted, sizeof wanted);
    h->times = times;
    SherpaOnnxOfflineRecognizerConfig c = config_of(h);
    h->api.set_config(h->recognizer, &c);
  }
  *code = RUN_FAILED;
  const SherpaOnnxOfflineStream *stream = h->api.create_stream(h->recognizer);
  if (!stream) return NULL;
  h->api.accept(stream, 16000, samples, (int32_t)count);
  h->api.decode(h->recognizer, stream);
  const SherpaOnnxOfflineRecognizerResult *r = h->api.result(stream);
  h->api.destroy_stream(stream);
  return r;
}

// Writes the language of `r` to `heard`, padded with zeros. False when the decoding failed:
// sherpa-onnx catches that and returns a result without text and language. English-only models never
// report a language, so there it looks like a clip without words, and the loudness decides.
static int was_decoded(const Stt *h, const SherpaOnnxOfflineRecognizerResult *r, const float *samples,
                       size_t count, uint8_t *heard, size_t heard_cap) {
  int english_only = strcmp(h->languages, ",en,") == 0;
  const char *lang = english_only ? "en" : r->lang ? r->lang : "";
  size_t len = strlen(lang);
  if (!r->text || (!*r->text && (english_only ? is_loud(samples, count) : len == 0))) return 0;
  if (heard_cap) memset(heard, 0, heard_cap);
  if (len < heard_cap) memcpy(heard, lang, len);
  return 1;
}

// Transcribes one clip of 0.1 to 29 seconds. `language` is a Whisper code, empty to detect it.
// Returns the length of `text` or a RUN code; `heard` gets the language. `patient` gives way to others.
int64_t crastu_stt_run(uint64_t handle, const float *samples, size_t count, const uint8_t *language,
                       size_t language_len, uint8_t *text, size_t text_cap, uint8_t *heard,
                       size_t heard_cap, int32_t patient) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return RUN_NOT_LOADED;
  take_turn(h, patient != 0);
  int64_t out;
  const SherpaOnnxOfflineRecognizerResult *r = decode(h, samples, count, language, language_len, 0, &out);
  if (r && was_decoded(h, r, samples, count, heard, heard_cap)) {
    size_t len = strlen(r->text);
    out = len > text_cap ? RUN_TOO_LONG : (int64_t)len;
    if (len <= text_cap) memcpy(text, r->text, len);
  }
  if (r) h->api.destroy_result(r);
  end_turn(h);
  return out;
}

// Like `crastu_stt_run`, for a long job, after `crastu_stt_load_words`: gives way to the other
// calls. Returns the number of tokens. `text` gets them, each with a zero after it, and `starts`
// and `ends` when each was said, in seconds. A token may end in the middle of a character.
int64_t crastu_stt_run_words(uint64_t handle, const float *samples, size_t count,
                             const uint8_t *language, size_t language_len, uint8_t *text,
                             size_t text_cap, uint8_t *heard, size_t heard_cap, float *starts,
                             size_t starts_cap, float *ends, size_t ends_cap) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return RUN_NOT_LOADED;
  take_turn(h, 1);
  int64_t out;
  const SherpaOnnxOfflineRecognizerResult *r = decode(h, samples, count, language, language_len, 1, &out);
  if (r && was_decoded(h, r, samples, count, heard, heard_cap)) {
    size_t n = r->count > 0 ? (size_t)r->count : 0, used = 0;
    float delay = word_model_delay(h->text_layers, h->text_heads);
    if (n > 0 && (!r->timestamps || !r->durations || !r->tokens_arr)) {
      out = RUN_FAILED;
    } else {
      out = n > starts_cap || n > ends_cap ? RUN_TOO_LONG : (int64_t)n;
      for (size_t i = 0; out >= 0 && i < n; i++) {
        size_t len = strlen(r->tokens_arr[i]) + 1;
        if (len > text_cap - used) {
          out = RUN_TOO_LONG;
          break;
        }
        memcpy(text + used, r->tokens_arr[i], len);
        used += len;
        starts[i] = r->timestamps[i] + delay;
        ends[i] = starts[i] + r->durations[i];
      }
    }
  }
  if (r) h->api.destroy_result(r);
  end_turn(h);
  return out;
}
