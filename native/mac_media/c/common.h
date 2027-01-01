// What the Objective-C files of this package share. Compiled with ARC.
#import <AVFoundation/AVFoundation.h>
#import <CoreAudio/CoreAudioTypes.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#include "mac_media.h"
#include "pixels.h"

// What a handle points to.
@interface CrastuMedia : NSObject
// Stops the work. Called once, before the object goes.
- (void)cancel;
@end

// Runs `body`, and answers CRASTU_MEDIA_FAILED when Apple's code throws.
int32_t crastuGuard(int32_t (^body)(void));
// The object as a handle that owns it, or NULL when `status` is not CRASTU_MEDIA_OK.
void *crastuHandle(CrastuMedia *object, int32_t status);

NSURL *crastuURL(const uint8_t *path, size_t length);
// The file with its tracks known, or nil and `status`.
AVURLAsset *crastuAsset(const uint8_t *path, size_t length, int32_t *status);
// Our number for an error of a reader or writer.
int32_t crastuStatus(NSError *error);

// For a run that is looked into: a line to the standard error when CRASTU_MEDIA_TRACE is set. Numbers
// only, never a path.
void crastuTrace(const char *format, ...) __attribute__((format(printf, 1, 2)));

AVAssetTrack *crastuTrack(AVAsset *asset, AVMediaType type);
CMFormatDescriptionRef crastuFormat(AVAssetTrack *track);
// Clockwise degrees that turn the stored picture into the one shown.
uint32_t crastuRotation(AVAssetTrack *track);
// A CRASTU_MATRIX for the name the frameworks use, 0 when it is another one or missing.
uint32_t crastuMatrix(CFTypeRef name);
// A CRASTU_PRIMARIES and a CRASTU_TRANSFER in the same way.
uint32_t crastuPrimaries(CFTypeRef name);
uint32_t crastuTransfer(CFTypeRef name);
int64_t crastuMicroseconds(CMTime time);

// Settings for sound as interleaved 32-bit floats.
NSDictionary *crastuFloatSettings(uint32_t rate, uint32_t channels);
NSDictionary *crastuAACSettings(uint32_t rate);
// Waits until `writer` has completed its file.
int32_t crastuFinishWriting(AVAssetWriter *writer);
