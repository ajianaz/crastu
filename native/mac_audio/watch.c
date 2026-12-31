#include "watch.h"

#include <stdatomic.h>
#include <stdlib.h>

struct crastu_watch {
    _Atomic bool building, started;
    _Atomic uint64_t built;
    _Atomic uint64_t rendered; /* 0 until the unit's first callback */
};

crastu_watch *crastu_watch_create(void) { return calloc(1, sizeof(crastu_watch)); }

void crastu_watch_destroy(crastu_watch *watch) { free(watch); }

void crastu_watch_building(crastu_watch *watch) {
    atomic_store(&watch->building, true);
    atomic_store(&watch->rendered, 0);
}

void crastu_watch_built(crastu_watch *watch, uint64_t now, bool started) {
    /* The first callback can come before this, so `rendered` stays as it is. */
    atomic_store(&watch->built, now);
    atomic_store(&watch->started, started);
    atomic_store(&watch->building, false);
}

void crastu_watch_rendered(crastu_watch *watch, uint64_t now) { atomic_store(&watch->rendered, now); }

bool crastu_watch_stalled(const crastu_watch *watch, uint64_t now) {
    if (atomic_load(&watch->building)) return false;
    uint64_t rendered = atomic_load(&watch->rendered);
    uint64_t since = rendered != 0 ? rendered : atomic_load(&watch->built);
    bool first = rendered == 0 && atomic_load(&watch->started);
    uint64_t limit = first ? CRASTU_WATCH_FIRST : CRASTU_WATCH_QUIET;
    return now > since && now - since > limit;
}
