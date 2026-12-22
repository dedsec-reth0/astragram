#ifndef ASTRA_VOICE_DSP_H
#define ASTRA_VOICE_DSP_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// AstraGram's voice changer: one streaming effect for the microphone of calls, voice messages and round videos.
// The values are stored in AstraGramSettings.voiceEffect: do not renumber.
enum {
    AstraVoiceEffectNone = 0,
    AstraVoiceEffectHigher = 1,
    AstraVoiceEffectLower = 2,
    AstraVoiceEffectHelium = 3,
    AstraVoiceEffectMonster = 4,
    AstraVoiceEffectRobot = 5
};

// The effects in use now. Process-wide, set from the app's settings, read from audio threads.
void AstraVoiceSetEffects(int callEffect, int recordingEffect);
int AstraVoiceCallEffect(void);
int AstraVoiceRecordingEffect(void);

typedef struct AstraVoiceChanger AstraVoiceChanger;

// One per audio stream, used from one thread at a time. NULL when out of memory.
AstraVoiceChanger *AstraVoiceChangerCreate(void);
void AstraVoiceChangerFree(AstraVoiceChanger *changer);

// Changes interleaved samples in place, as many out as in, delayed by up to about 30 ms. Several channels are mixed to
// one voice. AstraVoiceEffectNone, or a format out of range, leaves the samples as they are, without a delay.
void AstraVoiceChangerProcessInt16(AstraVoiceChanger *changer, int effect, int16_t *samples, size_t frames, size_t channels, double sampleRate);
void AstraVoiceChangerProcessFloat(AstraVoiceChanger *changer, int effect, float *samples, size_t frames, size_t channels, double sampleRate);

#ifdef __cplusplus
}
#endif

#endif
