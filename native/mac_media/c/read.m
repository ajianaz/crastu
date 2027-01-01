// Reading pictures and sound.
#import "common.h"

#include <stdlib.h>
#include <string.h>

static AVAssetReader *readerFrom(AVURLAsset *asset, AVAssetTrack *track, NSDictionary *settings, int64_t fromMicroseconds,
                                 AVAssetReaderTrackOutput *__strong *output, int32_t *status) {
    NSError *error = nil;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    if (reader == nil) {
        *status = crastuStatus(error);
        return nil;
    }
    AVAssetReaderTrackOutput *made = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
                                                                                outputSettings:settings];
    made.alwaysCopiesSampleData = NO;
    if (![reader canAddOutput:made]) {
        *status = CRASTU_MEDIA_UNSUPPORTED;
        return nil;
    }
    [reader addOutput:made];
    if (fromMicroseconds > 0) {
        reader.timeRange = CMTimeRangeMake(CMTimeMake(fromMicroseconds, 1000000), kCMTimePositiveInfinity);
    }
    if (![reader startReading]) {
        *status = crastuStatus(reader.error);
        return nil;
    }
    *output = made;
    *status = CRASTU_MEDIA_OK;
    return reader;
}

// Why copyNextSampleBuffer gave nothing.
static int32_t endOf(AVAssetReader *reader) {
    if (reader.status == AVAssetReaderStatusCompleted) return CRASTU_MEDIA_END;
    int32_t status = crastuStatus(reader.error);
    // It was readable up to here.
    return status == CRASTU_MEDIA_UNSUPPORTED ? CRASTU_MEDIA_DAMAGED : status;
}

// Pictures

@interface CrastuFrames : CrastuMedia {
@public
    AVURLAsset *asset;
    AVAssetTrack *track;
    AVAssetReader *reader;
    AVAssetReaderTrackOutput *output;
    CMSampleBufferRef held[2]; // read already, not given yet
    uint32_t width, height, rotation, matrix;
    uint32_t rgba;
    uint32_t maxFps;  // 0 for every picture
    BOOL running;     // one was given, at `last`
    uint64_t last;
    BOOL videoRange; // of a file with more than 8 bits or wide colours
    NSData *table; // to sRGB, nil when the matrix is enough
}
@end

@implementation CrastuFrames

- (void)dealloc {
    for (int i = 0; i < 2; i++) {
        if (held[i] != NULL) CFRelease(held[i]);
    }
}

- (void)cancel {
    [reader cancelReading];
}

- (OSType)deepFormat {
    return videoRange ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
}

- (int32_t)startAt:(int64_t)microseconds {
    if (reader != nil) [reader cancelReading];
    BOOL sideways = rotation == 90 || rotation == 270;
    // The decoder's own scaling, and the range the pixel code expects. The colours stay the file's.
    NSDictionary *settings = @{
        (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange),
        (__bridge NSString *)kCVPixelBufferWidthKey : @(sideways ? height : width),
        (__bridge NSString *)kCVPixelBufferHeightKey : @(sideways ? width : height),
    };
    // The reader does not scale pictures of more than 8 bits, so those are scaled here. They come in the
    // range they are stored in: in the dark of PQ another rounding is visible.
    if (table != nil) {
        settings = @{(__bridge NSString *)kCVPixelBufferPixelFormatTypeKey : @([self deepFormat])};
    }
    int32_t status = CRASTU_MEDIA_OK;
    reader = readerFrom(asset, track, settings, microseconds, &output, &status);
    return status;
}

// The next sample with a picture, or NULL and `status`.
- (CMSampleBufferRef)copyNext:(int32_t *)status CF_RETURNS_RETAINED {
    while (true) {
        CMSampleBufferRef sample = [output copyNextSampleBuffer];
        if (sample == NULL) {
            *status = endOf(reader);
            return NULL;
        }
        if (CMSampleBufferGetImageBuffer(sample) != NULL) return sample;
        CFRelease(sample);
    }
}

// Puts the picture shown at `microseconds` in `held`: the last one that begins by then. Before the
// first picture that is the first, after the end the last.
- (int32_t)seek:(int64_t)microseconds {
    int64_t end = crastuMicroseconds(CMTimeRangeGetEnd(track.timeRange));
    int64_t near = microseconds < end ? microseconds : end;
    // A picture may have been on screen for longer than the first distance.
    const int64_t back[] = {1000000, 10000000, INT64_MAX};
    for (int i = 0; i < 3; i++) {
        int64_t from = near > back[i] ? near - back[i] : 0;
        int32_t status = [self startAt:from];
        if (status != CRASTU_MEDIA_OK) return status;
        while (true) {
            CMSampleBufferRef next = [self copyNext:&status];
            if (next == NULL) break;
            int64_t at = crastuMicroseconds(CMSampleBufferGetPresentationTimeStamp(next));
            if (at > microseconds) {
                held[held[0] == NULL ? 0 : 1] = next;
                break;
            }
            if (held[0] != NULL) CFRelease(held[0]);
            held[0] = next;
            if (at == microseconds) break;
        }
        if (status != CRASTU_MEDIA_OK && status != CRASTU_MEDIA_END) return status;
        BOOL early = held[0] != NULL &&
                     crastuMicroseconds(CMSampleBufferGetPresentationTimeStamp(held[0])) <= microseconds;
        if (early || from == 0) return CRASTU_MEDIA_OK;
        if (held[0] != NULL) CFRelease(held[0]);
        held[0] = NULL;
    }
    return CRASTU_MEDIA_OK;
}

- (int32_t)nextInto:(uint8_t *)pixels at:(uint64_t *)microseconds {
    int32_t status = CRASTU_MEDIA_OK;
    CMSampleBufferRef sample = NULL;
    while (true) {
        sample = held[0];
        held[0] = held[1];
        held[1] = NULL;
        if (sample == NULL) sample = [self copyNext:&status];
        if (sample == NULL) return status;
        int64_t at = crastuMicroseconds(CMSampleBufferGetPresentationTimeStamp(sample));
        *microseconds = at > 0 ? (uint64_t)at : 0;
        if (!running || crastu_pixels_wanted(last, *microseconds, maxFps)) break;
        CFRelease(sample);
    }
    running = YES;
    last = *microseconds;
    status = [self convert:CMSampleBufferGetImageBuffer(sample) into:pixels];
    CFRelease(sample);
    return status;
}

- (int32_t)convert:(CVPixelBufferRef)picture into:(uint8_t *)pixels {
    OSType wanted = table != nil ? [self deepFormat] : kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
    if (CVPixelBufferGetPixelFormatType(picture) != wanted) return CRASTU_MEDIA_FAILED;
    CFTypeRef name = CVBufferCopyAttachment(picture, kCVImageBufferYCbCrMatrixKey, NULL);
    uint32_t named = crastuMatrix(name);
    if (name != NULL) CFRelease(name);
    if (named == CRASTU_MATRIX_UNKNOWN) named = matrix;
    if (CVPixelBufferLockBaseAddress(picture, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) return CRASTU_MEDIA_FAILED;
    const void *luma = CVPixelBufferGetBaseAddressOfPlane(picture, 0), *chroma = CVPixelBufferGetBaseAddressOfPlane(picture, 1);
    size_t lumaStride = CVPixelBufferGetBytesPerRowOfPlane(picture, 0);
    size_t chromaStride = CVPixelBufferGetBytesPerRowOfPlane(picture, 1);
    uint32_t across = (uint32_t)CVPixelBufferGetWidth(picture), down = (uint32_t)CVPixelBufferGetHeight(picture);
    int done = 0;
    if (luma != NULL && chroma != NULL && table != nil) {
        crastu_p010 in = {luma, lumaStride, chroma, chromaStride, across, down, videoRange};
        done = crastu_pixels_read_deep(&in, named, table.bytes, rotation, rgba, width, height, pixels);
    } else if (luma != NULL && chroma != NULL) {
        crastu_nv12 in = {luma, lumaStride, chroma, chromaStride, across, down};
        done = crastu_pixels_read(&in, named, rotation, rgba, width, height, pixels);
    }
    CVPixelBufferUnlockBaseAddress(picture, kCVPixelBufferLock_ReadOnly);
    return done ? CRASTU_MEDIA_OK : CRASTU_MEDIA_FAILED;
}

@end

void *crastu_media_open_video(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t rgba,
                              uint32_t matrix, const uint16_t *table, size_t table_len, uint64_t start_us,
                              uint32_t max_fps, int32_t *status) {
    __block CrastuFrames *frames = nil;
    *status = crastuGuard(^int32_t {
        if (table_len != 0 && table_len != CRASTU_TABLE_LEN) return CRASTU_MEDIA_FAILED;
        int32_t opened = CRASTU_MEDIA_OK;
        AVURLAsset *asset = crastuAsset(path, path_len, &opened);
        if (asset == nil) return opened;
        AVAssetTrack *track = crastuTrack(asset, AVMediaTypeVideo);
        if (track == nil || !track.isDecodable) return CRASTU_MEDIA_UNSUPPORTED;
        frames = [[CrastuFrames alloc] init];
        frames->asset = asset;
        frames->track = track;
        frames->width = width;
        frames->height = height;
        frames->rgba = rgba;
        frames->matrix = matrix;
        frames->maxFps = max_fps;
        if (table_len > 0) frames->table = [NSData dataWithBytes:table length:table_len * sizeof *table];
        frames->rotation = crastuRotation(track);
        CFTypeRef full = CMFormatDescriptionGetExtension(crastuFormat(track), kCMFormatDescriptionExtension_FullRangeVideo);
        frames->videoRange = full == NULL || !CFEqual(full, kCFBooleanTrue);
        return [frames seek:(int64_t)(start_us < INT64_MAX ? start_us : INT64_MAX)];
    });
    return crastuHandle(frames, *status);
}

int32_t crastu_media_next_frame(void *reader, uint8_t *pixels, size_t pixels_len, uint64_t *at_us) {
    return crastuGuard(^int32_t {
        CrastuFrames *frames = (__bridge CrastuFrames *)reader;
        size_t bytes = (size_t)frames->width * frames->height * (frames->rgba ? 4 : 1);
        if (pixels_len != bytes) return CRASTU_MEDIA_FAILED;
        return [frames nextInto:pixels at:at_us];
    });
}

// Sound

@interface CrastuSound : CrastuMedia {
@public
    AVAssetReader *reader;
    AVAssetReaderTrackOutput *output;
    uint32_t rate, channels; // as given out
    uint32_t inside;         // channels as read: 1, or 2 mixed or doubled here
    int64_t wanted;          // the next frame to give, counted at `rate` from the start of the file
    BOOL running;            // the first frames have been placed
    uint64_t silence;        // frames of silence to give before `data`
    float *data;
    size_t room, have, given; // frames
}
@end

@implementation CrastuSound

- (void)dealloc {
    free(data);
}

- (void)cancel {
    [reader cancelReading];
}

// Reads one more sample buffer into `data`.
- (int32_t)fill {
    CMSampleBufferRef sample = [output copyNextSampleBuffer];
    if (sample == NULL) return endOf(reader);
    int32_t status = [self take:sample];
    CFRelease(sample);
    return status;
}

- (int32_t)take:(CMSampleBufferRef)sample {
    have = given = 0;
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
    if (block == NULL) return CRASTU_MEDIA_OK;
    size_t frames = CMBlockBufferGetDataLength(block) / (sizeof(float) * inside);
    if (frames > room) {
        float *grown = realloc(data, frames * inside * sizeof(float));
        if (grown == NULL) return CRASTU_MEDIA_FAILED;
        data = grown;
        room = frames;
    }
    if (frames == 0) return CRASTU_MEDIA_OK;
    if (CMBlockBufferCopyDataBytes(block, 0, frames * inside * sizeof(float), data) != kCMBlockBufferNoErr) {
        return CRASTU_MEDIA_FAILED;
    }
    CMTime time = CMSampleBufferGetPresentationTimeStamp(sample);
    int64_t at = wanted;
    if (CMTIME_IS_NUMERIC(time)) {
        at = CMTimeConvertScale(time, (int32_t)rate, kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
    }
    given = crastu_sound_place(at, frames, wanted, running ? rate / 10 : 0, &silence);
    if (given < frames) running = YES;
    have = frames;
    wanted += (int64_t)(silence + frames - given);
    return CRASTU_MEDIA_OK;
}

- (size_t)give:(float *)out most:(size_t)most {
    size_t made = 0;
    for (; made < most && silence > 0; made++, silence--) {
        for (uint32_t c = 0; c < channels; c++) *out++ = 0.0f;
    }
    for (; made < most && given < have; made++, given++) {
        const float *from = data + given * inside;
        if (channels == inside) {
            for (uint32_t c = 0; c < channels; c++) *out++ = from[c];
        } else if (channels == 1) {
            *out++ = (from[0] + from[1]) * 0.5f;
        } else {
            *out++ = from[0];
            *out++ = from[0];
        }
    }
    return made;
}

@end

void *crastu_media_open_audio(const uint8_t *path, size_t path_len, uint32_t rate, uint32_t channels, uint64_t start_us,
                              int32_t *status) {
    __block CrastuSound *sound = nil;
    *status = crastuGuard(^int32_t {
        int32_t opened = CRASTU_MEDIA_OK;
        AVURLAsset *asset = crastuAsset(path, path_len, &opened);
        if (asset == nil) return opened;
        AVAssetTrack *track = crastuTrack(asset, AVMediaTypeAudio);
        if (track == nil || !track.isDecodable) return CRASTU_MEDIA_UNSUPPORTED;
        const AudioStreamBasicDescription *format = CMAudioFormatDescriptionGetStreamBasicDescription(crastuFormat(track));
        sound = [[CrastuSound alloc] init];
        sound->rate = rate;
        sound->channels = channels;
        sound->inside = format != NULL && format->mChannelsPerFrame == 1 ? 1 : 2;
        sound->wanted = CMTimeConvertScale(CMTimeMake((int64_t)start_us, 1000000), (int32_t)rate,
                                           kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
        // From a whole second, so that converted samples lie where they do when all is read, and
        // early enough for decoders that need a moment.
        int64_t seconds = (int64_t)(start_us / 1000000);
        int64_t end = crastuMicroseconds(CMTimeRangeGetEnd(track.timeRange)) / 1000000;
        if (seconds > end) seconds = end;
        sound->reader = readerFrom(asset, track, crastuFloatSettings(rate, sound->inside),
                                   seconds > 1 ? (seconds - 1) * 1000000 : 0, &sound->output, &opened);
        return opened;
    });
    return crastuHandle(sound, *status);
}

int32_t crastu_media_read_audio(void *reader, float *out, size_t most, uint64_t *count) {
    *count = 0;
    return crastuGuard(^int32_t {
        CrastuSound *sound = (__bridge CrastuSound *)reader;
        while (true) {
            size_t made = [sound give:out most:most / sound->channels];
            if (made > 0 || most < sound->channels) {
                *count = made * sound->channels;
                return CRASTU_MEDIA_OK;
            }
            int32_t status = [sound fill];
            if (status != CRASTU_MEDIA_OK) return status;
        }
    });
}
