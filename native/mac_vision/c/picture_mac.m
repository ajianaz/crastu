/* Faces and text in one picture, with Vision. ARC only. */
#include "mac_vision.h"

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <Vision/Vision.h>
#include <string.h>

#if !__has_feature(objc_arc)
#error "picture_mac.m must be compiled with -fobjc-arc"
#endif

/* The picture, with its own copy of the pixels, or NULL. The caller releases it. */
static CGImageRef create_image(uint32_t width, uint32_t height, const uint8_t *rgba, size_t len) {
    CGImageRef image = NULL;
    CFDataRef data = CFDataCreate(NULL, rgba, (CFIndex)len);
    CGDataProviderRef provider = data != NULL ? CGDataProviderCreateWithCFData(data) : NULL;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (provider != NULL && space != NULL) {
        image = CGImageCreate(width, height, 8, 32, (size_t)width * 4, space,
                              (CGBitmapInfo)kCGImageAlphaNoneSkipLast, provider, NULL, false, kCGRenderingIntentDefault);
    }
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    if (data != NULL) CFRelease(data);
    return image;
}

/* Runs one request on the picture and waits for it. Returns 0 or a failure. */
static int64_t perform(VNRequest *request, uint32_t width, uint32_t height, const uint8_t *rgba, size_t len) {
    if (rgba == NULL || width == 0 || height == 0 || len != (uint64_t)width * height * 4) return CRASTU_SENSE_BAD_INPUT;
    CGImageRef image = create_image(width, height, rgba, len);
    if (image == NULL) return CRASTU_SENSE_FAILED;
    int64_t result = CRASTU_SENSE_FAILED;
    @try {
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
        NSError *error = nil;
        if ([handler performRequests:@[ request ] error:&error]) result = 0;
    } @finally {
        CGImageRelease(image);
    }
    return result;
}

static void write_box(CGRect r, float *out) {
    out[0] = (float)r.origin.x;
    out[1] = (float)r.origin.y;
    out[2] = (float)r.size.width;
    out[3] = (float)r.size.height;
}

int64_t crastu_sense_faces(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap) {
    @autoreleasepool {
        @try {
            VNDetectFaceRectanglesRequest *request = [[VNDetectFaceRectanglesRequest alloc] init];
            int64_t failure = perform(request, width, height, rgba, rgba_len);
            if (failure != 0) return failure;
            int64_t count = 0;
            for (VNFaceObservation *face in request.results) {
                if ((size_t)(count + 1) * 4 > boxes_cap) break;
                write_box(face.boundingBox, boxes + count * 4);
                count++;
            }
            return count;
        } @catch (NSException *exception) {
            (void)exception;
            return CRASTU_SENSE_FAILED;
        }
    }
}

int64_t crastu_sense_texts(uint32_t width, uint32_t height, const uint8_t *rgba, size_t rgba_len, float *boxes,
                           size_t boxes_cap, uint8_t *text, size_t text_cap) {
    @autoreleasepool {
        @try {
            VNRecognizeTextRequest *request = [[VNRecognizeTextRequest alloc] init];
            request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
            request.usesLanguageCorrection = YES;
            request.automaticallyDetectsLanguage = YES;
            int64_t failure = perform(request, width, height, rgba, rgba_len);
            if (failure != 0) return failure;
            int64_t count = 0;
            size_t used = 0;
            for (VNRecognizedTextObservation *line in request.results) {
                NSString *string = [line topCandidates:1].firstObject.string;
                const char *utf8 = string.UTF8String;
                if (utf8 == NULL) continue;
                size_t len = strlen(utf8) + 1;
                if ((size_t)(count + 1) * 4 > boxes_cap || len > text_cap - used) break;
                memcpy(text + used, utf8, len);
                used += len;
                write_box(line.boundingBox, boxes + count * 4);
                count++;
            }
            return count;
        } @catch (NSException *exception) {
            (void)exception;
            return CRASTU_SENSE_FAILED;
        }
    }
}
