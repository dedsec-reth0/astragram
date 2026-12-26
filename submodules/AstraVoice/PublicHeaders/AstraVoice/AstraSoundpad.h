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

// The rate the app keeps its sounds at.
#define ASTRA_SOUNDPAD_SAMPLE_RATE 48000

#ifdef __cplusplus
}
#endif

#endif
