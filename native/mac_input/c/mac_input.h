/* The flat C interface of the macOS input shim. Blood calls it; nothing here calls Blood.
 * Handles are opaque words made by an `_open`, `_new` or `_start` function; 0 is never a handle.
 * No function logs, and none returns text except the frontmost app and the test probe. */
#ifndef CRASTU_MAC_INPUT_H
#define CRASTU_MAC_INPUT_H

#include <stddef.h>
#include <stdint.h>

/* Results. Blood mirrors these in mac_input.blood. */
enum {
    CRASTU_INPUT_OK = 0,
    CRASTU_INPUT_NO_PERMISSION = 1,
    CRASTU_INPUT_TIMEOUT = 2,
    CRASTU_INPUT_UNSUPPORTED = 3,
    CRASTU_INPUT_FAILED = 4,
    /* clip_promise: not written, because the clipboard could not be saved in full. It is untouched. */
    CRASTU_INPUT_UNTOUCHED = 5,
    /* clip_restore: somebody else wrote to the clipboard, so theirs was kept. */
    CRASTU_INPUT_CHANGED = 6
};

/* Hold-to-talk keys, in the order of ports.HotkeyKey. */
enum {
    CRASTU_INPUT_KEY_RIGHT_OPTION = 0,
    CRASTU_INPUT_KEY_RIGHT_COMMAND = 1,
    CRASTU_INPUT_KEY_FN = 2,
    CRASTU_INPUT_KEY_F13 = 3
};

/* Event types, with the values of CGEventType. */
enum {
    CRASTU_INPUT_KEY_DOWN = 10,
    CRASTU_INPUT_KEY_UP = 11,
    CRASTU_INPUT_FLAGS_CHANGED = 12
};

/* What the filter queues: edges of the chosen key, and that another key joined the hold. */
enum {
    CRASTU_INPUT_EDGE_NONE = 0,
    CRASTU_INPUT_EDGE_DOWN = 1,
    CRASTU_INPUT_EDGE_UP = 2,
    CRASTU_INPUT_EDGE_OTHER = 3
};

/* core.c: the tap thread's filter and its queue. Plain C, thread-safe, built everywhere. */
uint64_t crastu_input_core_new(uint32_t key);
void crastu_input_core_free(uint64_t core);
void crastu_input_core_feed(uint64_t core, uint32_t type, int64_t keycode, uint64_t flags, uint64_t at_ms);
/* The tap was off for a while: `down` is the key's real state now. */
void crastu_input_core_resync(uint64_t core, uint32_t down, uint64_t at_ms);
uint32_t crastu_input_core_held(uint64_t core);
/* One reading of the key's real state during a hold. Two "up" readings in a row end the hold: the
 * tap can miss a key-up without being disabled (secure input, screen lock). */
void crastu_input_core_observe(uint64_t core, uint32_t down, uint64_t at_ms);
/* Takes the oldest edge, or returns CRASTU_INPUT_EDGE_NONE. Never waits for an event. */
uint32_t crastu_input_core_next(uint64_t core, uint64_t *at_ms);
int64_t crastu_input_core_keycode(uint64_t core);
/* Milliseconds on the monotonic clock for a CGEvent timestamp. */
uint64_t crastu_input_event_ms(uint64_t stamp, uint64_t now_ns, uint32_t numer, uint32_t denom);

/* hotkey_mac.c */
int32_t crastu_input_hotkey_start(uint32_t key, uint64_t *hotkey);
uint32_t crastu_input_hotkey_next(uint64_t hotkey, uint64_t *at_ms);
void crastu_input_hotkey_stop(uint64_t hotkey);

/* insert_mac.m. All of it belongs to the main thread. */
uint64_t crastu_input_now_ms(void);
/* Serves this thread's run loop for `ms` milliseconds. */
void crastu_input_spin(uint32_t ms);
int32_t crastu_input_secure(void);
/* The versions of macOS and of its kernel, major * 100 + minor, or 0 off macOS. A program built with an
 * older SDK can be told an older macOS, but not an older kernel. */
uint32_t crastu_input_product_version(void);
uint32_t crastu_input_kernel_version(void);
/* What the system says about posting key events, and about Accessibility. */
int32_t crastu_input_can_post(void);
int32_t crastu_input_trusted(void);
int32_t crastu_input_frontmost(int32_t *pid, uint8_t *bundle, size_t bundle_cap, uint64_t *bundle_len,
                               uint8_t *name, size_t name_cap, uint64_t *name_len);
int32_t crastu_input_activate(int32_t pid);
/* Whether the app's main thread answers right now: 1 yes, 0 no, 2 the system does not let us ask.
 * Waits at most a tenth of a second. */
int32_t crastu_input_responsive(int32_t pid);
/* The UTF-16 unit each virtual key types with Command held in the current keyboard layout, or 0. */
int32_t crastu_input_command_keys(uint16_t *typed, size_t cap);
/* Command and the virtual key `key`. */
int32_t crastu_input_post_paste(uint32_t key);
int32_t crastu_input_post_text(const uint16_t *units, size_t len);
/* scratch != 0 opens a private pasteboard for tests instead of the user's clipboard. */
uint64_t crastu_input_clip_open(uint32_t scratch);
/* Restores what is still pending, then frees. */
void crastu_input_clip_close(uint64_t clip);
/* Saves the clipboard, then promises `text` on it. */
int32_t crastu_input_clip_promise(uint64_t clip, const uint8_t *text, size_t len);
uint32_t crastu_input_clip_reads(uint64_t clip);
/* On CRASTU_INPUT_FAILED the saved clipboard is kept, so calling again tries again. */
int32_t crastu_input_clip_restore(uint64_t clip);
/* Test probe; refuses the user's clipboard. */
int32_t crastu_input_probe_fill(uint64_t clip);
uint64_t crastu_input_probe_hash(uint64_t clip);
int32_t crastu_input_probe_read(uint64_t clip, uint8_t *out, size_t cap, uint64_t *len);

/* permissions_mac.m. Permissions in the order of ports.Permission, statuses in the order of
 * ports.PermissionStatus. 3 is posting key events, for `request` and `settings` alone.
 * Only `request` may show a prompt. */
uint32_t crastu_input_permission_status(uint32_t permission);
void crastu_input_permission_request(uint32_t permission);
void crastu_input_permission_settings(uint32_t permission);

#endif
