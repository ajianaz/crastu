/* The priority of a thread that reads files. What AVFoundation does for it follows. */
#include "mac_media.h"

#ifdef __APPLE__
#include <pthread/qos.h>

void crastu_media_give_way(uint32_t on) {
    pthread_set_qos_class_self_np(on ? QOS_CLASS_UTILITY : QOS_CLASS_DEFAULT, 0);
}
#else
/* A thread of Linux that has gone down may not come up again, so it stays where it is. */
void crastu_media_give_way(uint32_t on) { (void)on; }
#endif
