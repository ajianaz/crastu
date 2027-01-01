// Opening files, and what is in them.
#import "common.h"

#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

// Frames looked at to tell whether every one stands alone. Longer than any usual distance between
// key frames.
static const int kFramesChecked = 300;
static const int64_t kFinishLimit = 600 * (int64_t)NSEC_PER_SEC;

@implementation CrastuMedia
- (void)cancel {
}
@end

int32_t crastuGuard(int32_t (^body)(void)) {
    @autoreleasepool {
        @try {
            return body();
        } @catch (NSException *exception) {
            crastuTrace("threw %s", exception.name.UTF8String);
            return CRASTU_MEDIA_FAILED;
        }
    }
}

void *crastuHandle(CrastuMedia *object, int32_t status) {
    if (status != CRASTU_MEDIA_OK || object == nil) return NULL;
    return (void *)CFBridgingRetain(object);
}

void crastu_media_close(void *handle) {
    if (handle == NULL) return;
    (void)crastuGuard(^int32_t {
        CrastuMedia *object = CFBridgingRelease(handle);
        [object cancel];
        return CRASTU_MEDIA_OK;
    });
}

NSURL *crastuURL(const uint8_t *path, size_t length) {
    NSString *name = [[NSString alloc] initWithBytes:path length:length encoding:NSUTF8StringEncoding];
    if (name == nil || name.length == 0) return nil;
    return [NSURL fileURLWithPath:name isDirectory:NO];
}

void crastuTrace(const char *format, ...) {
    if (getenv("CRASTU_MEDIA_TRACE") == NULL) return;
    va_list values;
    va_start(values, format);
    fputs("mac_media: ", stderr);
    vfprintf(stderr, format, values);
    fputc('\n', stderr);
    va_end(values);
}

int32_t crastuStatus(NSError *error) {
    if (error != nil) crastuTrace("%s %ld", error.domain.UTF8String, (long)error.code);
    if (error == nil) return CRASTU_MEDIA_FAILED;
    if ([error.domain isEqualToString:AVFoundationErrorDomain]) {
        switch (error.code) {
            case AVErrorFileFormatNotRecognized:
            case AVErrorDecoderNotFound:
            case AVErrorContentIsNotAuthorized:
            case AVErrorContentIsProtected:
            case AVErrorOperationNotSupportedForAsset: return CRASTU_MEDIA_UNSUPPORTED;
            case AVErrorFileFailedToParse:
            case AVErrorDecodeFailed: return CRASTU_MEDIA_DAMAGED;
            case AVErrorDiskFull: return CRASTU_MEDIA_FULL;
            default: break;
        }
    }
    NSError *cause = error.userInfo[NSUnderlyingErrorKey];
    return [cause isKindOfClass:[NSError class]] ? crastuStatus(cause) : CRASTU_MEDIA_FAILED;
}

// The type of a file by its first bytes. AVFoundation goes by the name alone, and the files we
// write have other names until they are complete.
static NSString *typeOfContent(NSURL *url) {
    unsigned char head[12] = {0};
    FILE *file = fopen(url.fileSystemRepresentation, "rb");
    if (file == NULL) return nil;
    size_t got = fread(head, 1, sizeof head, file);
    fclose(file);
    if (got < sizeof head) return nil;
    if (memcmp(head + 4, "ftyp", 4) == 0) return memcmp(head + 8, "qt  ", 4) == 0 ? @"video/quicktime" : @"video/mp4";
    for (NSString *atom in @[ @"moov", @"mdat", @"wide", @"free", @"skip" ]) {
        if (memcmp(head + 4, atom.UTF8String, 4) == 0) return @"video/quicktime";
    }
    if (memcmp(head, "RIFF", 4) == 0 && memcmp(head + 8, "WAVE", 4) == 0) return @"audio/wav";
    if (memcmp(head, "ID3", 3) == 0) return @"audio/mpeg";
    return nil;
}

// The calls that wait until a value is loaded are deprecated for the interface's thread. None of
// this runs there.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// A QuickTime file may name others to take its pictures from. No file here may.
static AVURLAsset *openAsset(NSURL *url, NSString *type) {
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    options[AVURLAssetPreferPreciseDurationAndTimingKey] = @YES;
    options[AVURLAssetReferenceRestrictionsKey] = @(AVAssetReferenceRestrictionForbidAll);
    if (type != nil) options[AVURLAssetOverrideMIMETypeKey] = type;
    return [AVURLAsset URLAssetWithURL:url options:options];
}

// The restriction alone did not keep a track from another file on macOS 15.
static BOOL standsAlone(AVURLAsset *asset) {
    for (AVAssetTrack *track in asset.tracks) {
        if (!track.selfContained) return NO;
    }
    return asset.tracks.count > 0;
}

AVURLAsset *crastuAsset(const uint8_t *path, size_t length, int32_t *status) {
    NSURL *url = crastuURL(path, length);
    struct stat facts;
    if (url == nil || stat(url.fileSystemRepresentation, &facts) != 0) {
        *status = CRASTU_MEDIA_MISSING;
        return nil;
    }
    // A pipe or a device could be waited for without an end.
    *status = S_ISREG(facts.st_mode) ? CRASTU_MEDIA_OK : CRASTU_MEDIA_UNSUPPORTED;
    if (*status != CRASTU_MEDIA_OK) return nil;
    AVURLAsset *asset = openAsset(url, nil);
    if (standsAlone(asset)) return asset;
    NSString *type = typeOfContent(url);
    if (type != nil) {
        asset = openAsset(url, type);
        if (standsAlone(asset)) return asset;
    }
    *status = CRASTU_MEDIA_UNSUPPORTED;
    return nil;
}

AVAssetTrack *crastuTrack(AVAsset *asset, AVMediaType type) { return [asset tracksWithMediaType:type].firstObject; }

CMFormatDescriptionRef crastuFormat(AVAssetTrack *track) {
    return (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
}

uint32_t crastuRotation(AVAssetTrack *track) {
    CGAffineTransform turn = track.preferredTransform;
    long quarters = lround(atan2(turn.b, turn.a) / M_PI_2);
    return (uint32_t)((quarters + 4) % 4) * 90;
}

uint32_t crastuMatrix(CFTypeRef name) {
    if (name == NULL || CFGetTypeID(name) != CFStringGetTypeID()) return CRASTU_MATRIX_UNKNOWN;
    if (CFEqual(name, kCVImageBufferYCbCrMatrix_ITU_R_709_2)) return CRASTU_MATRIX_709;
    if (CFEqual(name, kCVImageBufferYCbCrMatrix_ITU_R_601_4)) return CRASTU_MATRIX_601;
    if (CFEqual(name, kCVImageBufferYCbCrMatrix_ITU_R_2020)) return CRASTU_MATRIX_2020;
    return CRASTU_MATRIX_UNKNOWN;
}

static BOOL isText(CFTypeRef name) { return name != NULL && CFGetTypeID(name) == CFStringGetTypeID(); }

uint32_t crastuPrimaries(CFTypeRef name) {
    if (!isText(name)) return 0;
    if (CFEqual(name, kCVImageBufferColorPrimaries_ITU_R_2020)) return CRASTU_PRIMARIES_2020;
    if (CFEqual(name, kCVImageBufferColorPrimaries_P3_D65)) return CRASTU_PRIMARIES_P3;
    if (CFEqual(name, kCVImageBufferColorPrimaries_DCI_P3)) return CRASTU_PRIMARIES_P3;
    return CRASTU_PRIMARIES_709;
}

uint32_t crastuTransfer(CFTypeRef name) {
    if (!isText(name)) return 0;
    if (CFEqual(name, kCVImageBufferTransferFunction_ITU_R_2100_HLG)) return CRASTU_TRANSFER_HLG;
    if (CFEqual(name, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ)) return CRASTU_TRANSFER_PQ;
    return CRASTU_TRANSFER_SDR;
}

int64_t crastuMicroseconds(CMTime time) {
    if (!CMTIME_IS_NUMERIC(time)) return 0;
    return CMTimeConvertScale(time, 1000000, kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
}

static BOOL everyFrameStandsAlone(AVAssetTrack *track) {
    if (!track.canProvideSampleCursors) return NO;
    AVSampleCursor *cursor = [track makeSampleCursorAtFirstSampleInDecodeOrder];
    if (cursor == nil) return NO;
    for (int i = 0; i < kFramesChecked; i++) {
        if (!cursor.currentSampleSyncInfo.sampleIsFullSync) return NO;
        if ([cursor stepInDecodeOrderByCount:1] != 1) break;
    }
    return YES;
}

static int32_t probeAsset(AVURLAsset *asset, crastu_media_facts *facts) {
    int64_t duration = crastuMicroseconds(asset.duration);
    facts->duration_us = duration > 0 ? (uint64_t)duration : 0;
    AVAssetTrack *video = crastuTrack(asset, AVMediaTypeVideo);
    CMFormatDescriptionRef format = video == nil ? NULL : crastuFormat(video);
    if (format != NULL) {
        CGSize size = video.naturalSize;
        uint32_t width = (uint32_t)lround(fabs(size.width)), height = (uint32_t)lround(fabs(size.height));
        facts->has_video = 1;
        facts->video_codec = CMFormatDescriptionGetMediaSubType(format);
        facts->rotation = crastuRotation(video);
        BOOL sideways = facts->rotation == 90 || facts->rotation == 270;
        facts->width = sideways ? height : width;
        facts->height = sideways ? width : height;
        facts->nominal_fps = video.nominalFrameRate;
        CMTime shortest = video.minFrameDuration;
        if (CMTIME_IS_NUMERIC(shortest) && shortest.value > 0 && shortest.value <= UINT32_MAX) {
            facts->frame_num = (uint32_t)shortest.value;
            facts->frame_den = (uint32_t)shortest.timescale;
        }
        facts->matrix = crastuMatrix(CMFormatDescriptionGetExtension(format, kCMFormatDescriptionExtension_YCbCrMatrix));
        facts->primaries = crastuPrimaries(CMFormatDescriptionGetExtension(format, kCMFormatDescriptionExtension_ColorPrimaries));
        facts->transfer = crastuTransfer(CMFormatDescriptionGetExtension(format, kCMFormatDescriptionExtension_TransferFunction));
        CFTypeRef full = CMFormatDescriptionGetExtension(format, kCMFormatDescriptionExtension_FullRangeVideo);
        facts->full_range = full != NULL && CFEqual(full, kCFBooleanTrue);
        facts->intra_only = everyFrameStandsAlone(video);
    }
    AVAssetTrack *audio = crastuTrack(asset, AVMediaTypeAudio);
    format = audio == nil ? NULL : crastuFormat(audio);
    if (format != NULL) {
        const AudioStreamBasicDescription *sound = CMAudioFormatDescriptionGetStreamBasicDescription(format);
        facts->has_audio = 1;
        facts->audio_codec = CMFormatDescriptionGetMediaSubType(format);
        facts->audio_rate = sound == NULL ? 0 : (uint32_t)lround(sound->mSampleRate);
        facts->audio_channels = sound == NULL ? 0 : sound->mChannelsPerFrame;
    }
    return facts->has_video || facts->has_audio ? CRASTU_MEDIA_OK : CRASTU_MEDIA_UNSUPPORTED;
}

#pragma clang diagnostic pop

int32_t crastu_media_probe(const uint8_t *path, size_t path_len, crastu_media_facts *facts) {
    memset(facts, 0, sizeof *facts);
    return crastuGuard(^int32_t {
        int32_t status = CRASTU_MEDIA_OK;
        AVURLAsset *asset = crastuAsset(path, path_len, &status);
        return asset == nil ? status : probeAsset(asset, facts);
    });
}

NSDictionary *crastuFloatSettings(uint32_t rate, uint32_t channels) {
    return @{
        AVFormatIDKey : @(kAudioFormatLinearPCM),
        AVSampleRateKey : @(rate),
        AVNumberOfChannelsKey : @(channels),
        AVLinearPCMBitDepthKey : @32,
        AVLinearPCMIsFloatKey : @YES,
        AVLinearPCMIsBigEndianKey : @NO,
        AVLinearPCMIsNonInterleaved : @NO,
    };
}

NSDictionary *crastuAACSettings(uint32_t rate) {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    settings[AVFormatIDKey] = @(kAudioFormatMPEG4AAC);
    settings[AVSampleRateKey] = @(rate);
    settings[AVNumberOfChannelsKey] = @2;
    // The encoder refuses this many bits at lower rates; there it takes its own number.
    if (rate >= 44100) settings[AVEncoderBitRateKey] = @192000;
    return settings;
}

int32_t crastuFinishWriting(AVAssetWriter *writer) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{
        dispatch_semaphore_signal(done);
    }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, kFinishLimit)) != 0) return CRASTU_MEDIA_FAILED;
    return writer.status == AVAssetWriterStatusCompleted ? CRASTU_MEDIA_OK : crastuStatus(writer.error);
}
