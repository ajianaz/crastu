// An intra-only copy of a file: ProRes 422 Proxy with AAC sound, in a QuickTime file. The pictures
// stay in the decoder's buffers, and the encoder scales them.
#import "common.h"

#include <unistd.h>

static const CFTimeInterval kStepSeconds = 0.1;
// Without any input taking data for this long, something is stuck.
static const CFTimeInterval kStuckSeconds = 30.0;

// One track on its way from the source to the target.
@interface CrastuLane : NSObject {
@public
    AVAssetReaderTrackOutput *output;
    AVAssetWriterInput *input;
    uint32_t matrix; // for pictures that name none, 0 for sound
    BOOL done;
}
@end

@implementation CrastuLane
@end

@interface CrastuCopy : CrastuMedia {
@public
    AVAssetReader *reader;
    AVAssetWriter *writer;
    NSMutableArray<CrastuLane *> *lanes;
    CMTime duration;
    CMTime reached;
}
@end

// The encoder follows these tags, and a small copy without them would be read as BT.601.
static void tagPicture(CMSampleBufferRef sample, uint32_t matrix) {
    CVImageBufferRef picture = CMSampleBufferGetImageBuffer(sample);
    if (picture == NULL) return;
    CFTypeRef named = CVBufferCopyAttachment(picture, kCVImageBufferYCbCrMatrixKey, NULL);
    if (named != NULL) {
        CFRelease(named);
        return;
    }
    CFStringRef name = kCVImageBufferYCbCrMatrix_ITU_R_709_2;
    if (matrix == CRASTU_MATRIX_601) name = kCVImageBufferYCbCrMatrix_ITU_R_601_4;
    if (matrix == CRASTU_MATRIX_2020) name = kCVImageBufferYCbCrMatrix_ITU_R_2020;
    CVBufferSetAttachment(picture, kCVImageBufferYCbCrMatrixKey, name, kCVAttachmentMode_ShouldPropagate);
}

// The turn of the source, for a picture stored in another size.
static CGAffineTransform turnFor(uint32_t rotation, uint32_t width, uint32_t height) {
    if (rotation == 90) return CGAffineTransformMake(0, 1, -1, 0, height, 0);
    if (rotation == 180) return CGAffineTransformMake(-1, 0, 0, -1, width, height);
    if (rotation == 270) return CGAffineTransformMake(0, -1, 1, 0, 0, width);
    return CGAffineTransformIdentity;
}

@implementation CrastuCopy

- (void)cancel {
    [reader cancelReading];
    if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
}

- (int32_t)addTrack:(AVAssetTrack *)track read:(NSDictionary *)reading write:(NSDictionary *)writing matrix:(uint32_t)matrix {
    CrastuLane *lane = [[CrastuLane alloc] init];
    lane->matrix = matrix;
    lane->output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:reading];
    lane->output.alwaysCopiesSampleData = NO;
    lane->input = [AVAssetWriterInput assetWriterInputWithMediaType:track.mediaType outputSettings:writing];
    lane->input.expectsMediaDataInRealTime = NO;
    if (matrix != CRASTU_MATRIX_UNKNOWN) {
        if (track.naturalTimeScale > 0) lane->input.mediaTimeScale = track.naturalTimeScale;
    }
    if (![reader canAddOutput:lane->output] || ![writer canAddInput:lane->input]) return CRASTU_MEDIA_UNSUPPORTED;
    [reader addOutput:lane->output];
    [writer addInput:lane->input];
    [lanes addObject:lane];
    return CRASTU_MEDIA_OK;
}

- (int32_t)openFrom:(AVURLAsset *)asset to:(NSURL *)url width:(uint32_t)width height:(uint32_t)height matrix:(uint32_t)matrix {
    AVAssetTrack *picture = crastuTrack(asset, AVMediaTypeVideo);
    if (picture == nil || !picture.isDecodable) return CRASTU_MEDIA_UNSUPPORTED;
    NSError *error = nil;
    reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    if (reader == nil) return crastuStatus(error);
    writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeQuickTimeMovie error:&error];
    if (writer == nil) return crastuStatus(error);
    lanes = [NSMutableArray array];
    duration = asset.duration;
    reached = kCMTimeZero;
    uint32_t rotation = crastuRotation(picture);
    BOOL sideways = rotation == 90 || rotation == 270;
    uint32_t across = sideways ? height : width, down = sideways ? width : height;
    int32_t status = [self addTrack:picture
                               read:@{
                                   (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey :
                                       @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                                   (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey : @{},
                               }
                              write:@{
                                  AVVideoCodecKey : AVVideoCodecTypeAppleProRes422Proxy,
                                  AVVideoWidthKey : @(across),
                                  AVVideoHeightKey : @(down),
                                  AVVideoScalingModeKey : AVVideoScalingModeResize,
                              }
                             matrix:matrix != CRASTU_MATRIX_UNKNOWN ? matrix : CRASTU_MATRIX_709];
    if (status != CRASTU_MEDIA_OK) return status;
    lanes[0]->input.transform = turnFor(rotation, across, down);
    AVAssetTrack *sound = crastuTrack(asset, AVMediaTypeAudio);
    if (sound == nil) return CRASTU_MEDIA_OK;
    if (!sound.isDecodable) return CRASTU_MEDIA_UNSUPPORTED;
    const AudioStreamBasicDescription *format = CMAudioFormatDescriptionGetStreamBasicDescription(crastuFormat(sound));
    uint32_t rate = format != NULL && format->mSampleRate == 44100.0 ? 44100 : 48000;
    return [self addTrack:sound read:crastuFloatSettings(rate, 2) write:crastuAACSettings(rate) matrix:CRASTU_MATRIX_UNKNOWN];
}

- (int32_t)start {
    if (![reader startReading]) return crastuStatus(reader.error);
    if (![writer startWriting]) return crastuStatus(writer.error);
    [writer startSessionAtSourceTime:kCMTimeZero];
    return CRASTU_MEDIA_OK;
}

// Moves one sample of a track that has room for it. `moved` tells whether there was one.
- (int32_t)move:(CrastuLane *)lane moved:(BOOL *)moved {
    if (lane->done || !lane->input.isReadyForMoreMediaData) return CRASTU_MEDIA_OK;
    *moved = YES;
    CMSampleBufferRef sample = [lane->output copyNextSampleBuffer];
    if (sample == NULL) {
        if (reader.status == AVAssetReaderStatusFailed) return crastuStatus(reader.error);
        [lane->input markAsFinished];
        lane->done = YES;
        return CRASTU_MEDIA_OK;
    }
    BOOL taken = YES;
    if (CMSampleBufferGetNumSamples(sample) > 0) {
        if (lane->matrix != CRASTU_MATRIX_UNKNOWN) tagPicture(sample, lane->matrix);
        CMTime at = CMSampleBufferGetPresentationTimeStamp(sample);
        if (CMTIME_IS_NUMERIC(at)) reached = CMTimeMaximum(reached, at);
        taken = [lane->input appendSampleBuffer:sample];
    }
    CFRelease(sample);
    return taken ? CRASTU_MEDIA_OK : crastuStatus(writer.error);
}

- (int32_t)step:(float *)share {
    if (writer.status == AVAssetWriterStatusUnknown) {
        int32_t status = [self start];
        if (status != CRASTU_MEDIA_OK) return status;
    }
    NSDate *began = [NSDate date];
    NSDate *lastMove = began;
    while (-began.timeIntervalSinceNow < kStepSeconds || lastMove == began) {
        BOOL moved = NO, open = NO;
        for (CrastuLane *lane in lanes) {
            int32_t status = [self move:lane moved:&moved];
            if (status != CRASTU_MEDIA_OK) return status;
            open = open || !lane->done;
        }
        if (!open) {
            if (reader.status != AVAssetReaderStatusCompleted) return crastuStatus(reader.error);
            if (CMTIME_IS_NUMERIC(duration)) [writer endSessionAtSourceTime:duration];
            int32_t status = crastuFinishWriting(writer);
            return status == CRASTU_MEDIA_OK ? CRASTU_MEDIA_END : status;
        }
        if (moved) {
            lastMove = [NSDate date];
            continue;
        }
        if (writer.status == AVAssetWriterStatusFailed) return crastuStatus(writer.error);
        if (-lastMove.timeIntervalSinceNow > kStuckSeconds) return CRASTU_MEDIA_FAILED;
        usleep(1000);
    }
    double whole = CMTimeGetSeconds(duration);
    *share = whole > 0.0 ? (float)(CMTimeGetSeconds(reached) / whole) : 0.0f;
    return CRASTU_MEDIA_OK;
}

@end

void *crastu_media_open_copy(const uint8_t *source, size_t source_len, const uint8_t *target, size_t target_len,
                             uint32_t width, uint32_t height, uint32_t matrix, int32_t *status) {
    __block CrastuCopy *copy = nil;
    *status = crastuGuard(^int32_t {
        int32_t opened = CRASTU_MEDIA_OK;
        AVURLAsset *asset = crastuAsset(source, source_len, &opened);
        if (asset == nil) return opened;
        NSURL *url = crastuURL(target, target_len);
        if (url == nil) return CRASTU_MEDIA_FAILED;
        if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) return CRASTU_MEDIA_EXISTS;
        copy = [[CrastuCopy alloc] init];
        return [copy openFrom:asset to:url width:width height:height matrix:matrix];
    });
    return crastuHandle(copy, *status);
}

int32_t crastu_media_copy_step(void *copy, float *share) {
    *share = 0.0f;
    return crastuGuard(^int32_t {
        return [(__bridge CrastuCopy *)copy step:share];
    });
}
