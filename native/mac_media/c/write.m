// Writing a file from pixels and samples: H.264 in MP4, or ProRes 422 Proxy in a QuickTime file.
#import "common.h"

#include <math.h>
#include <unistd.h>

// The writer takes picture and sound side by side, and its encoders hold some back. So one input can
// refuse more until the other has gone on, and the caller, who gives both in turn, must not wait for the
// first then: what an input does not take yet is kept in a line.
static const NSUInteger kFramesInLine = 8;   // more only when nothing moves
static const double kSoundInLine = 12.0;     // seconds
// Bytes of pictures. Only 4K comes near it: the writer wants the sound of about a second ahead, and
// with less room it would never go on.
static const size_t kMostInLine = 1000000000;
// How far one may run ahead of the other before the writer has all it needs, in seconds. With 0.9 it
// still waited for sound on macOS 15, although the sound was not behind.
static const double kAhead = 2.0;
// Picture and sound lie side by side in the file in pieces of this length, so that it asks for less.
static const double kPiece = 0.25;
// In milliseconds of waiting without any progress: until the line may grow, until the other input may count as
// ended, and until it is a failure.
static const int kBusy = 100;
static const int kWaitsForOther = 500;
static const int kWaits = 10000;
// The other input has ended when it is behind by more than this.
static const double kLateSeconds = 0.5;

@interface CrastuWriter : CrastuMedia {
@public
    AVAssetWriter *writer;
    AVAssetWriterInput *picture;
    AVAssetWriterInputPixelBufferAdaptor *adaptor;
    AVAssetWriterInput *sound; // nil without sound
    CMAudioFormatDescriptionRef soundFormat;
    NSMutableArray *pictures; // CVPixelBuffers that wait
    NSMutableArray *sounds;   // CMSampleBuffers that wait
    uint32_t width, height, fpsNum, fpsDen, rate;
    int64_t frames;  // given so far
    int64_t samples; // frames of sound given so far
    BOOL pictureOver, soundOver;
    int stalled;            // milliseconds of waiting since an input took something
    NSUInteger line;        // pictures that may wait now; grows once and stays, so that it costs its wait once
    NSUInteger longestLine; // of pictures
}
@end

static void tag709(CVPixelBufferRef picture) {
    CVBufferSetAttachment(picture, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2,
                          kCVAttachmentMode_ShouldPropagate);
    CVBufferSetAttachment(picture, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2,
                          kCVAttachmentMode_ShouldPropagate);
    CVBufferSetAttachment(picture, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2,
                          kCVAttachmentMode_ShouldPropagate);
}

@implementation CrastuWriter

- (void)dealloc {
    if (soundFormat != NULL) CFRelease(soundFormat);
}

- (void)cancel {
    if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
}

// Gives the inputs what they take now. `moved` tells whether that was anything.
- (int32_t)pump:(BOOL *)moved {
    if (writer.status != AVAssetWriterStatusWriting) return crastuStatus(writer.error);
    while (pictures.count > 0 && picture.isReadyForMoreMediaData) {
        CMTime at = CMTimeMake((frames - (int64_t)pictures.count) * fpsDen, (int32_t)fpsNum);
        if (![adaptor appendPixelBuffer:(__bridge CVPixelBufferRef)pictures[0] withPresentationTime:at]) {
            return crastuStatus(writer.error);
        }
        [pictures removeObjectAtIndex:0];
        *moved = YES;
    }
    while (sounds.count > 0 && sound.isReadyForMoreMediaData) {
        if (![sound appendSampleBuffer:(__bridge CMSampleBufferRef)sounds[0]]) return crastuStatus(writer.error);
        [sounds removeObjectAtIndex:0];
        *moved = YES;
    }
    return CRASTU_MEDIA_OK;
}

// Waits while `tooMany` says so.
- (int32_t)waitWhile:(BOOL (^)(void))tooMany {
    while (true) {
        BOOL moved = NO;
        int32_t status = [self pump:&moved];
        if (status != CRASTU_MEDIA_OK) return status;
        if (moved) stalled = 0;
        if (!tooMany()) return CRASTU_MEDIA_OK;
        if (stalled >= kWaitsForOther) [self endTheOther];
        if (++stalled > kWaits) {
            crastuTrace("nothing moves: picture %d, %lu in line, %.2f s; sound %d, %lu in line, %.2f s",
                        picture.isReadyForMoreMediaData, (unsigned long)pictures.count, [self seen],
                        sound.isReadyForMoreMediaData, (unsigned long)sounds.count, [self heard]);
            return CRASTU_MEDIA_FAILED;
        }
        usleep(1000);
    }
}

- (double)seen {
    return (double)frames * fpsDen / fpsNum;
}

- (double)heard {
    return rate > 0 ? (double)samples / rate : 0.0;
}

// So many pictures may wait when nothing moves.
- (NSUInteger)mostPictures {
    NSUInteger some = (NSUInteger)ceil(kAhead * fpsNum / fpsDen) + kFramesInLine;
    NSUInteger room = kMostInLine / ((size_t)width * height * 3 / 2 + 1);
    return MAX(MIN(some, room), kFramesInLine);
}

// Sound may end before the picture does, and the other way round. The writer would wait for more.
- (void)endTheOther {
    if (sound == nil) return;
    double late = MIN(kLateSeconds, 0.8 * (double)[self mostPictures] * fpsDen / fpsNum);
    if (!soundOver && sounds.count == 0 && pictures.count > 0 && [self heard] + late < [self seen]) {
        soundOver = YES;
        [sound markAsFinished];
    }
    if (!pictureOver && pictures.count == 0 && sounds.count > 0 && [self seen] + late < [self heard]) {
        pictureOver = YES;
        [picture markAsFinished];
    }
}

- (NSDictionary *)pictureSettings:(uint32_t)bitsPerSecond {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    settings[AVVideoCodecKey] = bitsPerSecond > 0 ? AVVideoCodecTypeH264 : AVVideoCodecTypeAppleProRes422Proxy;
    settings[AVVideoWidthKey] = @(width);
    settings[AVVideoHeightKey] = @(height);
    settings[AVVideoColorPropertiesKey] = @{
        AVVideoColorPrimariesKey : AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey : AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey : AVVideoYCbCrMatrix_ITU_R_709_2,
    };
    if (bitsPerSecond > 0) {
        settings[AVVideoCompressionPropertiesKey] = @{
            AVVideoAverageBitRateKey : @(bitsPerSecond),
            AVVideoProfileLevelKey : AVVideoProfileLevelH264HighAutoLevel,
            AVVideoExpectedSourceFrameRateKey : @((fpsNum + fpsDen / 2) / fpsDen),
            AVVideoMaxKeyFrameIntervalDurationKey : @2,
        };
    }
    return settings;
}

- (int32_t)startAt:(NSURL *)url bits:(uint32_t)bitsPerSecond {
    NSError *error = nil;
    pictures = [NSMutableArray array];
    sounds = [NSMutableArray array];
    writer = [AVAssetWriter assetWriterWithURL:url
                                      fileType:bitsPerSecond > 0 ? AVFileTypeMPEG4 : AVFileTypeQuickTimeMovie
                                         error:&error];
    if (writer == nil) return crastuStatus(error);
    picture = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
                                                 outputSettings:[self pictureSettings:bitsPerSecond]];
    picture.expectsMediaDataInRealTime = NO;
    picture.preferredMediaChunkDuration = CMTimeMakeWithSeconds(kPiece, 1000);
    // Whole numbers for every frame time.
    picture.mediaTimeScale = (int32_t)(fpsNum >= 1000 ? fpsNum : fpsNum * 600);
    NSDictionary *buffers = @{
        (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
        (__bridge NSString *)kCVPixelBufferWidthKey : @(width),
        (__bridge NSString *)kCVPixelBufferHeightKey : @(height),
        (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey : @{},
    };
    adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:picture
                                                                               sourcePixelBufferAttributes:buffers];
    if (![writer canAddInput:picture]) return CRASTU_MEDIA_UNSUPPORTED;
    [writer addInput:picture];
    if (rate > 0) {
        sound = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:crastuAACSettings(rate)];
        sound.expectsMediaDataInRealTime = NO;
        sound.preferredMediaChunkDuration = CMTimeMakeWithSeconds(kPiece, 1000);
        if (![writer canAddInput:sound]) return CRASTU_MEDIA_UNSUPPORTED;
        [writer addInput:sound];
        AudioStreamBasicDescription format = {
            .mSampleRate = rate,
            .mFormatID = kAudioFormatLinearPCM,
            .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            .mBytesPerPacket = 8,
            .mFramesPerPacket = 1,
            .mBytesPerFrame = 8,
            .mChannelsPerFrame = 2,
            .mBitsPerChannel = 32,
        };
        if (CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &format, 0, NULL, 0, NULL, NULL, &soundFormat) != noErr) {
            return CRASTU_MEDIA_FAILED;
        }
    }
    if (![writer startWriting]) return crastuStatus(writer.error);
    [writer startSessionAtSourceTime:kCMTimeZero];
    return CRASTU_MEDIA_OK;
}

- (int32_t)addFrame:(const uint8_t *)rgba {
    if (pictureOver) return CRASTU_MEDIA_BEHIND;
    CVPixelBufferRef target = NULL;
    if (adaptor.pixelBufferPool == NULL ||
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &target) != kCVReturnSuccess) {
        return CRASTU_MEDIA_FAILED;
    }
    id kept = CFBridgingRelease(target);
    if (CVPixelBufferLockBaseAddress(target, 0) != kCVReturnSuccess) return CRASTU_MEDIA_FAILED;
    crastu_pixels_write(rgba, width, height, CVPixelBufferGetBaseAddressOfPlane(target, 0),
                        CVPixelBufferGetBytesPerRowOfPlane(target, 0), CVPixelBufferGetBaseAddressOfPlane(target, 1),
                        CVPixelBufferGetBytesPerRowOfPlane(target, 1));
    CVPixelBufferUnlockBaseAddress(target, 0);
    tag709(target);
    [pictures addObject:kept];
    frames++;
    NSUInteger most = [self mostPictures];
    longestLine = MAX(longestLine, pictures.count);
    line = MAX(line, kFramesInLine);
    return [self waitWhile:^BOOL {
        NSUInteger waiting = self->pictures.count;
        if (waiting < self->line) return NO;
        // Without sound there is nobody else to wait for.
        if (self->sound != nil && self->line < most && self->stalled >= kBusy) {
            self->line = MIN(self->line * 2, most);
            return NO;
        }
        return YES;
    }];
}

- (int32_t)addSound:(const float *)values frames:(size_t)count {
    if (soundOver) return CRASTU_MEDIA_BEHIND;
    size_t bytes = count * 2 * sizeof(float);
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef sample = NULL;
    OSStatus made = -1;
    if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, bytes, kCFAllocatorDefault, NULL, 0, bytes,
                                           kCMBlockBufferAssureMemoryNowFlag, &block) == kCMBlockBufferNoErr &&
        CMBlockBufferReplaceDataBytes(values, block, 0, bytes) == kCMBlockBufferNoErr) {
        made = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            kCFAllocatorDefault, block, soundFormat, (CMItemCount)count, CMTimeMake(samples, (int32_t)rate), NULL, &sample);
    }
    if (block != NULL) CFRelease(block);
    if (made != noErr || sample == NULL) return CRASTU_MEDIA_FAILED;
    [sounds addObject:CFBridgingRelease(sample)];
    samples += (int64_t)count;
    return [self waitWhile:^BOOL {
        if (self->sounds.count == 0) return NO;
        CMTime first = CMSampleBufferGetPresentationTimeStamp((__bridge CMSampleBufferRef)self->sounds[0]);
        return [self heard] - CMTimeGetSeconds(first) > kSoundInLine;
    }];
}

- (int32_t)finish {
    if (writer.status != AVAssetWriterStatusWriting) return crastuStatus(writer.error);
    if (frames == 0) return CRASTU_MEDIA_FAILED;
    // An input that has nothing left ends at once, so that the other does not wait for it.
    crastuTrace("%.2f s of picture, %.2f s of sound, at most %lu pictures in line", [self seen], [self heard],
                (unsigned long)longestLine);
    int32_t status = [self waitWhile:^BOOL {
        if (!self->pictureOver && self->pictures.count == 0) {
            self->pictureOver = YES;
            [self->picture markAsFinished];
        }
        if (self->sound != nil && !self->soundOver && self->sounds.count == 0) {
            self->soundOver = YES;
            [self->sound markAsFinished];
        }
        return self->pictures.count > 0 || self->sounds.count > 0;
    }];
    if (status != CRASTU_MEDIA_OK) return status;
    // The last picture stays for a whole frame, and sound that is longer stays whole.
    CMTime end = CMTimeMake(frames * fpsDen, (int32_t)fpsNum);
    if (sound != nil) end = CMTimeMaximum(end, CMTimeMake(samples, (int32_t)rate));
    [writer endSessionAtSourceTime:end];
    return crastuFinishWriting(writer);
}

@end

void *crastu_media_create(const uint8_t *path, size_t path_len, uint32_t width, uint32_t height, uint32_t fps_num,
                          uint32_t fps_den, uint32_t bits_per_second, uint32_t audio_rate, int32_t *status) {
    __block CrastuWriter *writer = nil;
    *status = crastuGuard(^int32_t {
        NSURL *url = crastuURL(path, path_len);
        if (url == nil) return CRASTU_MEDIA_FAILED;
        if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) return CRASTU_MEDIA_EXISTS;
        writer = [[CrastuWriter alloc] init];
        writer->width = width;
        writer->height = height;
        writer->fpsNum = fps_num;
        writer->fpsDen = fps_den;
        writer->rate = audio_rate;
        return [writer startAt:url bits:bits_per_second];
    });
    return crastuHandle(writer, *status);
}

int32_t crastu_media_write_frame(void *writer, const uint8_t *rgba, size_t rgba_len) {
    return crastuGuard(^int32_t {
        CrastuWriter *own = (__bridge CrastuWriter *)writer;
        if (rgba_len != (size_t)own->width * own->height * 4) return CRASTU_MEDIA_FAILED;
        return [own addFrame:rgba];
    });
}

int32_t crastu_media_write_audio(void *writer, const float *samples, size_t count) {
    return crastuGuard(^int32_t {
        CrastuWriter *own = (__bridge CrastuWriter *)writer;
        if (own->sound == nil || count % 2 != 0) return CRASTU_MEDIA_FAILED;
        return count == 0 ? CRASTU_MEDIA_OK : [own addSound:samples frames:count / 2];
    });
}

int32_t crastu_media_finish(void *writer) {
    return crastuGuard(^int32_t {
        return [(__bridge CrastuWriter *)writer finish];
    });
}
