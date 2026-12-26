#ifndef ASTRA_SOUNDPAD_H
#define ASTRA_SOUNDPAD_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// AstraGram's soundpad: one sound at a time, mixed into the microphone of the running call (everyone hears it) and into
// the call's playout (so does the user). Process-wide. Play and Stop are called from the app, the two mixing functions
// from the call's audio threads: those never wait, allocate or free.

// Starts a mono sound (copied) and replaces the one playing now. `volume` is 0...1. False when out of memory or empty.
bool AstraSoundpadPlay(const int16_t *samples, size_t count, double sampleRate, float volume);
// Also called when a call's audio device starts and stops, so that a sound never carries over to the next call.
void AstraSoundpadStop(void);
// The sound playing now, if any, changes its volume.
void AstraSoundpadSetVolume(float volume);

// True while the microphone has more of the sound to send.
bool AstraSoundpadHasCapture(void);
// Add the sound to interleaved samples, in every channel, without overflow.
void AstraSoundpadMixCapture(int16_t *samples, size_t frames, size_t channels, double sampleRate);
void AstraSoundpadMixPlayout(int16_t *samples, size_t frames, size_t channels, double sampleRate);

// The built-in sounds, computed here: nothing is recorded, so nobody else holds rights to them. Mono at 48 kHz.
enum {
    AstraSoundpadBuiltInDrums = 0,
    AstraSoundpadBuiltInHorn = 1,
    AstraSoundpadBuiltInApplause = 2,
    AstraSoundpadBuiltInFail = 3,
    AstraSoundpadBuiltInCrickets = 4,
    AstraSoundpadBuiltInBell = 5,
    AstraSoundpadBuiltInCount = 6
};
#define ASTRA_SOUNDPAD_SAMPLE_RATE 48000

// The length of a built-in sound in samples; 0 for an unknown one.
size_t AstraSoundpadBuiltInLength(int sound);
// Writes all of it to `samples`, which has room for AstraSoundpadBuiltInLength(sound). False when out of memory.
bool AstraSoundpadBuiltInRender(int sound, int16_t *samples);

#ifdef __cplusplus
}
#endif

#endif
