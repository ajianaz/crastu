/* The filter that runs on the event tap's thread, and the queue Blood polls. Only edges of the
 * chosen key leave the filter: what the user types is never stored, not even its key codes. */
#include "mac_input.h"

#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>

/* Virtual key codes (HIToolbox Events.h). */
enum { CODE_RIGHT_COMMAND = 54, CODE_RIGHT_OPTION = 61, CODE_FN = 63, CODE_F13 = 105, CODE_GLOBE = 179 };

/* Device bits tell right from left (IOLLEvent.h); Fn has only its own mask. */
#define FLAG_RIGHT_COMMAND UINT64_C(0x10)
#define FLAG_RIGHT_OPTION UINT64_C(0x40)
#define FLAG_FN UINT64_C(0x800000)

#define QUEUE_CAP 64u
/* Down, one "other key" and up. */
#define EDGES_PER_HOLD 3u

struct edge {
    uint32_t kind;
    uint64_t at_ms;
};

struct core {
    pthread_mutex_t lock;
    uint32_t key;
    bool held;
    bool other;
    /* Readings of the real key state in this hold, see core_observe. */
    bool seen_down;
    uint32_t ups;
    uint32_t head;
    uint32_t len;
    struct edge queue[QUEUE_CAP];
};

static struct core *core_of(uint64_t handle) { return (struct core *)(uintptr_t)handle; }

static int64_t code_of(uint32_t key) {
    switch (key) {
    case CRASTU_INPUT_KEY_RIGHT_OPTION: return CODE_RIGHT_OPTION;
    case CRASTU_INPUT_KEY_RIGHT_COMMAND: return CODE_RIGHT_COMMAND;
    case CRASTU_INPUT_KEY_FN: return CODE_FN;
    default: return CODE_F13;
    }
}

static uint64_t flag_of(uint32_t key) {
    switch (key) {
    case CRASTU_INPUT_KEY_RIGHT_OPTION: return FLAG_RIGHT_OPTION;
    case CRASTU_INPUT_KEY_RIGHT_COMMAND: return FLAG_RIGHT_COMMAND;
    default: return FLAG_FN;
    }
}

static void push(struct core *c, uint32_t kind, uint64_t at_ms) {
    if (c->len == QUEUE_CAP) return; /* set_held keeps room, so this does not happen */
    c->queue[(c->head + c->len) % QUEUE_CAP] = (struct edge){.kind = kind, .at_ms = at_ms};
    c->len += 1;
}

static void set_held(struct core *c, bool down, uint64_t at_ms) {
    if (down == c->held) return; /* key repeat, or an up whose down was never reported */
    /* When nobody polls, whole new holds are dropped, so a reported down always gets its up. */
    if (down && QUEUE_CAP - c->len < EDGES_PER_HOLD) return;
    c->held = down;
    c->other = false;
    c->seen_down = false;
    c->ups = 0;
    push(c, down ? CRASTU_INPUT_EDGE_DOWN : CRASTU_INPUT_EDGE_UP, at_ms);
}

uint64_t crastu_input_core_new(uint32_t key) {
    if (key > CRASTU_INPUT_KEY_F13) return 0;
    struct core *c = calloc(1, sizeof *c);
    if (c == NULL) return 0;
    if (pthread_mutex_init(&c->lock, NULL) != 0) {
        free(c);
        return 0;
    }
    c->key = key;
    return (uint64_t)(uintptr_t)c;
}

void crastu_input_core_free(uint64_t core) {
    struct core *c = core_of(core);
    if (c == NULL) return;
    pthread_mutex_destroy(&c->lock);
    free(c);
}

int64_t crastu_input_core_keycode(uint64_t core) { return code_of(core_of(core)->key); }

void crastu_input_core_feed(uint64_t core, uint32_t type, int64_t keycode, uint64_t flags, uint64_t at_ms) {
    struct core *c = core_of(core);
    if (c == NULL) return;
    pthread_mutex_lock(&c->lock);
    bool own = keycode == code_of(c->key);
    if (own && c->key == CRASTU_INPUT_KEY_F13) {
        if (type == CRASTU_INPUT_KEY_DOWN) set_held(c, true, at_ms);
        if (type == CRASTU_INPUT_KEY_UP) set_held(c, false, at_ms);
    } else if (own) {
        if (type == CRASTU_INPUT_FLAGS_CHANGED) set_held(c, (flags & flag_of(c->key)) != 0, at_ms);
    } else if (type == CRASTU_INPUT_KEY_DOWN && c->held && !c->other
               /* The Globe key can also arrive as a key of its own. */
               && !(c->key == CRASTU_INPUT_KEY_FN && keycode == CODE_GLOBE)) {
        c->other = true;
        push(c, CRASTU_INPUT_EDGE_OTHER, at_ms);
    }
    pthread_mutex_unlock(&c->lock);
}

void crastu_input_core_resync(uint64_t core, uint32_t down, uint64_t at_ms) {
    struct core *c = core_of(core);
    if (c == NULL) return;
    pthread_mutex_lock(&c->lock);
    /* A missed up is made up for. A missed down is not: it may already be half a shortcut. */
    if (down == 0) set_held(c, false, at_ms);
    pthread_mutex_unlock(&c->lock);
}

uint32_t crastu_input_core_held(uint64_t core) {
    struct core *c = core_of(core);
    if (c == NULL) return 0;
    pthread_mutex_lock(&c->lock);
    bool held = c->held;
    pthread_mutex_unlock(&c->lock);
    return held ? 1 : 0;
}

void crastu_input_core_observe(uint64_t core, uint32_t down, uint64_t at_ms) {
    struct core *c = core_of(core);
    if (c == NULL) return;
    pthread_mutex_lock(&c->lock);
    if (c->held && down != 0) {
        c->seen_down = true;
        c->ups = 0;
    } else if (c->held && c->seen_down) {
        /* Without one "down" in this hold the system may not report this key at all, and
         * believing it would cut every hold short. */
        c->ups += 1;
        if (c->ups >= 2) set_held(c, false, at_ms);
    }
    pthread_mutex_unlock(&c->lock);
}

uint32_t crastu_input_core_next(uint64_t core, uint64_t *at_ms) {
    struct core *c = core_of(core);
    *at_ms = 0;
    if (c == NULL) return CRASTU_INPUT_EDGE_NONE;
    uint32_t kind = CRASTU_INPUT_EDGE_NONE;
    pthread_mutex_lock(&c->lock);
    if (c->len > 0) {
        kind = c->queue[c->head].kind;
        *at_ms = c->queue[c->head].at_ms;
        c->head = (c->head + 1) % QUEUE_CAP;
        c->len -= 1;
    }
    pthread_mutex_unlock(&c->lock);
    return kind;
}

/* CGEventTimestamp is documented as nanoseconds since startup, but it can also hold ticks of
 * mach_absolute_time, which are not nanoseconds on Apple Silicon. Both readings are tried and the
 * one that is a recent moment wins; a stamp that fits neither (synthetic events have 0) is now. */
uint64_t crastu_input_event_ms(uint64_t stamp, uint64_t now_ns, uint32_t numer, uint32_t denom) {
    const uint64_t recent = UINT64_C(10000000000);
    const uint64_t million = UINT64_C(1000000);
    if (stamp <= now_ns && now_ns - stamp <= recent && stamp != 0) return stamp / million;
    if (denom != 0) {
        uint64_t ns = stamp / denom * numer + stamp % denom * numer / denom;
        if (ns != 0 && ns <= now_ns && now_ns - ns <= recent) return ns / million;
    }
    return now_ns / million;
}
