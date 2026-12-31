/* The menu bar item and the "open again" Apple event. ARC only, main thread only.
 *
 * It lives next to Blood's ui package, whose mac/shell_mac.m owns the NSApplication. Relied on:
 * - Opening the first window creates NSApp, sets its delegate and calls finishLaunching, in one go
 *   on the main thread. So a delegate means that AppKit has installed its Apple event handlers, and
 *   ours is not overwritten later.
 * - Its poll passes events for windows it does not own to [NSApp sendEvent:]. That is how clicks on
 *   the item arrive.
 * - Its delegate's applicationShouldHandleReopen: queues an event that ui.app drops. Our handler
 *   takes the Apple event instead of AppKit's own and still tells the delegate. */
#include "mac_shell.h"

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

#if !__has_feature(objc_arc)
#error "menu_mac.m must be compiled with -fobjc-arc"
#endif

enum { QUEUE_CAP = 16 };

@interface CrastuShellMenu : NSObject {
    uint32_t _queue[QUEUE_CAP];
    uint32_t _head;
    uint32_t _count;
}
@property(nonatomic, strong, nullable) NSStatusItem *item;
@property(nonatomic, strong, nonnull) NSMenu *menu;
@property(nonatomic) uint32_t reopenId;
/* The observer of the dictation key, see CrastuShellMenuLink. */
@property(nonatomic, nullable) const void *link;
- (void)push:(uint32_t)event;
- (uint32_t)next;
- (void)choose:(nullable NSMenuItem *)sender;
- (void)reopen:(nullable NSAppleEventDescriptor *)event reply:(nullable NSAppleEventDescriptor *)reply;
@end

@implementation CrastuShellMenu
- (void)push:(uint32_t)event {
    if (event == 0) return;
    /* A repeat of what is still waiting adds nothing. So the queue holds each event once, has room
     * for more kinds than there are, and never drops one. */
    for (uint32_t i = 0; i < _count; i++) {
        if (_queue[(_head + i) % QUEUE_CAP] == event) return;
    }
    if (_count == QUEUE_CAP) return;
    _queue[(_head + _count) % QUEUE_CAP] = event;
    _count += 1;
}

- (uint32_t)next {
    if (_count == 0) return 0;
    uint32_t event = _queue[_head];
    _head = (_head + 1) % QUEUE_CAP;
    _count -= 1;
    return event;
}

- (void)choose:(nullable NSMenuItem *)sender {
    [self push:(uint32_t)sender.tag];
}

- (void)reopen:(nullable NSAppleEventDescriptor *)event reply:(nullable NSAppleEventDescriptor *)reply {
    (void)event;
    (void)reply;
    [self push:self.reopenId];
    id<NSApplicationDelegate> delegate = NSApp.delegate;
    if ([delegate respondsToSelector:@selector(applicationShouldHandleReopen:hasVisibleWindows:)]) {
        BOOL visible = NO;
        for (NSWindow *window in NSApp.windows) visible = visible || (window.isVisible && window.canBecomeMainWindow);
        if (![delegate applicationShouldHandleReopen:NSApp hasVisibleWindows:visible] || visible) return;
        /* A YES asks for what AppKit's own handler does: bring a minimised window back. */
        for (NSWindow *window in NSApp.windows) {
            if (window.isMiniaturized) {
                [window deminiaturize:nil];
                return;
            }
        }
    }
}
@end

/* An open menu runs a loop of its own, and the app's loop, which drains the microphone, waits. So
 * the menu closes when the dictation key moves. The event tap of native/mac_input says so with this
 * notification, posted on its own thread; neither package needs the other. */
#define DICTATION_KEY_MOVED CFSTR("dev.crastu.dictation-key-moved")

/* What the notification finds. It is never freed (one per item), because the tap's thread may be
 * using it while the menu closes. */
@interface CrastuShellMenuLink : NSObject
@property(atomic, weak, nullable) NSMenu *menu;
@end

@implementation CrastuShellMenuLink
@end

static void on_key_moved(CFNotificationCenterRef center, void *observer, CFNotificationName name,
                         const void *object, CFDictionaryRef info) {
    (void)center; (void)name; (void)object; (void)info;
    @autoreleasepool {
        CrastuShellMenuLink *link = (__bridge CrastuShellMenuLink *)observer;
        /* The main queue is served while a menu is open. Without an open menu this does nothing. */
        dispatch_async(dispatch_get_main_queue(), ^{
            [link.menu cancelTracking];
        });
    }
}

static CrastuShellMenu *_Nullable menu_of(uint64_t handle) {
    if (handle == 0 || !NSThread.isMainThread) return nil;
    return (__bridge CrastuShellMenu *)(void *)(uintptr_t)handle;
}

static NSString *_Nonnull string_of(const uint8_t *_Nullable text, size_t len) {
    if (text == NULL || len == 0) return @"";
    NSString *string = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    return string != nil ? string : @"";
}

uint64_t crastu_shell_menu_open(uint32_t reopen_id, const uint8_t *label, size_t label_len) {
    if (!NSThread.isMainThread || NSApp == nil || NSApp.delegate == nil) return 0;
    @autoreleasepool {
        NSString *text = string_of(label, label_len);
        CrastuShellMenu *menu = [[CrastuShellMenu alloc] init];
        menu.reopenId = reopen_id;
        menu.menu = [[NSMenu alloc] initWithTitle:text];
        /* The rows say themselves whether they can be chosen. */
        menu.menu.autoenablesItems = NO;

        NSStatusItem *item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        NSStatusBarButton *button = item.button;
        NSImage *image = [NSImage imageWithSystemSymbolName:@"waveform" accessibilityDescription:text];
        if (image != nil) {
            image.template = YES;
            button.image = image;
        } else {
            item.length = NSVariableStatusItemLength;
            button.title = text;
        }
        [button setAccessibilityLabel:text];
        button.toolTip = text;
        item.menu = menu.menu;
        menu.item = item;

        [NSAppleEventManager.sharedAppleEventManager setEventHandler:menu
                                                         andSelector:@selector(reopen:reply:)
                                                       forEventClass:kCoreEventClass
                                                          andEventID:kAEReopenApplication];
        CrastuShellMenuLink *link = [[CrastuShellMenuLink alloc] init];
        link.menu = menu.menu;
        menu.link = CFBridgingRetain(link);
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), menu.link, on_key_moved,
                                        DICTATION_KEY_MOVED, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        return (uint64_t)(uintptr_t)CFBridgingRetain(menu);
    }
}

void crastu_shell_menu_row(uint64_t handle, uint32_t index, uint32_t id, uint32_t flags,
                           const uint8_t *title, size_t title_len) {
    @autoreleasepool {
        CrastuShellMenu *menu = menu_of(handle);
        if (menu == nil || (NSInteger)index > menu.menu.numberOfItems) return;
        NSMenuItem *row = nil;
        if ((NSInteger)index < menu.menu.numberOfItems) {
            row = [menu.menu itemAtIndex:(NSInteger)index];
        } else {
            row = (flags & CRASTU_SHELL_ROW_SEPARATOR) != 0
                ? [NSMenuItem separatorItem]
                : [[NSMenuItem alloc] initWithTitle:@"" action:@selector(choose:) keyEquivalent:@""];
            [menu.menu addItem:row];
        }
        if (row == nil || row.isSeparatorItem) return;
        row.title = string_of(title, title_len);
        row.target = menu;
        row.tag = (NSInteger)id;
        row.enabled = (flags & CRASTU_SHELL_ROW_ENABLED) != 0;
        row.state = (flags & CRASTU_SHELL_ROW_TICKED) != 0 ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

uint32_t crastu_shell_menu_next(uint64_t handle) {
    CrastuShellMenu *menu = menu_of(handle);
    return menu != nil ? [menu next] : 0;
}

void crastu_shell_menu_close(uint64_t handle) {
    @autoreleasepool {
        if (menu_of(handle) == nil) return;
        CrastuShellMenu *menu = CFBridgingRelease((void *)(uintptr_t)handle);
        [NSAppleEventManager.sharedAppleEventManager removeEventHandlerForEventClass:kCoreEventClass
                                                                          andEventID:kAEReopenApplication];
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetLocalCenter(), menu.link, DICTATION_KEY_MOVED, NULL);
        if (menu.item != nil) [NSStatusBar.systemStatusBar removeStatusItem:menu.item];
    }
}
