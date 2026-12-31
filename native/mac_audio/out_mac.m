// The macOS output. Compiled with ARC.
//
// The default output unit: it follows the user's default device by itself and converts the sample
// rate, so the shim only has to notice when it stopped. Two things do that: a listener for the
// default device, and `write`, which asks the watch whether the audio thread still comes by.
// Either builds a new unit; the queue stays, so playing goes on with the frame that was next.
//
// Threads: every Core Audio control call runs on one private serial queue, and callers wait for it
// with a time limit, so a stuck audio server cannot hang the app. The audio thread only reads the
// queue.

#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <time.h>

#include "out.h"
#include "queue.h"
#include "watch.h"

static const uint32_t kMinRate = 8000, kMaxRate = 192000;
static const int64_t kStartLimit = 5 * (int64_t)NSEC_PER_SEC;
static const int64_t kStopLimit = 2 * (int64_t)NSEC_PER_SEC;
static const int kFadeWaits = 50; // of a millisecond

static const AudioObjectPropertyAddress kDefaultOutput = {
    kAudioHardwarePropertyDefaultOutputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain,
};

static uint64_t now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static UInt32 deviceNumber(AudioObjectID device, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress address = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 value = 0, size = sizeof value;
    OSStatus status = AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &value);
    return status == noErr && size == sizeof value ? value : 0;
}

// A start whose caller may give up. Whoever moves `claimed` first decides the outcome.
@interface CrastuOutStart : NSObject {
@public
    _Atomic bool claimed;
    int32_t result;
    OSStatus status;
    dispatch_semaphore_t done;
}
@end
@implementation CrastuOutStart
@end

@interface CrastuOut : NSObject {
@public
    dispatch_queue_t control;
    crastu_queue *frames;   // the producer side belongs to the caller of write()
    crastu_watch *watch;
    _Atomic uint32_t delay; // from the unit to the ear, in frames at the caller's rate
    _Atomic bool wanted;    // between a start that worked and stop
    _Atomic bool asked;     // `write` has queued a check that has not run yet
@private // used only on `control`
    AudioUnit unit;
    uint32_t rate;
    AudioObjectPropertyListenerBlock listener;
}
@end

static OSStatus renderOutput(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                             UInt32 bus, UInt32 frames, AudioBufferList *list) {
    (void)flags;
    (void)time;
    (void)bus;
    (void)frames;
    // Unretained: the unit is disposed of before the object goes away.
    __unsafe_unretained CrastuOut *out = (__bridge CrastuOut *)refCon;
    crastu_watch_rendered(out->watch, now());
    crastu_queue_read(out->frames, list->mBuffers[0].mData, list->mBuffers[0].mDataByteSize / sizeof(float));
    return noErr;
}

@implementation CrastuOut

- (instancetype)init {
    self = [super init];
    if (self == nil) return nil;
    frames = crastu_queue_create(kMaxRate);
    watch = crastu_watch_create();
    if (frames == NULL || watch == NULL) return nil;
    dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_autorelease_frequency(
        DISPATCH_QUEUE_SERIAL, DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM);
    attributes = dispatch_queue_attr_make_with_qos_class(attributes, QOS_CLASS_USER_INITIATED, 0);
    control = dispatch_queue_create("crastu.out", attributes);
    __weak CrastuOut *weakSelf = self;
    listener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        (void)count;
        (void)addresses;
        [weakSelf rebuild];
    };
    (void)AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &kDefaultOutput, control, listener);
    return self;
}

- (void)dealloc {
    crastu_queue_destroy(frames);
    crastu_watch_destroy(watch);
}

- (void)close {
    [self discardUnit];
    (void)AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject, &kDefaultOutput, control, listener);
}

// Replaces the unit by one on the default device; it plays what `frames` holds.
- (int32_t)buildUnit:(OSStatus *)status {
    [self discardUnit];
    crastu_watch_building(watch); // after the old unit's last callback, which would count for the new one
    int32_t result = [self startNewUnit:status];
    crastu_watch_built(watch, now(), result == CRASTU_OUT_STARTED);
    return result;
}

- (int32_t)startNewUnit:(OSStatus *)status {
    *status = noErr;
    AudioObjectID device = kAudioObjectUnknown;
    UInt32 size = sizeof device;
    *status = AudioObjectGetPropertyData(kAudioObjectSystemObject, &kDefaultOutput, 0, NULL, &size, &device);
    if (*status != noErr || device == kAudioObjectUnknown) return CRASTU_OUT_NO_DEVICE;

    AudioComponentDescription description = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_DefaultOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
    };
    AudioComponent component = AudioComponentFindNext(NULL, &description);
    if (component == NULL) return CRASTU_OUT_DEVICE_ERROR;
    *status = AudioComponentInstanceNew(component, &unit);
    if (*status != noErr) {
        unit = NULL;
        return CRASTU_OUT_DEVICE_ERROR;
    }
    AudioStreamBasicDescription format = {
        .mSampleRate = rate,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 2 * sizeof(float),
        .mFramesPerPacket = 1,
        .mBytesPerFrame = 2 * sizeof(float),
        .mChannelsPerFrame = 2,
        .mBitsPerChannel = 32,
    };
    AURenderCallbackStruct callback = {.inputProc = renderOutput, .inputProcRefCon = (__bridge void *)self};
    *status = AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof format);
    if (*status == noErr) {
        *status = AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                                       &callback, sizeof callback);
    }
    if (*status == noErr) *status = AudioUnitInitialize(unit);
    if (*status == noErr) {
        [self measureDelayOf:device];
        crastu_queue_fade_in(frames); // no unit is running, so nobody else reads
        *status = AudioOutputUnitStart(unit);
    }
    if (*status == noErr) return CRASTU_OUT_STARTED;
    [self discardUnit];
    return CRASTU_OUT_DEVICE_ERROR;
}

// What the device says of itself. Good enough to keep a picture in step, not to the frame.
- (void)measureDelayOf:(AudioObjectID)device {
    const AudioObjectPropertyScope side = kAudioObjectPropertyScopeOutput;
    double deviceFrames = (double)deviceNumber(device, kAudioDevicePropertyLatency, side)
        + deviceNumber(device, kAudioDevicePropertySafetyOffset, side)
        + deviceNumber(device, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal);
    AudioStreamBasicDescription hardware = {0};
    UInt32 size = sizeof hardware;
    OSStatus status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &hardware, &size);
    double seconds = status == noErr && hardware.mSampleRate >= 1.0 ? deviceFrames / hardware.mSampleRate : 0.0;
    atomic_store(&delay, seconds < 2.0 ? (uint32_t)(seconds * rate) : 0);
}

- (void)discardUnit {
    if (unit == NULL) return;
    // Stop returns after the last callback.
    (void)AudioOutputUnitStop(unit);
    (void)AudioUnitUninitialize(unit);
    (void)AudioComponentInstanceDispose(unit);
    unit = NULL;
}

- (void)start:(CrastuOutStart *)request rate:(uint32_t)newRate {
    atomic_store(&wanted, false);
    [self discardUnit];
    if (atomic_load(&request->claimed)) return; // the caller has given up
    // The caller is also the producer and waits, so neither side of the queue is in use.
    crastu_queue_reset(frames, newRate);
    rate = newRate;
    int32_t result = [self buildUnit:&request->status];
    if (atomic_exchange(&request->claimed, true)) {
        [self discardUnit];
        return;
    }
    request->result = result;
    atomic_store(&wanted, result == CRASTU_OUT_STARTED);
    dispatch_semaphore_signal(request->done);
}

- (void)stop {
    if (!atomic_exchange(&wanted, false)) return;
    // A callback comes about every 10 ms. A dead unit never fades, hence the limit.
    for (int i = 0; i < kFadeWaits && !crastu_queue_ended(frames); i++) {
        [NSThread sleepForTimeInterval:0.001];
    }
    [self discardUnit];
}

// Goes on with the device that is the default now. Without one, `write` asks again later.
- (void)rebuild {
    if (!atomic_load(&wanted)) return;
    OSStatus ignored = noErr;
    (void)[self buildUnit:&ignored];
}

// Asks the watch again: a device change may have brought a new unit since `write` asked.
- (void)check {
    atomic_store(&asked, false);
    if (crastu_watch_stalled(watch, now())) [self rebuild];
}

@end

static CrastuOut *object(const crastu_out *out) { return (__bridge CrastuOut *)(void *)out; }

crastu_out *crastu_out_create(void) {
    @autoreleasepool {
        CrastuOut *out = [[CrastuOut alloc] init];
        return out == nil ? NULL : (crastu_out *)CFBridgingRetain(out);
    }
}

void crastu_out_destroy(crastu_out *handle) {
    if (handle == NULL) return;
    @autoreleasepool {
        CrastuOut *out = CFBridgingRelease(handle);
        atomic_store(&out->wanted, false);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(out->control, ^{
            [out close];
            dispatch_semaphore_signal(done);
        });
        // Past the limit the block still holds the object, which then goes away with it.
        (void)dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, kStopLimit));
    }
}

int32_t crastu_out_start(crastu_out *handle, uint32_t rate, int32_t *os_status) {
    *os_status = 0;
    if (rate < kMinRate || rate > kMaxRate) return CRASTU_OUT_BAD_RATE;
    @autoreleasepool {
        CrastuOut *out = object(handle);
        CrastuOutStart *request = [[CrastuOutStart alloc] init];
        request->done = dispatch_semaphore_create(0);
        dispatch_async(out->control, ^{
            [out start:request rate:rate];
        });
        if (dispatch_semaphore_wait(request->done, dispatch_time(DISPATCH_TIME_NOW, kStartLimit)) != 0) {
            if (!atomic_exchange(&request->claimed, true)) return CRASTU_OUT_TIMED_OUT;
            (void)dispatch_semaphore_wait(request->done, DISPATCH_TIME_FOREVER);
        }
        *os_status = request->status;
        return request->result;
    }
}

size_t crastu_out_write(crastu_out *handle, const float *samples, size_t count) {
    @autoreleasepool {
        CrastuOut *out = object(handle);
        if (!atomic_load(&out->wanted)) return 0;
        if (crastu_watch_stalled(out->watch, now()) && !atomic_exchange(&out->asked, true)) {
            dispatch_async(out->control, ^{
                [out check];
            });
        }
        return crastu_queue_write(out->frames, samples, count);
    }
}

void crastu_out_stop(crastu_out *handle) {
    @autoreleasepool {
        CrastuOut *out = object(handle);
        crastu_queue_end(out->frames); // silent soon, even when the control queue is stuck
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(out->control, ^{
            [out stop];
            dispatch_semaphore_signal(done);
        });
        (void)dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, kStopLimit));
    }
}

uint64_t crastu_out_position(const crastu_out *handle) {
    @autoreleasepool {
        CrastuOut *out = object(handle);
        uint64_t taken = crastu_queue_taken(out->frames);
        uint32_t delay = atomic_load(&out->delay);
        return taken > delay ? taken - delay : 0;
    }
}

uint64_t crastu_out_underruns(const crastu_out *handle) {
    @autoreleasepool {
        return crastu_queue_underruns(object(handle)->frames);
    }
}
