/* The hold-to-talk event tap: listen-only, on a thread and run loop of its own, so that slow work
 * on the main thread never makes the system disable it. */
#include "mac_input.h"
#include "own_events.h"

#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <time.h>

_Static_assert((int)kCGEventKeyDown == CRASTU_INPUT_KEY_DOWN, "CGEventType changed");
_Static_assert((int)kCGEventKeyUp == CRASTU_INPUT_KEY_UP, "CGEventType changed");
_Static_assert((int)kCGEventFlagsChanged == CRASTU_INPUT_FLAGS_CHANGED, "CGEventType changed");

#define START_TIMEOUT_S 2

struct hotkey {
    /* One reference for the caller and one for the thread; the last one out frees. */
    atomic_int refs;
    uint64_t core;
    CFRunLoopSourceRef stop_source;
    mach_timebase_info_data_t timebase;
    CFMachPortRef tap; /* the thread's own */
    pthread_mutex_t lock;
    pthread_cond_t changed;
    /* Under the lock. */
    CFRunLoopRef loop;
    int32_t result; /* -1 until the thread knows */
    bool stopping;
};

static struct hotkey *hotkey_of(uint64_t handle) { return (struct hotkey *)(uintptr_t)handle; }

static void release(struct hotkey *h) {
    if (atomic_fetch_sub(&h->refs, 1) != 1) return;
    if (h->stop_source != NULL) CFRelease(h->stop_source);
    crastu_input_core_free(h->core);
    pthread_cond_destroy(&h->changed);
    pthread_mutex_destroy(&h->lock);
    free(h);
}

static bool is_stopping(struct hotkey *h) {
    pthread_mutex_lock(&h->lock);
    bool stopping = h->stopping;
    pthread_mutex_unlock(&h->lock);
    return stopping;
}

static bool key_is_down(const struct hotkey *h) {
    return CGEventSourceKeyState(kCGEventSourceStateHIDSystemState,
                                 (CGKeyCode)crastu_input_core_keycode(h->core));
}

/* An open menu of this app holds up the loop that polls us; native/mac_shell closes it on this. */
static void tell_key_moved(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetLocalCenter(),
                                         CFSTR("dev.crastu.dictation-key-moved"), NULL, NULL, true);
}

static CGEventRef on_event(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    (void)proxy;
    struct hotkey *h = info;
    uint64_t now_ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (is_stopping(h)) return event;
        CGEventTapEnable(h->tap, true);
        /* The key may have been released while the tap was off. */
        uint32_t before = crastu_input_core_held(h->core);
        crastu_input_core_resync(h->core, key_is_down(h) ? 1 : 0, now_ns / 1000000);
        if (crastu_input_core_held(h->core) != before) tell_key_moved();
        return event;
    }
    if (event == NULL) return event;
    if (CGEventGetIntegerValueField(event, kCGEventSourceUserData) == CRASTU_INPUT_OWN_EVENT) return event;
    uint32_t before = crastu_input_core_held(h->core);
    crastu_input_core_feed(h->core, (uint32_t)type,
                           CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode),
                           (uint64_t)CGEventGetFlags(event),
                           crastu_input_event_ms(CGEventGetTimestamp(event), now_ns,
                                                 h->timebase.numer, h->timebase.denom));
    if (crastu_input_core_held(h->core) != before) tell_key_moved();
    return event;
}

static void on_stop(void *info) {
    (void)info;
    CFRunLoopStop(CFRunLoopGetCurrent());
}

static void report(struct hotkey *h, int32_t result) {
    pthread_mutex_lock(&h->lock);
    h->result = result;
    h->loop = result == CRASTU_INPUT_OK ? CFRunLoopGetCurrent() : NULL;
    pthread_cond_broadcast(&h->changed);
    pthread_mutex_unlock(&h->lock);
}

static void *tap_thread(void *arg) {
    struct hotkey *h = arg;
    pthread_setname_np("crastu.hotkey");
    CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp)
                     | CGEventMaskBit(kCGEventFlagsChanged);
    h->tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
                              mask, on_event, h);
    CFRunLoopSourceRef source = NULL;
    if (h->tap != NULL) source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, h->tap, 0);
    if (source == NULL) {
        report(h, CRASTU_INPUT_FAILED);
    } else {
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        CFRunLoopAddSource(loop, source, kCFRunLoopCommonModes);
        /* Signalled before the loop runs, this source still fires, so a stop is never lost. */
        CFRunLoopAddSource(loop, h->stop_source, kCFRunLoopCommonModes);
        CGEventTapEnable(h->tap, true);
        report(h, CRASTU_INPUT_OK);
        CFRunLoopRun();
        pthread_mutex_lock(&h->lock);
        h->loop = NULL;
        pthread_mutex_unlock(&h->lock);
        CGEventTapEnable(h->tap, false);
        CFRunLoopRemoveSource(loop, source, kCFRunLoopCommonModes);
        CFRelease(source);
    }
    if (h->tap != NULL) {
        CFMachPortInvalidate(h->tap);
        CFRelease(h->tap);
        h->tap = NULL;
    }
    release(h);
    return NULL;
}

static struct hotkey *hotkey_new(uint32_t key) {
    struct hotkey *h = calloc(1, sizeof *h);
    if (h == NULL) return NULL;
    atomic_init(&h->refs, 1);
    pthread_mutex_init(&h->lock, NULL);
    pthread_cond_init(&h->changed, NULL);
    h->result = -1;
    mach_timebase_info(&h->timebase);
    h->core = crastu_input_core_new(key);
    CFRunLoopSourceContext context = {.version = 0, .info = NULL, .perform = on_stop};
    h->stop_source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context);
    if (h->core == 0 || h->stop_source == NULL) {
        release(h);
        return NULL;
    }
    return h;
}

int32_t crastu_input_hotkey_start(uint32_t key, uint64_t *hotkey) {
    *hotkey = 0;
    /* Creating a tap without the permission would show the system prompt. */
    if (!CGPreflightListenEventAccess()) return CRASTU_INPUT_NO_PERMISSION;
    struct hotkey *h = hotkey_new(key);
    if (h == NULL) return CRASTU_INPUT_FAILED;

    pthread_t thread;
    atomic_fetch_add(&h->refs, 1);
    if (pthread_create(&thread, NULL, tap_thread, h) != 0) {
        release(h);
        release(h);
        return CRASTU_INPUT_FAILED;
    }
    pthread_detach(thread);

    const struct timespec step = {.tv_sec = START_TIMEOUT_S, .tv_nsec = 0};
    pthread_mutex_lock(&h->lock);
    while (h->result == -1) {
        if (pthread_cond_timedwait_relative_np(&h->changed, &h->lock, &step) != 0) break;
    }
    int32_t result = h->result == -1 ? CRASTU_INPUT_TIMEOUT : h->result;
    pthread_mutex_unlock(&h->lock);
    if (result != CRASTU_INPUT_OK) {
        crastu_input_hotkey_stop((uint64_t)(uintptr_t)h);
        return result;
    }
    *hotkey = (uint64_t)(uintptr_t)h;
    return CRASTU_INPUT_OK;
}

uint32_t crastu_input_hotkey_next(uint64_t hotkey, uint64_t *at_ms) {
    struct hotkey *h = hotkey_of(hotkey);
    *at_ms = 0;
    if (h == NULL) return CRASTU_INPUT_EDGE_NONE;
    uint32_t edge = crastu_input_core_next(h->core, at_ms);
    if (edge != CRASTU_INPUT_EDGE_NONE || crastu_input_core_held(h->core) == 0) return edge;
    crastu_input_core_observe(h->core, key_is_down(h) ? 1 : 0,
                              clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000);
    return crastu_input_core_next(h->core, at_ms);
}

/* Does not wait for the thread: it holds its own reference and frees the rest when it is done. */
void crastu_input_hotkey_stop(uint64_t hotkey) {
    struct hotkey *h = hotkey_of(hotkey);
    if (h == NULL) return;
    pthread_mutex_lock(&h->lock);
    h->stopping = true;
    CFRunLoopSourceSignal(h->stop_source);
    if (h->loop != NULL) CFRunLoopWakeUp(h->loop);
    pthread_mutex_unlock(&h->lock);
    release(h);
}
