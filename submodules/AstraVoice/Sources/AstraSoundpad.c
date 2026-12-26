#include <AstraVoice/AstraSoundpad.h>

#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int16_t *samples;
    size_t count;
    double sampleRate;
    double capturePosition;
    double playoutPosition;
} AstraSoundpadClip;

// Held for a pointer swap by the app and for one buffer by an audio thread. An audio thread only tries it: while the app
// swaps the sound, that buffer (10 ms) goes without it. Capture and playout may run on two threads, so each has its lock.
static pthread_mutex_t captureLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t playoutLock = PTHREAD_MUTEX_INITIALIZER;
static AstraSoundpadClip *currentClip = NULL;
static _Atomic bool captureActive = false;
static _Atomic bool playoutActive = false;
static _Atomic float currentVolume = 0.0f;

static float clampedVolume(float volume) {
    // Written so that NaN gives 0.
    return volume > 0.0f ? (volume < 1.0f ? volume : 1.0f) : 0.0f;
}

static void replaceClip(AstraSoundpadClip *clip) {
    pthread_mutex_lock(&captureLock);
    pthread_mutex_lock(&playoutLock);
    AstraSoundpadClip *previous = currentClip;
    currentClip = clip;
    atomic_store(&captureActive, clip != NULL);
    atomic_store(&playoutActive, clip != NULL);
    pthread_mutex_unlock(&playoutLock);
    pthread_mutex_unlock(&captureLock);
    if (previous != NULL) {
        free(previous->samples);
        free(previous);
    }
}

bool AstraSoundpadPlay(const int16_t *samples, size_t count, double sampleRate, float volume) {
    if (samples == NULL || count == 0 || !(sampleRate >= 8000.0 && sampleRate <= 192000.0)) {
        return false;
    }
    AstraSoundpadClip *clip = calloc(1, sizeof(AstraSoundpadClip));
    int16_t *copy = malloc(count * sizeof(int16_t));
    if (clip == NULL || copy == NULL) {
        free(clip);
        free(copy);
        return false;
    }
    memcpy(copy, samples, count * sizeof(int16_t));
    clip->samples = copy;
    clip->count = count;
    clip->sampleRate = sampleRate;
    atomic_store(&currentVolume, clampedVolume(volume));
    replaceClip(clip);
    return true;
}

void AstraSoundpadStop(void) {
    replaceClip(NULL);
}

void AstraSoundpadSetVolume(float volume) {
    atomic_store(&currentVolume, clampedVolume(volume));
}

bool AstraSoundpadHasCapture(void) {
    return atomic_load(&captureActive);
}

static bool mixClip(const AstraSoundpadClip *clip, double *position, int16_t *samples, size_t frames, size_t channels, double sampleRate) {
    const float volume = atomic_load(&currentVolume);
    const double step = clip->sampleRate / sampleRate;
    double at = *position;
    size_t i = 0;
    for (; i < frames; i++) {
        const size_t index = (size_t)at;
        if (index >= clip->count) {
            break;
        }
        const float a = clip->samples[index];
        const float b = index + 1 < clip->count ? clip->samples[index + 1] : 0.0f;
        const int32_t value = (int32_t)((a + (b - a) * (float)(at - (double)index)) * volume);
        for (size_t c = 0; c < channels; c++) {
            const int32_t sum = (int32_t)samples[i * channels + c] + value;
            samples[i * channels + c] = (int16_t)(sum > INT16_MAX ? INT16_MAX : (sum < INT16_MIN ? INT16_MIN : sum));
        }
        at += step;
    }
    *position = at;
    return (size_t)at < clip->count;
}

static bool isValidFormat(const int16_t *samples, size_t frames, size_t channels, double sampleRate) {
    return samples != NULL && frames != 0 && channels != 0 && sampleRate >= 8000.0 && sampleRate <= 192000.0;
}

void AstraSoundpadMixCapture(int16_t *samples, size_t frames, size_t channels, double sampleRate) {
    if (!atomic_load(&captureActive) || !isValidFormat(samples, frames, channels, sampleRate) || pthread_mutex_trylock(&captureLock) != 0) {
        return;
    }
    if (currentClip != NULL && !mixClip(currentClip, &currentClip->capturePosition, samples, frames, channels, sampleRate)) {
        atomic_store(&captureActive, false);
    }
    pthread_mutex_unlock(&captureLock);
}

void AstraSoundpadMixPlayout(int16_t *samples, size_t frames, size_t channels, double sampleRate) {
    if (!atomic_load(&playoutActive) || !isValidFormat(samples, frames, channels, sampleRate) || pthread_mutex_trylock(&playoutLock) != 0) {
        return;
    }
    if (currentClip != NULL && !mixClip(currentClip, &currentClip->playoutPosition, samples, frames, channels, sampleRate)) {
        atomic_store(&playoutActive, false);
    }
    pthread_mutex_unlock(&playoutLock);
}
