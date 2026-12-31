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
  pthread_mutex_t lock; // guards everything below
  char *library_dir, *encoder, *decoder, *tokens, *provider;
  int32_t threads;
  Api api;
  const SherpaOnnxOfflineRecognizer *recognizer; // NULL until loaded
  char language[16];                             // what the recognizer is set to, "" to detect
  char languages[2048];                          // ",en,id,...," from the model
} Stt;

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
  free(h->tokens);
  free(h->provider);
  pthread_mutex_destroy(&h->lock);
  free(h);
}

// Remembers the configuration and loads nothing. Returns 0 only when memory runs out.
uint64_t crastu_stt_open(const uint8_t *library_dir, size_t library_dir_len, const uint8_t *encoder,
                         size_t encoder_len, const uint8_t *decoder, size_t decoder_len,
                         const uint8_t *tokens, size_t tokens_len, const uint8_t *provider,
                         size_t provider_len, int32_t threads) {
  Stt *h = calloc(1, sizeof *h);
  if (!h) return 0;
  pthread_mutex_init(&h->lock, NULL);
  h->library_dir = copy_text(library_dir, library_dir_len);
  h->encoder = copy_text(encoder, encoder_len);
  h->decoder = copy_text(decoder, decoder_len);
  h->tokens = copy_text(tokens, tokens_len);
  h->provider = copy_text(provider, provider_len);
  h->threads = threads;
  if (!h->library_dir || !h->encoder || !h->decoder || !h->tokens || !h->provider) {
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
  static const char *const needed[] = {"n_text_layer", "n_text_ctx", "n_text_state", "sot",
                                       "eot", "sot_sequence", "is_multilingual"};
  char value[1024] = "";
  int ok = n && metadata(buf, n, "n_mels", value, sizeof value);
  for (size_t i = 0; ok && i < sizeof needed / sizeof *needed; i++)
    ok = metadata(buf, n, needed[i], value, sizeof value);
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
  c.model_config.whisper.decoder = h->decoder;
  c.model_config.whisper.language = h->language;
  c.model_config.whisper.task = "transcribe";
  c.model_config.tokens = h->tokens;
  c.model_config.num_threads = h->threads > 0 ? h->threads : crastu_stt_default_threads();
  c.model_config.provider = h->provider;
  c.decoding_method = "greedy_search";
  return c;
}

static int32_t load(Stt *h) {
  if (h->recognizer) return LOAD_OK;
  if (!is_file(h->encoder)) return LOAD_NO_ENCODER;
  if (!is_file(h->decoder)) return LOAD_NO_DECODER;
  if (!is_file(h->tokens)) return LOAD_NO_TOKENS;
  if (!read_model_info(h) || !is_whisper_tokens(h->tokens)) return LOAD_NOT_WHISPER;
  void *lib = open_library(h->library_dir);
  if (!lib) return LOAD_NO_LIBRARY;
  if (!bind_api(lib, &h->api)) {
    dlclose(lib);
    return LOAD_WRONG_LIBRARY;
  }
  SherpaOnnxOfflineRecognizerConfig c = config_of(h);
  h->recognizer = h->api.create(&c);
  return h->recognizer ? LOAD_OK : LOAD_REJECTED;
}

// Loads the model once; later calls return at once. Returns one of the LOAD codes.
int32_t crastu_stt_load(uint64_t handle) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return LOAD_MEMORY;
  pthread_mutex_lock(&h->lock);
  int32_t code = load(h);
  pthread_mutex_unlock(&h->lock);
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

static int64_t run(Stt *h, const float *samples, size_t count, const uint8_t *language,
                   size_t language_len, uint8_t *text, size_t text_cap, uint8_t *heard,
                   size_t heard_cap) {
  if (!h->recognizer) return RUN_NOT_LOADED;
  if (!samples || count < MIN_SAMPLES || count > INT32_MAX) return RUN_FAILED;
  char code[sizeof h->language] = "";
  if (language_len >= sizeof code) return RUN_LANGUAGE;
  if (language_len) memcpy(code, language, language_len);
  if (language_len && !knows_language(h, code)) return RUN_LANGUAGE;
  if (strcmp(code, h->language) != 0) {
    memcpy(h->language, code, sizeof code);
    SherpaOnnxOfflineRecognizerConfig c = config_of(h);
    h->api.set_config(h->recognizer, &c);
  }
  const SherpaOnnxOfflineStream *stream = h->api.create_stream(h->recognizer);
  if (!stream) return RUN_FAILED;
  h->api.accept(stream, 16000, samples, (int32_t)count);
  h->api.decode(h->recognizer, stream);
  const SherpaOnnxOfflineRecognizerResult *r = h->api.result(stream);
  int64_t out = RUN_FAILED;
  if (r && r->text) {
    // English-only models do not report a language.
    int english_only = strcmp(h->languages, ",en,") == 0;
    const char *lang = english_only ? "en" : r->lang ? r->lang : "";
    size_t len = strlen(r->text), lang_len = strlen(lang);
    // sherpa-onnx catches a failed decode and returns a result without text and language.
    // On an English-only model that looks like a clip without words, so the loudness decides.
    if (len == 0 && (english_only ? is_loud(samples, count) : lang_len == 0)) {
      out = RUN_FAILED;
    } else if (len > text_cap) {
      out = RUN_TOO_LONG;
    } else {
      memcpy(text, r->text, len);
      if (heard_cap) {
        memset(heard, 0, heard_cap);
        if (lang_len < heard_cap) memcpy(heard, lang, lang_len);
      }
      out = (int64_t)len;
    }
  }
  if (r) h->api.destroy_result(r);
  h->api.destroy_stream(stream);
  return out;
}

// Transcribes one clip of 0.1 to 29 seconds. `language` is a Whisper code, empty to detect it.
// Returns the length of `text` or a RUN code; `heard` gets the language, padded with zeros.
int64_t crastu_stt_run(uint64_t handle, const float *samples, size_t count, const uint8_t *language,
                       size_t language_len, uint8_t *text, size_t text_cap, uint8_t *heard,
                       size_t heard_cap) {
  Stt *h = (Stt *)(uintptr_t)handle;
  if (!h) return RUN_NOT_LOADED;
  pthread_mutex_lock(&h->lock);
  int64_t out = run(h, samples, count, language, language_len, text, text_cap, heard, heard_cap);
  pthread_mutex_unlock(&h->lock);
  return out;
}
