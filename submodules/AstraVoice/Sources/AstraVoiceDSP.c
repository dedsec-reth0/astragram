#include <AstraVoice/AstraVoiceDSP.h>

#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// Pitch: a delay line whose read head runs faster or slower than the write head. When the head gets too close or too
// far, it jumps by the lag at which the voice repeats best (normalized cross-correlation) and crossfades, so whole
// periods are repeated or skipped and the length of the stream does not change.

#define RING_SIZE 16384
#define RING_MASK (RING_SIZE - 1)
#define TWO_PI 6.283185307179586

static atomic_int currentCallEffect;
static atomic_int currentRecordingEffect;

void AstraVoiceSetEffects(int callEffect, int recordingEffect) {
    atomic_store_explicit(&currentCallEffect, callEffect, memory_order_relaxed);
    atomic_store_explicit(&currentRecordingEffect, recordingEffect, memory_order_relaxed);
}

int AstraVoiceCallEffect(void) {
    return atomic_load_explicit(&currentCallEffect, memory_order_relaxed);
}

int AstraVoiceRecordingEffect(void) {
    return atomic_load_explicit(&currentRecordingEffect, memory_order_relaxed);
}

typedef struct {
    float b0, b1, b2, a1, a2;
    float z1, z2;
} Biquad;

struct AstraVoiceChanger {
    int effect;
    double sampleRate;
    double ratio;

    float ring[RING_SIZE];
    int64_t writePosition;
    double readPosition;
    double fadingPosition;
    int fadeLength;
    int fadeRemaining;
    int window;
    int minLag;
    int maxLag;
    double minDelay;
    double maxDelay;
    bool filters;
    Biquad lowPass[2];

    float comb[RING_SIZE];
    int combLength;
    int combIndex;
    double phase;
};

static double effectRatio(int effect) {
    switch (effect) {
        case AstraVoiceEffectHigher: return 1.28;
        case AstraVoiceEffectLower: return 0.80;
        case AstraVoiceEffectHelium: return 1.70;
        case AstraVoiceEffectMonster: return 0.62;
        default: return 1.0;
    }
}

AstraVoiceChanger *AstraVoiceChangerCreate(void) {
    return calloc(1, sizeof(AstraVoiceChanger));
}

void AstraVoiceChangerFree(AstraVoiceChanger *changer) {
    free(changer);
}

static void configure(AstraVoiceChanger *c, int effect, double sampleRate) {
    memset(c, 0, sizeof(*c));
    c->effect = effect;
    c->sampleRate = sampleRate;
    c->ratio = effectRatio(effect);
    c->fadeLength = (int)(sampleRate * 0.008);
    c->window = (int)(sampleRate * 0.008);
    // A jump must be longer than what the head drifts while it fades, or the delay runs out jump by jump.
    c->minLag = (int)(fmax(sampleRate * 0.004, fabs(c->ratio - 1.0) * c->fadeLength + sampleRate * 0.001));
    c->maxLag = (int)(sampleRate * 0.016);
    // Far enough from the write head for the search window, and for the old head to finish its fade.
    c->minDelay = fmax(c->window + 8.0, (c->ratio - 1.0) * c->fadeLength + 8.0);
    c->maxDelay = c->window + c->maxLag + 8.0;
    c->writePosition = RING_SIZE;
    c->readPosition = (double)RING_SIZE - c->minDelay;
    c->combLength = (int)(sampleRate / 95.0);

    if (c->ratio > 1.0) {
        // Raising the pitch folds the top of the band back into it: cut that part first (4th-order Butterworth).
        c->filters = true;
        static const double q[2] = { 0.54119610, 1.30656296 };
        double w = TWO_PI * 0.46 / c->ratio;
        for (int i = 0; i < 2; i++) {
            double alpha = sin(w) / (2.0 * q[i]);
            double a0 = 1.0 + alpha;
            c->lowPass[i].b0 = (float)((1.0 - cos(w)) * 0.5 / a0);
            c->lowPass[i].b1 = (float)((1.0 - cos(w)) / a0);
            c->lowPass[i].b2 = c->lowPass[i].b0;
            c->lowPass[i].a1 = (float)(-2.0 * cos(w) / a0);
            c->lowPass[i].a2 = (float)((1.0 - alpha) / a0);
        }
    }
}

static inline float filter(Biquad *f, float x) {
    float y = f->b0 * x + f->z1;
    f->z1 = f->b1 * x - f->a1 * y + f->z2;
    f->z2 = f->b2 * x - f->a2 * y;
    return y;
}

static inline float ringAt(const AstraVoiceChanger *c, int64_t index) {
    return c->ring[index & RING_MASK];
}

static inline float interpolate(const AstraVoiceChanger *c, double position) {
    int64_t i = (int64_t)position;
    float t = (float)(position - (double)i);
    float a = ringAt(c, i - 1), b = ringAt(c, i), d = ringAt(c, i + 1), e = ringAt(c, i + 2);
    float c1 = 0.5f * (d - a);
    float c2 = a - 2.5f * b + 2.0f * d - 0.5f * e;
    float c3 = 0.5f * (e - a) + 1.5f * (b - d);
    return ((c3 * t + c2) * t + c1) * t + b;
}

static float similarity(const AstraVoiceChanger *c, int64_t from, int64_t to, int step) {
    float cross = 0.0f, energy = 1e-9f;
    for (int i = 0; i < c->window; i += step) {
        float x = ringAt(c, from + i), y = ringAt(c, to + i);
        cross += x * y;
        energy += y * y;
    }
    return cross / sqrtf(energy);
}

static int bestLag(const AstraVoiceChanger *c, int direction) {
    int64_t from = (int64_t)c->readPosition;
    int step = (int)(c->sampleRate / 12000.0);
    if (step < 1) {
        step = 1;
    }
    int best = c->minLag;
    float bestValue = -INFINITY;
    for (int lag = c->minLag; lag <= c->maxLag; lag += step) {
        float value = similarity(c, from, from + direction * lag, step);
        if (value > bestValue) {
            bestValue = value;
            best = lag;
        }
    }
    int center = best;
    bestValue = -INFINITY;
    for (int lag = center - step; lag <= center + step; lag++) {
        if (lag < c->minLag || lag > c->maxLag) {
            continue;
        }
        float value = similarity(c, from, from + direction * lag, 1);
        if (value > bestValue) {
            bestValue = value;
            best = lag;
        }
    }
    return best;
}

static float shiftPitch(AstraVoiceChanger *c, float x) {
    if (c->filters) {
        x = filter(&c->lowPass[1], filter(&c->lowPass[0], x));
    }
    c->ring[c->writePosition & RING_MASK] = x;
    c->writePosition++;

    if (c->fadeRemaining == 0) {
        double delay = (double)c->writePosition - c->readPosition;
        int direction = 0;
        if (c->ratio > 1.0 && delay < c->minDelay) {
            direction = -1;
        } else if (c->ratio < 1.0 && delay > c->maxDelay) {
            direction = 1;
        }
        if (direction != 0) {
            c->fadingPosition = c->readPosition;
            c->readPosition += direction * bestLag(c, direction);
            c->fadeRemaining = c->fadeLength;
        }
    }

    float y = interpolate(c, c->readPosition);
    c->readPosition += c->ratio;
    if (c->fadeRemaining > 0) {
        float old = (float)c->fadeRemaining / (float)(c->fadeLength + 1);
        y = y * (1.0f - old) + interpolate(c, c->fadingPosition) * old;
        c->fadingPosition += c->ratio;
        c->fadeRemaining--;
    }
    return y;
}

static float robot(AstraVoiceChanger *c, float x) {
    // A comb rings at one fixed pitch whatever the speaker's is, and a slow ring modulator makes it buzz.
    float y = 0.45f * x + 0.72f * c->comb[c->combIndex];
    c->comb[c->combIndex] = y;
    c->combIndex = (c->combIndex + 1) % c->combLength;
    float carrier = (float)sin(c->phase);
    c->phase += TWO_PI * 47.0 / c->sampleRate;
    if (c->phase > TWO_PI) {
        c->phase -= TWO_PI;
    }
    return y * (0.55f + 0.45f * carrier);
}

static bool prepare(AstraVoiceChanger *c, int effect, size_t channels, double sampleRate) {
    if (c == NULL) {
        return false;
    }
    if (effect <= AstraVoiceEffectNone || effect > AstraVoiceEffectRobot || channels == 0 || !(sampleRate >= 8000.0 && sampleRate <= 192000.0)) {
        c->effect = AstraVoiceEffectNone;
        return false;
    }
    if (c->effect != effect || c->sampleRate != sampleRate) {
        configure(c, effect, sampleRate);
    }
    return true;
}

static inline float processSample(AstraVoiceChanger *c, float x) {
    float y = c->effect == AstraVoiceEffectRobot ? robot(c, x) : shiftPitch(c, x);
    return y > 1.0f ? 1.0f : (y < -1.0f ? -1.0f : y);
}

void AstraVoiceChangerProcessInt16(AstraVoiceChanger *c, int effect, int16_t *samples, size_t frames, size_t channels, double sampleRate) {
    if (!prepare(c, effect, channels, sampleRate)) {
        return;
    }
    for (size_t i = 0; i < frames; i++) {
        int16_t *frame = samples + i * channels;
        float x = 0.0f;
        for (size_t j = 0; j < channels; j++) {
            x += (float)frame[j];
        }
        int16_t y = (int16_t)lrintf(processSample(c, x / (32768.0f * (float)channels)) * 32767.0f);
        for (size_t j = 0; j < channels; j++) {
            frame[j] = y;
        }
    }
}

void AstraVoiceChangerProcessFloat(AstraVoiceChanger *c, int effect, float *samples, size_t frames, size_t channels, double sampleRate) {
    if (!prepare(c, effect, channels, sampleRate)) {
        return;
    }
    for (size_t i = 0; i < frames; i++) {
        float *frame = samples + i * channels;
        float x = 0.0f;
        for (size_t j = 0; j < channels; j++) {
            x += frame[j];
        }
        float y = processSample(c, x / (float)channels);
        for (size_t j = 0; j < channels; j++) {
            frame[j] = y;
        }
    }
}
