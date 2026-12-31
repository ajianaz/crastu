/* The three permissions dictation needs. ARC only. Only `request` may show a prompt. */
#include "mac_input.h"

#import <AVFoundation/AVFoundation.h>
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <IOKit/hidsystem/IOHIDLib.h>

#if !__has_feature(objc_arc)
#error "permissions_mac.m must be compiled with -fobjc-arc"
#endif

enum { PERMISSION_MICROPHONE = 0, PERMISSION_ACCESSIBILITY = 1, PERMISSION_INPUT_MONITORING = 2, PERMISSION_POSTING = 3 };
enum { STATUS_GRANTED = 0, STATUS_DENIED = 1, STATUS_NOT_ASKED = 2, STATUS_UNKNOWN = 3 };

static uint32_t microphone_status(void) {
    switch ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]) {
    case AVAuthorizationStatusAuthorized: return STATUS_GRANTED;
    case AVAuthorizationStatusDenied:
    case AVAuthorizationStatusRestricted: return STATUS_DENIED;
    case AVAuthorizationStatusNotDetermined: return STATUS_NOT_ASKED;
    }
    return STATUS_UNKNOWN;
}

/* The preflight only says yes or no; IOKit tells a refusal from a question never asked. */
static uint32_t input_monitoring_status(void) {
    if (CGPreflightListenEventAccess()) return STATUS_GRANTED;
    return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeUnknown ? STATUS_NOT_ASKED
                                                                                     : STATUS_DENIED;
}

uint32_t crastu_input_permission_status(uint32_t permission) {
    @autoreleasepool {
        switch (permission) {
        case PERMISSION_MICROPHONE: return microphone_status();
        /* macOS answers only yes or no here, so "never asked" reads as denied too. */
        case PERMISSION_ACCESSIBILITY: return AXIsProcessTrusted() ? STATUS_GRANTED : STATUS_DENIED;
        case PERMISSION_INPUT_MONITORING: return input_monitoring_status();
        default: return STATUS_UNKNOWN;
        }
    }
}

void crastu_input_permission_request(uint32_t permission) {
    @autoreleasepool {
        switch (permission) {
        case PERMISSION_MICROPHONE:
            /* macOS kills a process that asks without this Info.plist text. */
            if ([NSBundle.mainBundle objectForInfoDictionaryKey:@"NSMicrophoneUsageDescription"] == nil) return;
            [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
                                     completionHandler:^(BOOL granted) {
                                         (void)granted;
                                     }];
            return;
        case PERMISSION_ACCESSIBILITY: {
            NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt : @YES};
            (void)AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
            return;
        }
        case PERMISSION_INPUT_MONITORING: (void)CGRequestListenEventAccess(); return;
        case PERMISSION_POSTING: (void)CGRequestPostEventAccess(); return;
        default: return;
        }
    }
}

void crastu_input_permission_settings(uint32_t permission) {
    @autoreleasepool {
        /* The front page of Privacy & Security, for a page whose address is not known. */
        NSString *front = @"x-apple.systempreferences:com.apple.preference.security";
        NSString *pane = nil;
        switch (permission) {
        case PERMISSION_MICROPHONE: pane = @"Privacy_Microphone"; break;
        case PERMISSION_ACCESSIBILITY: pane = @"Privacy_Accessibility"; break;
        case PERMISSION_INPUT_MONITORING: pane = @"Privacy_ListenEvent"; break;
        case PERMISSION_POSTING: break;
        default: return;
        }
        NSURL *page = pane == nil ? nil : [NSURL URLWithString:[NSString stringWithFormat:@"%@?%@", front, pane]];
        if (page != nil && [NSWorkspace.sharedWorkspace openURL:page]) return;
        NSURL *url = [NSURL URLWithString:front];
        if (url != nil) [NSWorkspace.sharedWorkspace openURL:url];
    }
}
