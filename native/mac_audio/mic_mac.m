// The macOS microphone. Compiled with ARC.
//
// AUHAL (the HAL output unit with its input side on) and not AVAudioEngine: it can wait
// initialised, so start() only has to start the device; it delivers the device's own buffers
// (about 10 ms, a tap gives about 100 ms); and it answers a device change with an error code where
// an engine tap throws an Objective-C exception on a stale format.
//
// Threads: every Core Audio control call runs on one private serial queue, and callers wait for it
// with a time limit, so a stuck audio server cannot hang the app. The audio thread only renders
// into a buffer that exists already and pushes into the ring.

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <stdlib.h>

#include "mic.h"
#include "ring.h"

// 10 seconds at 48 kHz; the ring rounds up to 2^19 samples, 10.9 seconds.
static const uint32_t kRingSamples = 480000;
static const UInt32 kMaxChannels = 64;
static const UInt32 kFramesPerSlice = 8192;
static const int64_t kStartLimit = 5 * (int64_t)NSEC_PER_SEC;
static const int64_t kStopLimit = 2 * (int64_t)NSEC_PER_SEC;
static const int64_t kRetryDelay = 100 * (int64_t)NSEC_PER_MSEC;
static const int kMaxRetries = 20;    // in a row, so two seconds without a usable device
static const int kMaxRecoveries = 12; // in one capture; stays below CRASTU_RING_MARKS

static const AudioObjectPropertyAddress kDefaultInput = {
    kAudioHardwarePropertyDefaultInputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain,
};

// What makes a prepared unit stale.
static const AudioObjectPropertyAddress kDeviceChanges[] = {
    {kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain},
    {kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain},
    {kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain},
};
enum { kDeviceChangeCount = sizeof kDeviceChanges / sizeof kDeviceChanges[0] };

// One initialised unit on one device. The audio thread reads it; it is freed after the unit.
typedef struct {
    AudioUnit unit;
    AudioObjectID device;
    Float64 nominalRate;
    uint32_t rate;
    UInt32 channels;
    UInt32 maxFrames;
    float *scratch;
    crastu_ring *ring;
    _Atomic bool capturing; // frames go to the ring
    _Atomic bool *renderFailed;
    _Atomic bool *muted;
} Capture;

static OSStatus captureInput(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                             UInt32 bus, UInt32 frames, AudioBufferList *unused) {
    (void)bus;
    (void)unused;
    Capture *capture = refCon;
    bool capturing = atomic_load_explicit(&capture->capturing, memory_order_acquire) && !atomic_load(capture->muted);
    if (frames > capture->maxFrames) {
        if (capturing) crastu_ring_add_dropped(capture->ring, frames);
        return noErr;
    }
    AudioBufferList list;
    list.mNumberBuffers = 1;
    list.mBuffers[0].mNumberChannels = capture->channels;
    list.mBuffers[0].mDataByteSize = frames * capture->channels * (UInt32)sizeof(float);
    list.mBuffers[0].mData = capture->scratch;
    OSStatus status = AudioUnitRender(capture->unit, flags, time, 1, frames, &list);
    if (status != noErr) {
        atomic_store_explicit(capture->renderFailed, true, memory_order_relaxed);
        return status;
    }
    if (capturing && !atomic_load(capture->muted) && list.mBuffers[0].mData != NULL) {
        size_t samples = list.mBuffers[0].mDataByteSize / sizeof(float);
        (void)crastu_ring_push(capture->ring, list.mBuffers[0].mData, samples, capture->channels);
    }
    return noErr;
}

static bool readProperty(AudioObjectID object, const AudioObjectPropertyAddress *address, void *value, UInt32 size) {
    UInt32 got = size;
    return AudioObjectGetPropertyData(object, address, 0, NULL, &got, value) == noErr && got == size;
}

static AudioObjectID defaultInputDevice(void) {
    AudioObjectID device = kAudioObjectUnknown;
    if (!readProperty(kAudioObjectSystemObject, &kDefaultInput, &device, sizeof device)) return kAudioObjectUnknown;
    return device;
}

static bool hardwareFormat(AudioUnit unit, AudioStreamBasicDescription *format) {
    UInt32 size = sizeof *format;
    return AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, format, &size) == noErr;
}

// Reads the stored answer. Only requestAccessForMediaType:, or capturing without an answer, asks.
static int32_t permission(void) {
    switch ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]) {
        case AVAuthorizationStatusAuthorized: return CRASTU_MIC_STARTED;
        case AVAuthorizationStatusNotDetermined: return CRASTU_MIC_NOT_ASKED;
        case AVAuthorizationStatusDenied:
        case AVAuthorizationStatusRestricted: return CRASTU_MIC_DENIED;
    }
    return CRASTU_MIC_DENIED;
}

// A start whose caller may give up. Whoever moves `claimed` first decides the outcome.
@interface CrastuMicStart : NSObject {
@public
    _Atomic bool claimed;
    int32_t result;
    OSStatus status;
    dispatch_semaphore_t done;
}
@end
@implementation CrastuMicStart
@end

// Everything below `queue` is used only on the queue, except where a comment says otherwise.
@interface CrastuMic : NSObject {
@public
    dispatch_queue_t queue;
    crastu_ring *ring;         // the consumer side belongs to the caller of read()
    _Atomic bool closing;      // any thread
    _Atomic bool running;      // any thread: samples are arriving
    _Atomic bool renderFailed; // any thread: read() asks for a new unit
    _Atomic bool muted;        // any thread: the caller believes the microphone is off
@private
    Capture *capture;
    AudioObjectPropertyListenerBlock listener;
    bool wanted; // between a start that worked and stop, or until recovery gives up
    bool retryPending;
    int retries;
    int recoveries;
}
@end

@implementation CrastuMic

- (instancetype)init {
    self = [super init];
    if (self == nil) return nil;
    ring = crastu_ring_create(kRingSamples);
    if (ring == NULL) return nil;
    dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_autorelease_frequency(
        DISPATCH_QUEUE_SERIAL, DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM);
    attributes = dispatch_queue_attr_make_with_qos_class(attributes, QOS_CLASS_USER_INTERACTIVE, 0);
    queue = dispatch_queue_create("crastu.mic", attributes);
    __weak CrastuMic *weakSelf = self;
    listener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        (void)count;
        (void)addresses;
        [weakSelf refreshForced:false];
    };
    return self;
}

- (void)dealloc {
    crastu_ring_destroy(ring);
}

- (void)open {
    if (atomic_load(&closing)) return;
    (void)AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &kDefaultInput, queue, listener);
    OSStatus ignored = noErr;
    (void)[self prepare:&ignored];
}

- (void)close {
    [self endCapture];
    [self discardUnit];
    (void)AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject, &kDefaultInput, queue, listener);
}

// Leaves an initialised, silent unit on the default input device in `capture`.
- (int32_t)prepare:(OSStatus *)status {
    *status = noErr;
    int32_t allowed = permission();
    if (allowed != CRASTU_MIC_STARTED) return allowed;
    AudioObjectID device = defaultInputDevice();
    if (device == kAudioObjectUnknown) return CRASTU_MIC_NO_DEVICE;

    capture = calloc(1, sizeof *capture);
    if (capture == NULL) return CRASTU_MIC_DEVICE_ERROR;
    capture->device = device;
    capture->ring = ring;
    capture->renderFailed = &renderFailed;
    capture->muted = &muted;
    // Before the format is read, so that no change after that goes unnoticed.
    for (int i = 0; i < kDeviceChangeCount; i++) {
        (void)AudioObjectAddPropertyListenerBlock(device, &kDeviceChanges[i], queue, listener);
    }
    int32_t result = [self initialiseUnit:status];
    if (result != CRASTU_MIC_STARTED) [self discardUnit];
    return result;
}

- (int32_t)initialiseUnit:(OSStatus *)status {
    AudioComponentDescription description = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_HALOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
    };
    AudioComponent component = AudioComponentFindNext(NULL, &description);
    if (component == NULL) return CRASTU_MIC_DEVICE_ERROR;
    *status = AudioComponentInstanceNew(component, &capture->unit);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;
    AudioUnit unit = capture->unit;

    // Element 1 is the input side, element 0 the output side.
    UInt32 on = 1, off = 0;
    *status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, sizeof on);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;
    *status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, sizeof off);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;
    *status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                   &capture->device, sizeof capture->device);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;

    AudioStreamBasicDescription hardware = {0};
    if (!hardwareFormat(unit, &hardware)) return CRASTU_MIC_DEVICE_ERROR;
    if (hardware.mChannelsPerFrame == 0) return CRASTU_MIC_NO_DEVICE;
    if (hardware.mChannelsPerFrame > kMaxChannels) return CRASTU_MIC_DEVICE_ERROR;
    if (!(hardware.mSampleRate >= 1.0 && hardware.mSampleRate <= CRASTU_RING_MAX_RATE)) return CRASTU_MIC_DEVICE_ERROR;
    if (!readProperty(capture->device, &kDeviceChanges[0], &capture->nominalRate, sizeof capture->nominalRate)) {
        return CRASTU_MIC_DEVICE_ERROR;
    }
    capture->rate = (uint32_t)(hardware.mSampleRate + 0.5);
    capture->channels = hardware.mChannelsPerFrame;

    // The unit converts the sample type but not the rate, so the rate stays the device's.
    UInt32 frameBytes = capture->channels * (UInt32)sizeof(float);
    AudioStreamBasicDescription client = {
        .mSampleRate = hardware.mSampleRate,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = frameBytes,
        .mFramesPerPacket = 1,
        .mBytesPerFrame = frameBytes,
        .mChannelsPerFrame = capture->channels,
        .mBitsPerChannel = 32,
    };
    *status = AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &client, sizeof client);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;
    AURenderCallbackStruct callback = {.inputProc = captureInput, .inputProcRefCon = capture};
    *status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                                   &callback, sizeof callback);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;

    // A refusal is fine: what the unit really allows is read back below.
    UInt32 slice = kFramesPerSlice;
    (void)AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice, sizeof slice);
    *status = AudioUnitInitialize(unit);
    if (*status != noErr) return CRASTU_MIC_DEVICE_ERROR;
    UInt32 size = sizeof slice;
    *status = AudioUnitGetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice, &size);
    if (*status != noErr || slice == 0) return CRASTU_MIC_DEVICE_ERROR;
    capture->maxFrames = slice;
    capture->scratch = calloc((size_t)slice * capture->channels, sizeof(float));
    return capture->scratch == NULL ? CRASTU_MIC_DEVICE_ERROR : CRASTU_MIC_STARTED;
}

- (void)discardUnit {
    if (capture == NULL) return;
    for (int i = 0; i < kDeviceChangeCount; i++) {
        (void)AudioObjectRemovePropertyListenerBlock(capture->device, &kDeviceChanges[i], queue, listener);
    }
    if (capture->unit != NULL) {
        // Stop returns after the last callback, so nothing uses `capture` once the unit is gone.
        (void)AudioOutputUnitStop(capture->unit);
        (void)AudioUnitUninitialize(capture->unit);
        (void)AudioComponentInstanceDispose(capture->unit);
    }
    free(capture->scratch);
    free(capture);
    capture = NULL;
    atomic_store(&renderFailed, false);
}

// Whether the prepared unit still describes the default input device.
- (bool)unitIsCurrent {
    if (capture == NULL || capture->device != defaultInputDevice()) return false;
    UInt32 alive = 0;
    Float64 nominalRate = 0;
    AudioStreamBasicDescription hardware = {0};
    return readProperty(capture->device, &kDeviceChanges[1], &alive, sizeof alive) && alive != 0
        && readProperty(capture->device, &kDeviceChanges[0], &nominalRate, sizeof nominalRate)
        && nominalRate == capture->nominalRate
        && hardwareFormat(capture->unit, &hardware)
        && (uint32_t)(hardware.mSampleRate + 0.5) == capture->rate
        && hardware.mChannelsPerFrame == capture->channels;
}

// Runs the device with its frames still thrown away; `beginStoring` lets them in.
- (int32_t)runUnit:(OSStatus *)status {
    if (![self unitIsCurrent]) [self discardUnit];
    for (int attempt = 0; attempt < 2; attempt++) {
        if (capture == NULL) {
            int32_t result = [self prepare:status];
            if (result != CRASTU_MIC_STARTED) return result;
        }
        *status = AudioOutputUnitStart(capture->unit);
        if (*status == noErr) return CRASTU_MIC_STARTED;
        [self discardUnit];
    }
    return CRASTU_MIC_DEVICE_ERROR;
}

- (bool)beginStoring {
    if (!crastu_ring_set_rate(ring, capture->rate)) return false;
    atomic_store_explicit(&capture->capturing, true, memory_order_release);
    atomic_store(&running, true);
    return true;
}

- (void)start:(CrastuMicStart *)request {
    if (atomic_load(&request->claimed)) { // the caller has given up and believes it is off
        [self endCapture];
        return;
    }
    bool resuming = wanted; // a second start, maybe in the middle of a recovery
    int32_t result = permission();
    if (result == CRASTU_MIC_STARTED && !(wanted && atomic_load(&running))) {
        result = [self runUnit:&request->status];
    }
    if (atomic_exchange(&request->claimed, true)) {
        [self endCapture];
        return;
    }
    // From here on the caller waits without a limit. It is also the ring's consumer, so the ring
    // is not in use on either side unless a capture is already running.
    if (result == CRASTU_MIC_STARTED && !(resuming && atomic_load(&running))) {
        if (!resuming) {
            crastu_ring_reset(ring);
            retries = recoveries = 0;
        }
        atomic_store(&muted, false);
        wanted = [self beginStoring];
        if (!wanted) result = CRASTU_MIC_DEVICE_ERROR;
    }
    if (result == CRASTU_MIC_STARTED && resuming) result = CRASTU_MIC_ALREADY_RUNNING;
    request->result = result;
    // A start that failed leaves nothing on, not even an earlier recording.
    bool failed = result != CRASTU_MIC_STARTED && result != CRASTU_MIC_ALREADY_RUNNING;
    if (failed) atomic_store(&muted, true);
    dispatch_semaphore_signal(request->done);
    if (failed) [self endCapture];
}

// Stops the device and keeps the unit initialised for the next start.
- (void)endCapture {
    wanted = false;
    if (capture != NULL) {
        (void)AudioOutputUnitStop(capture->unit);
        atomic_store(&capture->capturing, false);
    }
    atomic_store(&running, false);
}

// After a device change: while recording, goes on with the device that is the default now; idle,
// keeps a unit ready for it.
- (void)refreshForced:(bool)forced {
    if (atomic_load(&closing)) return;
    if (!forced && [self unitIsCurrent]) return;
    atomic_store(&running, false);
    [self discardUnit];
    if (atomic_load(&muted)) wanted = false;
    OSStatus status = noErr;
    if (!wanted) {
        (void)[self prepare:&status];
        return;
    }
    if (recoveries >= kMaxRecoveries) {
        wanted = false;
        return;
    }
    if ([self runUnit:&status] == CRASTU_MIC_STARTED) {
        recoveries++;
        retries = 0;
        if (atomic_load(&muted) || ![self beginStoring]) [self endCapture];
        return;
    }
    if (retryPending) return;
    if (++retries > kMaxRetries) {
        wanted = false; // what was captured stays readable, and the next start reports the reason
        return;
    }
    retryPending = true;
    __weak CrastuMic *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kRetryDelay), queue, ^{
        [weakSelf retry];
    });
}

- (void)retry {
    retryPending = false;
    if (wanted) [self refreshForced:false];
}

@end

static CrastuMic *object(const crastu_mic *mic) { return (__bridge CrastuMic *)(void *)mic; }

crastu_mic *crastu_mic_create(void) {
    @autoreleasepool {
        CrastuMic *mic = [[CrastuMic alloc] init];
        if (mic == nil) return NULL;
        // Off the caller's thread: building the unit takes tens of milliseconds.
        dispatch_async(mic->queue, ^{
            [mic open];
        });
        return (crastu_mic *)CFBridgingRetain(mic);
    }
}

void crastu_mic_destroy(crastu_mic *handle) {
    if (handle == NULL) return;
    @autoreleasepool {
        CrastuMic *mic = CFBridgingRelease(handle);
        atomic_store(&mic->closing, true);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(mic->queue, ^{
            [mic close];
            dispatch_semaphore_signal(done);
        });
        // Past the limit the block still holds the object, which then goes away with it.
        (void)dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, kStopLimit));
    }
}

int32_t crastu_mic_start(crastu_mic *handle, int32_t *os_status) {
    @autoreleasepool {
        CrastuMic *mic = object(handle);
        CrastuMicStart *request = [[CrastuMicStart alloc] init];
        request->done = dispatch_semaphore_create(0);
        *os_status = 0;
        dispatch_async(mic->queue, ^{
            [mic start:request];
        });
        if (dispatch_semaphore_wait(request->done, dispatch_time(DISPATCH_TIME_NOW, kStartLimit)) != 0) {
            if (!atomic_exchange(&request->claimed, true)) {
                atomic_store(&mic->muted, true); // the queue ends the capture when it gets there
                return CRASTU_MIC_TIMED_OUT;
            }
            (void)dispatch_semaphore_wait(request->done, DISPATCH_TIME_FOREVER);
        }
        *os_status = request->status;
        return request->result;
    }
}

void crastu_mic_stop(crastu_mic *handle) {
    @autoreleasepool {
        CrastuMic *mic = object(handle);
        atomic_store(&mic->muted, true); // at once, even when the queue is stuck
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(mic->queue, ^{
            [mic endCapture];
            dispatch_semaphore_signal(done);
        });
        (void)dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, kStopLimit));
    }
}

size_t crastu_mic_read(crastu_mic *handle, float *out, size_t cap, uint32_t *rate) {
    @autoreleasepool {
        CrastuMic *mic = object(handle);
        // Renders that fail mean a format change the listeners missed. A new unit clears the flag,
        // so a unit that was replaced meanwhile is left alone.
        if (atomic_load(&mic->renderFailed)) {
            dispatch_async(mic->queue, ^{
                if (atomic_exchange(&mic->renderFailed, false)) [mic refreshForced:true];
            });
        }
        return crastu_ring_read(mic->ring, out, cap, rate);
    }
}

float crastu_mic_level(const crastu_mic *handle) {
    @autoreleasepool {
        CrastuMic *mic = object(handle);
        return atomic_load(&mic->running) && !atomic_load(&mic->muted) ? crastu_ring_level(mic->ring) : 0.0f;
    }
}

uint64_t crastu_mic_dropped(const crastu_mic *handle) {
    @autoreleasepool {
        return crastu_ring_dropped(object(handle)->ring);
    }
}
