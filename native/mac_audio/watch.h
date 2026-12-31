/* Decides when an output unit is dead and has to be replaced. Times are nanoseconds of any clock
 * that only grows, handed in by the caller, so every case is tested without a device. */
#ifndef CRASTU_WATCH_H
#define CRASTU_WATCH_H

#include <stdbool.h>
#include <stdint.h>

typedef struct crastu_watch crastu_watch;

/* How long a unit may stay away after it was heard from, or after no unit could be built. */
#define CRASTU_WATCH_QUIET 500000000u
/* How long a new unit may take until its first callback. Wireless devices need a second or more. */
#define CRASTU_WATCH_FIRST 5000000000u

/* NULL when out of memory. */
crastu_watch *crastu_watch_create(void);
void crastu_watch_destroy(crastu_watch *watch);

/* Control thread: a unit is being built from now on, and until crastu_watch_built is called. The old
 * unit has to be gone, because its callbacks would count for the new one. */
void crastu_watch_building(crastu_watch *watch);
/* Control thread: that is over; `started` says whether there is a unit now. */
void crastu_watch_built(crastu_watch *watch, uint64_t now, bool started);
/* Audio thread: the unit asked for sound. */
void crastu_watch_rendered(crastu_watch *watch, uint64_t now);

/* Any thread: whether it is time for a new unit. Never while one is being built. */
bool crastu_watch_stalled(const crastu_watch *watch, uint64_t now);

#endif
