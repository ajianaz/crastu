/* Kinds of sound, with the classifier that is part of macOS. ARC only. */
#include "mac_vision.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <SoundAnalysis/SoundAnalysis.h>
#include <string.h>

#if !__has_feature(objc_arc)
#error "sound_mac.m must be compiled with -fobjc-arc"
#endif

/* Collects the results. macOS may call it on a queue of its own, so every access is locked. */
@interface CrastuSoundResults : NSObject <SNResultsObserving>
@property(nonatomic, readonly) dispatch_semaphore_t ended;
- (instancetype)initWithCapacity:(size_t)capacity;
/* The number of windows written, or a failure. */
- (int64_t)writeTo:(float *)windows;
@end

@implementation CrastuSoundResults {
    NSMutableData *_windows;
    size_t _capacity;
    BOOL _failed;
}

- (instancetype)initWithCapacity:(size_t)capacity {
    if ((self = [super init])) {
        _windows = [NSMutableData data];
        _capacity = capacity;
        _ended = dispatch_semaphore_create(0);
    }
    return self;
}

- (void)request:(id<SNRequest>)request didProduceResult:(id<SNResult>)result {
    (void)request;
    if (![(NSObject *)result isKindOfClass:[SNClassificationResult class]]) return;
    SNClassificationResult *sound = (SNClassificationResult *)result;
    /* The classifier knows 303 sounds, and these names are in its `knownClassifications` on macOS 27. */
    static NSString *const groups[5][6] = {
        {@"speech", @"whispering", @"shout", nil},
        {@"music", @"singing", nil},
        {@"laughter", @"giggling", @"belly_laugh", @"chuckle_chortle", @"baby_laughter", nil},
        {@"applause", @"clapping", @"cheering", nil},
        {@"silence", nil},
    };
    float window[CRASTU_SENSE_WINDOW] = {0};
    window[0] = (float)CMTimeGetSeconds(sound.timeRange.start);
    window[1] = (float)CMTimeGetSeconds(CMTimeRangeGetEnd(sound.timeRange));
    for (int g = 0; g < 5; g++) {
        for (int i = 0; i < 6 && groups[g][i] != nil; i++) {
            /* nil, and so 0, for a name that this version of the classifier does not have. */
            float sure = (float)[sound classificationForIdentifier:groups[g][i]].confidence;
            if (sure > window[2 + g]) window[2 + g] = sure;
        }
    }
    @synchronized(self) {
        if (_windows.length / sizeof window < _capacity) [_windows appendBytes:window length:sizeof window];
    }
}

- (void)request:(id<SNRequest>)request didFailWithError:(NSError *)error {
    (void)request;
    (void)error;
    @synchronized(self) {
        _failed = YES;
    }
    dispatch_semaphore_signal(_ended);
}

- (void)requestDidComplete:(id<SNRequest>)request {
    (void)request;
    dispatch_semaphore_signal(_ended);
}

- (int64_t)writeTo:(float *)windows {
    @synchronized(self) {
        if (_failed) return CRASTU_SENSE_FAILED;
        if (_windows.length > 0) memcpy(windows, _windows.bytes, _windows.length);
        return (int64_t)(_windows.length / (sizeof(float) * CRASTU_SENSE_WINDOW));
    }
}
@end

static int64_t classify(const float *samples, size_t count, uint32_t rate, float *windows, size_t windows_cap) {
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:1];
    NSError *error = nil;
    SNClassifySoundRequest *request =
        [[SNClassifySoundRequest alloc] initWithClassifierIdentifier:SNClassifierIdentifierVersion1 error:&error];
    if (format == nil || request == nil) return CRASTU_SENSE_FAILED;
    /* It takes 0.5 to 15 seconds, and Apple advises one second or more (WWDC21, session 10036). */
    request.windowDuration = CMTimeMakeWithSeconds(1.0, 48000);
    request.overlapFactor = 0.5;

    CrastuSoundResults *results = [[CrastuSoundResults alloc] initWithCapacity:windows_cap / CRASTU_SENSE_WINDOW];
    SNAudioStreamAnalyzer *analyzer = [[SNAudioStreamAnalyzer alloc] initWithFormat:format];
    if (![analyzer addRequest:request withObserver:results error:&error]) return CRASTU_SENSE_FAILED;
    /* Ten seconds at a time, each in its own buffer, because the analyzer may still read the last one. */
    AVAudioFrameCount chunk = rate * 10;
    for (size_t at = 0; at < count;) {
        AVAudioFrameCount n = count - at < chunk ? (AVAudioFrameCount)(count - at) : chunk;
        AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:n];
        if (buffer == nil) return CRASTU_SENSE_FAILED;
        memcpy(buffer.floatChannelData[0], samples + at, n * sizeof(float));
        buffer.frameLength = n;
        [analyzer analyzeAudioBuffer:buffer atAudioFramePosition:(AVAudioFramePosition)at];
        at += n;
    }
    [analyzer completeAnalysis];
    /* The documentation does not promise that the last results are in by now. */
    long late = dispatch_semaphore_wait(results.ended, dispatch_time(DISPATCH_TIME_NOW, 60 * (int64_t)NSEC_PER_SEC));
    [analyzer removeAllRequests];
    return late ? CRASTU_SENSE_FAILED : [results writeTo:windows];
}

int64_t crastu_sense_sounds(const float *samples, size_t count, uint32_t rate, float *windows, size_t windows_cap) {
    if (samples == NULL || count == 0 || rate < 8000 || rate > 192000) return CRASTU_SENSE_BAD_INPUT;
    @autoreleasepool {
        @try {
            return classify(samples, count, rate, windows, windows_cap);
        } @catch (NSException *exception) {
            (void)exception;
            return CRASTU_SENSE_FAILED;
        }
    }
}
