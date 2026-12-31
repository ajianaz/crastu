/* System calls for text insertion: focused app, synthetic keys and the clipboard. ARC only.
 * The order of the steps, the timeouts and the fallback are decided in Blood (insert.blood). */
#include "mac_input.h"
#include "own_events.h"

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#if !__has_feature(objc_arc)
#error "insert_mac.m must be compiled with -fobjc-arc"
#endif

static const NSUInteger kMaxTextBytes = 16u * 1024u * 1024u;

/* Time and run loop */

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

uint64_t crastu_input_now_ms(void) { return now_ns() / 1000000; }

void crastu_input_spin(uint32_t ms) {
    const uint64_t deadline = now_ns() + (uint64_t)ms * 1000000;
    for (uint64_t now = now_ns(); now < deadline; now = now_ns()) {
        @autoreleasepool {
            double left = (double)(deadline - now) / 1e9;
            CFRunLoopRunResult result = CFRunLoopRunInMode(kCFRunLoopDefaultMode, left < 0.01 ? left : 0.01, true);
            /* A loop without sources returns at once; do not burn the time. */
            if (result == kCFRunLoopRunFinished) usleep(1000);
        }
    }
}

/* Focus and synthetic keys */

int32_t crastu_input_secure(void) { return IsSecureEventInputEnabled() ? 1 : 0; }

/* "27.3.1" as 2703, or 0. */
static uint32_t version_of(const char *name) {
    char text[64] = {0};
    size_t size = sizeof text - 1;
    if (sysctlbyname(name, text, &size, NULL, 0) != 0) return 0;
    char *rest = text;
    unsigned long major = strtoul(text, &rest, 10);
    unsigned long minor = *rest == '.' ? strtoul(rest + 1, NULL, 10) : 0;
    return major < 10000 && minor < 100 ? (uint32_t)(major * 100 + minor) : 0;
}

uint32_t crastu_input_product_version(void) { return version_of("kern.osproductversion"); }
uint32_t crastu_input_kernel_version(void) { return version_of("kern.osrelease"); }

int32_t crastu_input_can_post(void) { return CGPreflightPostEventAccess() ? 1 : 0; }

int32_t crastu_input_trusted(void) { return AXIsProcessTrusted() ? 1 : 0; }

/* Copies whole characters only, so a cut name is still valid UTF-8. */
static uint64_t copy_utf8(NSString *_Nullable text, uint8_t *out, size_t cap) {
    if (text == nil || out == NULL || cap == 0) return 0;
    NSUInteger used = 0;
    [text getBytes:out
             maxLength:cap
            usedLength:&used
              encoding:NSUTF8StringEncoding
               options:0
                 range:NSMakeRange(0, text.length)
        remainingRange:NULL];
    return used;
}

int32_t crastu_input_frontmost(int32_t *pid, uint8_t *bundle, size_t bundle_cap, uint64_t *bundle_len,
                               uint8_t *name, size_t name_cap, uint64_t *name_len) {
    *pid = 0;
    *bundle_len = 0;
    *name_len = 0;
    @autoreleasepool {
        NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
        if (app == nil) return CRASTU_INPUT_FAILED;
        *pid = app.processIdentifier;
        *bundle_len = copy_utf8(app.bundleIdentifier, bundle, bundle_cap);
        *name_len = copy_utf8(app.localizedName, name, name_cap);
        return CRASTU_INPUT_OK;
    }
}

int32_t crastu_input_activate(int32_t pid) {
    @autoreleasepool {
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        if (app == nil || app.terminated) return CRASTU_INPUT_FAILED;
        [app activateWithOptions:0];
        /* macOS 14 and later may ignore that request from an app that is not active itself. The
         * Accessibility route does not depend on it. */
        AXUIElementRef element = AXUIElementCreateApplication(pid);
        if (element != NULL) {
            AXUIElementSetMessagingTimeout(element, 0.25f);
            AXUIElementSetAttributeValue(element, kAXFrontmostAttribute, kCFBooleanTrue);
            CFRelease(element);
        }
        return CRASTU_INPUT_OK;
    }
}

int32_t crastu_input_responsive(int32_t pid) {
    AXUIElementRef element = AXUIElementCreateApplication(pid);
    if (element == NULL) return 0;
    AXUIElementSetMessagingTimeout(element, 0.1f);
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute, &value);
    if (value != NULL) CFRelease(value);
    CFRelease(element);
    /* Only what the app itself can have said counts; a timeout is kAXErrorCannotComplete. */
    if (error == kAXErrorAPIDisabled) return 2;
    return error == kAXErrorSuccess || error == kAXErrorNoValue || error == kAXErrorAttributeUnsupported ? 1 : 0;
}

/* Makes both halves of a key press before posting either, so a failure cannot leave a key down.
 * The flags are set in full: a modifier the user still holds must not change the press. */
static int32_t post_press(CGKeyCode code, CGEventFlags flags, const uint16_t *units, size_t len) {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    /* The default holds back the user's own keys for a moment after a synthetic one. */
    if (source != NULL) CGEventSourceSetLocalEventsSuppressionInterval(source, 0.0);
    CGEventRef press[2] = {
        CGEventCreateKeyboardEvent(source, code, true),
        CGEventCreateKeyboardEvent(source, code, false),
    };
    bool ready = press[0] != NULL && press[1] != NULL;
    for (int i = 0; ready && i < 2; i++) {
        CGEventSetFlags(press[i], flags);
        CGEventSetIntegerValueField(press[i], kCGEventSourceUserData, CRASTU_INPUT_OWN_EVENT);
        if (units != NULL) CGEventKeyboardSetUnicodeString(press[i], (UniCharCount)len, units);
    }
    for (int i = 0; ready && i < 2; i++) CGEventPost(kCGHIDEventTap, press[i]);
    for (int i = 0; i < 2; i++) {
        if (press[i] != NULL) CFRelease(press[i]);
    }
    if (source != NULL) CFRelease(source);
    return ready ? CRASTU_INPUT_OK : CRASTU_INPUT_FAILED;
}

int32_t crastu_input_command_keys(uint16_t *typed, size_t cap) {
    if (typed == NULL) return CRASTU_INPUT_FAILED;
    for (size_t i = 0; i < cap; i++) typed[i] = 0;
    /* The Text Input Sources API works on the main thread only, and ends the process elsewhere. */
    if (pthread_main_np() == 0) return CRASTU_INPUT_FAILED;
    TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
    CFDataRef data = source != NULL ? TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : NULL;
    if (data == NULL) {
        if (source != NULL) CFRelease(source);
        source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
        data = source != NULL ? TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : NULL;
    }
    if (data != NULL) {
        const UCKeyboardLayout *layout = (const UCKeyboardLayout *)(const void *)CFDataGetBytePtr(data);
        for (size_t code = 0; code < cap && code < 128; code++) {
            UInt32 dead = 0;
            UniChar out[4] = {0};
            UniCharCount len = 0;
            OSStatus status = UCKeyTranslate(layout, (UInt16)code, kUCKeyActionDown, (cmdKey >> 8) & 0xFF, LMGetKbdType(),
                                             kUCKeyTranslateNoDeadKeysMask, &dead, 4, &len, out);
            if (status == noErr && len == 1) typed[code] = out[0];
        }
    }
    if (source != NULL) CFRelease(source);
    return data != NULL ? CRASTU_INPUT_OK : CRASTU_INPUT_FAILED;
}

int32_t crastu_input_post_paste(uint32_t key) {
    if (key > 127) return CRASTU_INPUT_FAILED;
    return post_press((CGKeyCode)key, kCGEventFlagMaskCommand, NULL, 0);
}

int32_t crastu_input_post_text(const uint16_t *units, size_t len) {
    if (units == NULL || len == 0) return CRASTU_INPUT_FAILED;
    return post_press(0, (CGEventFlags)0, units, len);
}

/* Clipboard */

/* Hands the text over when somebody asks for it, which is how the paste is observed. */
@interface CrastuInputProvider : NSObject <NSPasteboardItemDataProvider>
@property(nonatomic, copy, nonnull) NSString *text;
@property(atomic) uint32_t reads;
@end

@implementation CrastuInputProvider
- (void)pasteboard:(nullable NSPasteboard *)pasteboard
                  item:(nonnull NSPasteboardItem *)item
    provideDataForType:(nonnull NSPasteboardType)type {
    (void)pasteboard;
    [item setString:self.text forType:type];
    self.reads += 1;
}
@end

@interface CrastuInputClip : NSObject
@property(nonatomic, strong, nonnull) NSPasteboard *board;
@property(nonatomic) BOOL scratch;
/* Copies of the user's items while our text is on the clipboard, otherwise nil. */
@property(nonatomic, strong, nullable) NSArray<NSPasteboardItem *> *saved;
/* The pasteboard item points at the provider, so this keeps it until the clipboard is back. */
@property(nonatomic, strong, nullable) CrastuInputProvider *provider;
/* The change count of our own last write. */
@property(nonatomic) NSInteger ours;
@end

@implementation CrastuInputClip
@end

static CrastuInputClip *_Nullable clip_of(uint64_t handle) {
    return (__bridge CrastuInputClip *)(void *)(uintptr_t)handle;
}

uint64_t crastu_input_clip_open(uint32_t scratch) {
    @autoreleasepool {
        NSPasteboard *board = scratch != 0 ? [NSPasteboard pasteboardWithUniqueName] : NSPasteboard.generalPasteboard;
        if (board == nil) return 0;
        CrastuInputClip *clip = [[CrastuInputClip alloc] init];
        clip.board = board;
        clip.scratch = scratch != 0;
        return (uint64_t)(uintptr_t)CFBridgingRetain(clip);
    }
}

void crastu_input_clip_close(uint64_t handle) {
    if (handle == 0) return;
    @autoreleasepool {
        crastu_input_clip_restore(handle);
        CrastuInputClip *clip = CFBridgingRelease((void *)(uintptr_t)handle);
        if (clip.scratch) [clip.board releaseGlobally];
    }
}

/* Copies of every item with every type, or nil when any of it cannot be read. */
static NSArray<NSPasteboardItem *> *_Nullable copy_items(NSArray<NSPasteboardItem *> *_Nullable items) {
    if (items == nil) return nil;
    NSMutableArray<NSPasteboardItem *> *copies = [NSMutableArray arrayWithCapacity:items.count];
    for (NSPasteboardItem *item in items) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data == nil || ![copy setData:data forType:type]) return nil;
        }
        [copies addObject:copy];
    }
    return copies;
}

int32_t crastu_input_clip_promise(uint64_t handle, const uint8_t *text, size_t len) {
    @autoreleasepool {
        CrastuInputClip *clip = clip_of(handle);
        /* An earlier restore failed: the user's clipboard comes first. */
        if (clip.saved != nil) crastu_input_clip_restore(handle);
        if (clip == nil || clip.saved != nil || text == NULL || len == 0 || len > kMaxTextBytes) {
            return CRASTU_INPUT_UNTOUCHED;
        }
        NSString *string = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
        if (string == nil) return CRASTU_INPUT_UNTOUCHED;
        NSInteger before = clip.board.changeCount;
        NSArray<NSPasteboardItem *> *saved = copy_items(clip.board.pasteboardItems);
        if (saved == nil || clip.board.changeCount != before) return CRASTU_INPUT_UNTOUCHED;

        CrastuInputProvider *provider = [[CrastuInputProvider alloc] init];
        provider.text = string;
        NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
        if (![item setDataProvider:provider forTypes:@[ NSPasteboardTypeString ]]) return CRASTU_INPUT_UNTOUCHED;
        /* Asks clipboard managers not to keep the text (nspasteboard.org). */
        [item setData:[NSData data] forType:@"org.nspasteboard.TransientType"];
        [item setData:[NSData data] forType:@"org.nspasteboard.AutoGeneratedType"];

        clip.provider = provider;
        clip.saved = saved;
        /* Clears, and keeps the text off the user's other devices. From here on every way out has
         * to go through clip_restore or clip_close. */
        clip.ours = [clip.board prepareForNewContentsWithOptions:NSPasteboardContentsCurrentHostOnly];
        BOOL wrote = [clip.board writeObjects:@[ item ]];
        clip.ours = clip.board.changeCount;
        return wrote ? CRASTU_INPUT_OK : CRASTU_INPUT_FAILED;
    }
}

uint32_t crastu_input_clip_reads(uint64_t handle) {
    @autoreleasepool {
        return clip_of(handle).provider.reads;
    }
}

int32_t crastu_input_clip_restore(uint64_t handle) {
    @autoreleasepool {
        CrastuInputClip *clip = clip_of(handle);
        NSArray<NSPasteboardItem *> *saved = clip.saved;
        if (saved == nil) return CRASTU_INPUT_FAILED;
        if (clip.board.changeCount != clip.ours) {
            clip.saved = nil;
            clip.provider = nil;
            return CRASTU_INPUT_CHANGED;
        }
        /* An item can be written only once, so copies go out and the saved ones stay for a retry. */
        NSArray<NSPasteboardItem *> *copies = copy_items(saved);
        if (copies == nil) return CRASTU_INPUT_FAILED;
        clip.ours = [clip.board clearContents];
        BOOL wrote = copies.count == 0 || [clip.board writeObjects:copies];
        clip.provider = nil;
        if (!wrote) {
            clip.ours = clip.board.changeCount;
            return CRASTU_INPUT_FAILED;
        }
        clip.saved = nil;
        return CRASTU_INPUT_OK;
    }
}

/* Test probe, on a private pasteboard only */

int32_t crastu_input_probe_fill(uint64_t handle) {
    @autoreleasepool {
        CrastuInputClip *clip = clip_of(handle);
        if (clip == nil || !clip.scratch) return CRASTU_INPUT_FAILED;
        NSMutableData *blob = [NSMutableData dataWithLength:4096];
        uint8_t *bytes = blob.mutableBytes;
        for (uint32_t i = 0; i < 4096; i++) bytes[i] = (uint8_t)((i * 31) ^ (i >> 3));
        NSPasteboardItem *first = [[NSPasteboardItem alloc] init];
        NSPasteboardItem *second = [[NSPasteboardItem alloc] init];
        BOOL ok = [first setString:@"first item" forType:NSPasteboardTypeString];
        ok = [first setString:@"{\\rtf1\\ansi first}" forType:NSPasteboardTypeRTF] && ok;
        ok = [first setData:blob forType:@"dev.crastu.probe.blob"] && ok;
        ok = [second setString:@"second item" forType:NSPasteboardTypeString] && ok;
        [clip.board clearContents];
        return [clip.board writeObjects:@[ first, second ]] && ok ? CRASTU_INPUT_OK : CRASTU_INPUT_FAILED;
    }
}

static uint64_t hash_bytes(uint64_t hash, const void *bytes, size_t len) {
    const uint8_t *p = bytes;
    for (size_t i = 0; i < len; i++) hash = (hash ^ p[i]) * UINT64_C(0x100000001b3);
    /* The length ends the field, so that moving a byte between fields changes the hash. */
    return (hash ^ len) * UINT64_C(0x100000001b3);
}

uint64_t crastu_input_probe_hash(uint64_t handle) {
    @autoreleasepool {
        CrastuInputClip *clip = clip_of(handle);
        if (clip == nil || !clip.scratch) return 0;
        uint64_t hash = UINT64_C(0xcbf29ce484222325);
        for (NSPasteboardItem *item in clip.board.pasteboardItems) {
            for (NSPasteboardType type in item.types) {
                NSData *name = [type dataUsingEncoding:NSUTF8StringEncoding];
                NSData *data = [item dataForType:type];
                hash = hash_bytes(hash, name.bytes, name.length);
                hash = hash_bytes(hash, data.bytes, data.length);
            }
            hash = hash_bytes(hash, "|", 1);
        }
        return hash;
    }
}

int32_t crastu_input_probe_read(uint64_t handle, uint8_t *out, size_t cap, uint64_t *len) {
    *len = 0;
    @autoreleasepool {
        CrastuInputClip *clip = clip_of(handle);
        if (clip == nil || !clip.scratch) return CRASTU_INPUT_FAILED;
        *len = copy_utf8([clip.board stringForType:NSPasteboardTypeString], out, cap);
        return CRASTU_INPUT_OK;
    }
}
