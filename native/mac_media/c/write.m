// Writing a file from pixels and samples: H.264 in MP4, or ProRes 422 Proxy in a QuickTime file.
#import "common.h"

#include <unistd.h>

// How long an input may refuse more, in milliseconds. It does when the encoder is busy, for moments,
// and when the other input lags behind, until that one has more or is marked as finished.
static const int kWaits = 10000;
static const int kWaitsForOther = 500;
// The other input is late only by this much.
static const double kLateSeconds = 0.5;

@interface CrastuWriter : CrastuMedia {
@public
    AVAssetWriter *writer;
    AVAssetWriterInput *picture;
    AVAssetWriterInputPixelBufferAdaptor *adaptor;
    AVAssetWriterInput *sound; // nil without sound
    CMAudioFormatDescriptionRef soundFormat;
    uint32_t width, height, fpsNum, fpsDen, rate;
    int64_t frames;  // written so far
    int64_t samples; // frames of sound written so far
    BOOL pictureOver, soundOver;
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

- (int32_t)waitFor:(AVAssetWriterInput *)input {
    for (int i = 0; i < kWaits; i++) {
        if (writer.status != AVAssetWriterStatusWriting) return crastuStatus(writer.error);
        if (input.isReadyForMoreMediaData) return CRASTU_MEDIA_OK;
        if (i == kWaitsForOther) [self endTheOther:input];
        usleep(1000);
    }
    return CRASTU_MEDIA_FAILED;
}

// Sound may end before the picture does, and the other way round. The writer would wait for more.
- (void)endTheOther:(AVAssetWriterInput *)input {
    if (sound == nil) return;
    double seen = (double)frames * fpsDen / fpsNum, heard = (double)samples / rate;
    if (input == picture && !soundOver && heard + kLateSeconds < seen) {
        soundOver = YES;
        [sound markAsFinished];
    }
    if (input == sound && !pictureOver && seen + kLateSeconds < heard) {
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
    writer = [AVAssetWriter assetWriterWithURL:url
                                      fileType:bitsPerSecond > 0 ? AVFileTypeMPEG4 : AVFileTypeQuickTimeMovie
                                         error:&error];
    if (writer == nil) return crastuStatus(error);
    picture = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
                                                 outputSettings:[self pictureSettings:bitsPerSecond]];
    picture.expectsMediaDataInRealTime = NO;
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
    int32_t status = [self waitFor:picture];
    if (status != CRASTU_MEDIA_OK) return status;
    CVPixelBufferRef target = NULL;
    if (adaptor.pixelBufferPool == NULL ||
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &target) != kCVReturnSuccess) {
        return CRASTU_MEDIA_FAILED;
    }
    status = CRASTU_MEDIA_FAILED;
    if (CVPixelBufferLockBaseAddress(target, 0) == kCVReturnSuccess) {
        crastu_pixels_write(rgba, width, height, CVPixelBufferGetBaseAddressOfPlane(target, 0),
                            CVPixelBufferGetBytesPerRowOfPlane(target, 0), CVPixelBufferGetBaseAddressOfPlane(target, 1),
                            CVPixelBufferGetBytesPerRowOfPlane(target, 1));
        CVPixelBufferUnlockBaseAddress(target, 0);
        tag709(target);
        CMTime at = CMTimeMake(frames * fpsDen, (int32_t)fpsNum);
        status = [adaptor appendPixelBuffer:target withPresentationTime:at] ? CRASTU_MEDIA_OK : crastuStatus(writer.error);
    }
    CVPixelBufferRelease(target);
    if (status == CRASTU_MEDIA_OK) frames++;
    return status;
}

- (int32_t)addSound:(const float *)values frames:(size_t)count {
    if (soundOver) return CRASTU_MEDIA_BEHIND;
    int32_t status = [self waitFor:sound];
    if (status != CRASTU_MEDIA_OK) return status;
    size_t bytes = count * 2 * sizeof(float);
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef sample = NULL;
    status = CRASTU_MEDIA_FAILED;
    if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, bytes, kCFAllocatorDefault, NULL, 0, bytes,
                                           kCMBlockBufferAssureMemoryNowFlag, &block) == kCMBlockBufferNoErr &&
        CMBlockBufferReplaceDataBytes(values, block, 0, bytes) == kCMBlockBufferNoErr &&
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(kCFAllocatorDefault, block, soundFormat, (CMItemCount)count,
                                                             CMTimeMake(samples, (int32_t)rate), NULL, &sample) == noErr) {
        status = [sound appendSampleBuffer:sample] ? CRASTU_MEDIA_OK : crastuStatus(writer.error);
    }
    if (sample != NULL) CFRelease(sample);
    if (block != NULL) CFRelease(block);
    if (status == CRASTU_MEDIA_OK) samples += (int64_t)count;
    return status;
}

- (int32_t)finish {
    if (writer.status != AVAssetWriterStatusWriting) return crastuStatus(writer.error);
    if (frames == 0) return CRASTU_MEDIA_FAILED;
    if (!pictureOver) [picture markAsFinished];
    if (!soundOver) [sound markAsFinished];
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
