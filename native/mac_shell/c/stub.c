/* Platforms without the macOS shim: everything links. There is no menu bar, and secrets are not
 * supported. */
#include "mac_shell.h"

uint64_t crastu_shell_menu_open(uint32_t reopen_id, const uint8_t *label, size_t label_len) {
    (void)reopen_id; (void)label; (void)label_len;
    return 0;
}

void crastu_shell_menu_row(uint64_t menu, uint32_t index, uint32_t id, uint32_t flags,
                           const uint8_t *title, size_t title_len) {
    (void)menu; (void)index; (void)id; (void)flags; (void)title; (void)title_len;
}

uint32_t crastu_shell_menu_next(uint64_t menu) {
    (void)menu;
    return 0;
}

void crastu_shell_menu_close(uint64_t menu) { (void)menu; }

int32_t crastu_shell_secret_get(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                uint8_t *out, size_t cap, uint64_t *len) {
    (void)service; (void)service_len; (void)name; (void)name_len; (void)out; (void)cap;
    *len = 0;
    return CRASTU_SHELL_UNSUPPORTED;
}

int32_t crastu_shell_secret_set(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                const uint8_t *secret, size_t secret_len) {
    (void)service; (void)service_len; (void)name; (void)name_len; (void)secret; (void)secret_len;
    return CRASTU_SHELL_UNSUPPORTED;
}

int32_t crastu_shell_secret_delete(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len) {
    (void)service; (void)service_len; (void)name; (void)name_len;
    return CRASTU_SHELL_UNSUPPORTED;
}
