#ifndef ASTRA_VOICE_PROCESSOR_H
#define ASTRA_VOICE_PROCESSOR_H

#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

#import <AstraVoice/AstraVoiceDSP.h>

NS_ASSUME_NONNULL_BEGIN

/// The voice changer of one recording (a voice message or a round video), with the effect chosen for recordings now.
/// Used from one queue at a time.
@interface AstraVoiceProcessor : NSObject

/// Changes interleaved 16-bit samples in place; leaves them alone when the voice changer is off.
- (void)processInt16Samples:(int16_t *)samples frames:(NSInteger)frames channels:(NSInteger)channels sampleRate:(double)sampleRate NS_SWIFT_NAME(processInt16Samples(_:frames:channels:sampleRate:));

/// A copy of the audio buffer with the voice changed and the same timing. Nil when there is nothing to change (the voice
/// changer is off, or the format is not interleaved PCM): use the original then.
- (nullable CMSampleBufferRef)copyProcessedSampleBuffer:(CMSampleBufferRef)sampleBuffer CF_RETURNS_RETAINED NS_SWIFT_NAME(copyProcessedSampleBuffer(_:));

@end

NS_ASSUME_NONNULL_END

#endif
