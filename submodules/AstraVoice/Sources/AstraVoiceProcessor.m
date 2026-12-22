#import <AstraVoice/AstraVoiceProcessor.h>

#import <CoreAudio/CoreAudioTypes.h>

@interface AstraVoiceProcessor () {
    AstraVoiceChanger *_changer;
}

@end

@implementation AstraVoiceProcessor

- (instancetype)init {
    self = [super init];
    if (self != nil) {
        _changer = AstraVoiceChangerCreate();
    }
    return self;
}

- (void)dealloc {
    AstraVoiceChangerFree(_changer);
}

- (void)processInt16Samples:(int16_t *)samples frames:(NSInteger)frames channels:(NSInteger)channels sampleRate:(double)sampleRate {
    if (frames <= 0 || channels <= 0) {
        return;
    }
    AstraVoiceChangerProcessInt16(_changer, AstraVoiceRecordingEffect(), samples, (size_t)frames, (size_t)channels, sampleRate);
}

- (nullable CMSampleBufferRef)copyProcessedSampleBuffer:(CMSampleBufferRef)sampleBuffer {
    int effect = AstraVoiceRecordingEffect();
    if (effect == AstraVoiceEffectNone) {
        // Lets the changer forget the voice before the pause.
        AstraVoiceChangerProcessInt16(_changer, effect, NULL, 0, 1, 48000.0);
        return NULL;
    }

    CMFormatDescriptionRef formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer);
    CMBlockBufferRef sourceBuffer = CMSampleBufferGetDataBuffer(sampleBuffer);
    if (formatDescription == NULL || sourceBuffer == NULL || CMFormatDescriptionGetMediaType(formatDescription) != kCMMediaType_Audio) {
        return NULL;
    }
    const AudioStreamBasicDescription *format = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription);
    if (format == NULL || format->mFormatID != kAudioFormatLinearPCM || (format->mFormatFlags & kAudioFormatFlagIsBigEndian) != 0 || format->mChannelsPerFrame == 0) {
        return NULL;
    }
    if ((format->mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0 && format->mChannelsPerFrame != 1) {
        return NULL;
    }
    bool isFloat = (format->mFormatFlags & kAudioFormatFlagIsFloat) != 0 && format->mBitsPerChannel == 32;
    bool isInt16 = (format->mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0 && format->mBitsPerChannel == 16;
    size_t bytesPerFrame = (isFloat ? 4 : 2) * format->mChannelsPerFrame;
    if ((!isFloat && !isInt16) || format->mBytesPerFrame != bytesPerFrame) {
        return NULL;
    }

    CMItemCount frames = CMSampleBufferGetNumSamples(sampleBuffer);
    size_t length = (size_t)frames * bytesPerFrame;
    if (frames <= 0 || CMBlockBufferGetDataLength(sourceBuffer) < length) {
        return NULL;
    }

    CMBlockBufferRef buffer = NULL;
    if (CMBlockBufferCreateContiguous(kCFAllocatorDefault, sourceBuffer, kCFAllocatorDefault, NULL, 0, length, kCMBlockBufferAlwaysCopyDataFlag, &buffer) != kCMBlockBufferNoErr || buffer == NULL) {
        return NULL;
    }
    char *data = NULL;
    size_t contiguousLength = 0;
    if (CMBlockBufferGetDataPointer(buffer, 0, &contiguousLength, NULL, &data) != kCMBlockBufferNoErr || data == NULL || contiguousLength < length) {
        CFRelease(buffer);
        return NULL;
    }
    if (isFloat) {
        AstraVoiceChangerProcessFloat(_changer, effect, (float *)data, (size_t)frames, format->mChannelsPerFrame, format->mSampleRate);
    } else {
        AstraVoiceChangerProcessInt16(_changer, effect, (int16_t *)data, (size_t)frames, format->mChannelsPerFrame, format->mSampleRate);
    }

    CMSampleBufferRef result = NULL;
    OSStatus status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(kCFAllocatorDefault, buffer, formatDescription, frames, CMSampleBufferGetPresentationTimeStamp(sampleBuffer), NULL, &result);
    CFRelease(buffer);
    if (status != noErr || result == NULL) {
        return NULL;
    }
    CMPropagateAttachments(sampleBuffer, result);
    return result;
}

@end
