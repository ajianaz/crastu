/* Platforms without the macOS shim: everything links, and says it is not supported. */
#include "mac_input.h"

int32_t crastu_input_hotkey_start(uint32_t key, uint64_t *hotkey) {
    (void)key;
    *hotkey = 0;
    return CRASTU_INPUT_UNSUPPORTED;
}

uint32_t crastu_input_hotkey_next(uint64_t hotkey, uint64_t *at_ms) {
    (void)hotkey;
    *at_ms = 0;
    return CRASTU_INPUT_EDGE_NONE;
}

void crastu_input_hotkey_stop(uint64_t hotkey) { (void)hotkey; }

uint64_t crastu_input_now_ms(void) { return 0; }
void crastu_input_spin(uint32_t ms) { (void)ms; }
int32_t crastu_input_secure(void) { return 0; }
uint32_t crastu_input_product_version(void) { return 0; }
uint32_t crastu_input_kernel_version(void) { return 0; }
int32_t crastu_input_can_post(void) { return 0; }
int32_t crastu_input_trusted(void) { return 0; }

int32_t crastu_input_frontmost(int32_t *pid, uint8_t *bundle, size_t bundle_cap, uint64_t *bundle_len,
                               uint8_t *name, size_t name_cap, uint64_t *name_len) {
    (void)bundle; (void)bundle_cap; (void)name; (void)name_cap;
    *pid = 0;
    *bundle_len = 0;
    *name_len = 0;
    return CRASTU_INPUT_UNSUPPORTED;
}

int32_t crastu_input_activate(int32_t pid) {
    (void)pid;
    return CRASTU_INPUT_UNSUPPORTED;
}

int32_t crastu_input_responsive(int32_t pid) {
    (void)pid;
    return 0;
}

int32_t crastu_input_command_keys(uint16_t *typed, size_t cap) {
    for (size_t i = 0; typed != NULL && i < cap; i++) typed[i] = 0;
    return CRASTU_INPUT_UNSUPPORTED;
}

int32_t crastu_input_post_paste(uint32_t key) {
    (void)key;
    return CRASTU_INPUT_UNSUPPORTED;
}

int32_t crastu_input_post_text(const uint16_t *units, size_t len) {
    (void)units; (void)len;
    return CRASTU_INPUT_UNSUPPORTED;
}

uint64_t crastu_input_clip_open(uint32_t scratch) {
    (void)scratch;
    return 0;
}

void crastu_input_clip_close(uint64_t clip) { (void)clip; }

int32_t crastu_input_clip_promise(uint64_t clip, const uint8_t *text, size_t len) {
    (void)clip; (void)text; (void)len;
    return CRASTU_INPUT_UNSUPPORTED;
}

uint32_t crastu_input_clip_reads(uint64_t clip) {
    (void)clip;
    return 0;
}

int32_t crastu_input_clip_restore(uint64_t clip) {
    (void)clip;
    return CRASTU_INPUT_UNSUPPORTED;
}

int32_t crastu_input_probe_fill(uint64_t clip) {
    (void)clip;
    return CRASTU_INPUT_UNSUPPORTED;
}

uint64_t crastu_input_probe_hash(uint64_t clip) {
    (void)clip;
    return 0;
}

int32_t crastu_input_probe_read(uint64_t clip, uint8_t *out, size_t cap, uint64_t *len) {
    (void)clip; (void)out; (void)cap;
    *len = 0;
    return CRASTU_INPUT_UNSUPPORTED;
}

uint32_t crastu_input_permission_status(uint32_t permission) {
    (void)permission;
    return 3; /* Unknown */
}

void crastu_input_permission_request(uint32_t permission) { (void)permission; }
void crastu_input_permission_settings(uint32_t permission) { (void)permission; }
