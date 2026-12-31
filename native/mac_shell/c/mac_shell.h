/* The flat C interface of the macOS shell shim. Blood calls it; nothing here calls Blood, and
 * nothing here logs. */
#ifndef CRASTU_MAC_SHELL_H
#define CRASTU_MAC_SHELL_H

#include <stddef.h>
#include <stdint.h>

/* Results. Blood mirrors these in keychain.blood and menu.blood. */
enum {
    CRASTU_SHELL_OK = 0,
    CRASTU_SHELL_NOT_FOUND = 1,
    CRASTU_SHELL_REFUSED = 2,
    CRASTU_SHELL_UNSUPPORTED = 3,
    CRASTU_SHELL_FAILED = 4
};

/* Row flags. A separator ignores the rest. */
enum { CRASTU_SHELL_ROW_ENABLED = 1, CRASTU_SHELL_ROW_TICKED = 2, CRASTU_SHELL_ROW_SEPARATOR = 4 };

/* menu_mac.m. All of it belongs to the main thread; from another one the calls do nothing. */

/* Shows a menu bar item without rows and listens for the app being opened again, which queues
 * `reopen_id`. Returns 0 until the NSApplication and its delegate exist: call again later. */
uint64_t crastu_shell_menu_open(uint32_t reopen_id, const uint8_t *label, size_t label_len);
/* Changes row `index`, or adds it when it is the next one. Choosing it queues `id`. */
void crastu_shell_menu_row(uint64_t menu, uint32_t index, uint32_t id, uint32_t flags,
                           const uint8_t *title, size_t title_len);
/* Takes the oldest choice, or returns 0. */
uint32_t crastu_shell_menu_next(uint64_t menu);
void crastu_shell_menu_close(uint64_t menu);

/* keychain_mac.m. Generic passwords in the user's login keychain. Any thread; every call may block
 * on a system dialog. */
int32_t crastu_shell_secret_get(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                uint8_t *out, size_t cap, uint64_t *len);
int32_t crastu_shell_secret_set(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                const uint8_t *secret, size_t secret_len);
int32_t crastu_shell_secret_delete(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len);

#endif
