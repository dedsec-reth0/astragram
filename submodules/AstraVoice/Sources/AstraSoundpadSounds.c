#include <AstraVoice/AstraSoundpad.h>

#include <math.h>
#include <stdlib.h>

#define RATE ((double)ASTRA_SOUNDPAD_SAMPLE_RATE)
#define TAU 6.283185307179586

static uint32_t nextRandom(uint32_t *state) {
    *state = *state * 1664525u + 1013904223u;
    return *state >> 8;
}

// -1...1
static double noise(uint32_t *state) {
    return (double)nextRandom(state) / 8388607.5 - 1.0;
}

static double seconds(int sound) {
    switch (sound) {
        case AstraSoundpadBuiltInDrums: return 1.7;
        case AstraSoundpadBuiltInHorn: return 1.9;
        case AstraSoundpadBuiltInApplause: return 3.5;
        case AstraSoundpadBuiltInFail: return 2.6;
        case AstraSoundpadBuiltInCrickets: return 3.0;
        case AstraSoundpadBuiltInBell: return 1.6;
        default: return 0.0;
    }
}

size_t AstraSoundpadBuiltInLength(int sound) {
    return (size_t)(seconds(sound) * RATE);
}

// A struck drum: a tone falling from `high` to `low` Hz with a burst of noise for the stick.
static void addDrum(double *out, size_t count, double start, double high, double low, double decay, double noiseAmount, uint32_t *random) {
    double phase = 0.0;
    for (size_t i = (size_t)(start * RATE); i < count; i++) {
        const double t = (double)i / RATE - start;
        phase += TAU * (low + (high - low) * exp(-t * 30.0)) / RATE;
        out[i] += sin(phase) * exp(-t * decay) + noise(random) * noiseAmount * exp(-t * 28.0);
    }
}

static void addCymbal(double *out, size_t count, double start, uint32_t *random) {
    double low = 0.0;
    for (size_t i = (size_t)(start * RATE); i < count; i++) {
        const double t = (double)i / RATE - start;
        const double x = noise(random);
        // Only the noise above about 5 kHz.
        low += 0.48 * (x - low);
        out[i] += (x - low) * 0.9 * exp(-t * 5.0);
    }
}

// A brass-like note: harmonics that fade with their number, `glide` semitones reached at its end, and a vibrato.
static void addBrass(double *out, size_t count, double start, double length, double frequency, double brightness, double glide, double vibrato, double level) {
    double phase = 0.0;
    const size_t first = (size_t)(start * RATE), frames = (size_t)(length * RATE);
    for (size_t n = 0; n < frames && first + n < count; n++) {
        const double t = (double)n / RATE;
        const double f = frequency * pow(2.0, (glide * t / length + vibrato * sin(TAU * 5.5 * t)) / 12.0);
        phase += TAU * f / RATE;
        double x = 0.0;
        for (int h = 1; h <= 14 && f * h < 12000.0; h++) {
            x += sin(phase * h) * pow((double)h, -brightness);
        }
        const double attack = fmin(1.0, t / 0.02), release = fmin(1.0, (length - t) / 0.05);
        out[first + n] += x * attack * release * level;
    }
}

// One pair of hands: a short burst of noise around the frequency of its palms.
static void addClap(double *out, size_t count, double start, double frequency, double level, uint32_t *random) {
    const double r = 0.93, k = 2.0 * r * cos(TAU * frequency / RATE);
    double y1 = 0.0, y2 = 0.0;
    const size_t first = (size_t)(start * RATE), frames = (size_t)(0.035 * RATE);
    for (size_t n = 0; n < frames && first + n < count; n++) {
        const double t = (double)n / RATE;
        const double y = noise(random) * exp(-t * 160.0) + k * y1 - r * r * y2;
        y2 = y1;
        y1 = y;
        out[first + n] += y * level;
    }
}

bool AstraSoundpadBuiltInRender(int sound, int16_t *samples) {
    const size_t count = AstraSoundpadBuiltInLength(sound);
    double *out = count != 0 && samples != NULL ? calloc(count, sizeof(double)) : NULL;
    if (out == NULL) {
        return false;
    }
    uint32_t random = 20261225u + (uint32_t)sound;
    switch (sound) {
        case AstraSoundpadBuiltInDrums:
            addDrum(out, count, 0.0, 330.0, 190.0, 14.0, 0.5, &random);
            addDrum(out, count, 0.2, 220.0, 120.0, 12.0, 0.4, &random);
            addDrum(out, count, 0.52, 160.0, 60.0, 10.0, 0.2, &random);
            addCymbal(out, count, 0.52, &random);
            break;
        case AstraSoundpadBuiltInHorn: {
            const double starts[] = {0.0, 0.22, 0.44, 0.66}, lengths[] = {0.15, 0.15, 0.15, 1.2};
            for (int i = 0; i < 4; i++) {
                // Three horns of a chord, each with a slightly mistuned second pipe.
                const double chord[] = {466.2, 587.3, 698.5};
                for (int j = 0; j < 3; j++) {
                    addBrass(out, count, starts[i], lengths[i], chord[j], 0.6, i == 3 ? -0.7 : 0.0, 0.0, 1.0);
                    addBrass(out, count, starts[i], lengths[i], chord[j] * 1.006, 0.6, i == 3 ? -0.7 : 0.0, 0.0, 0.7);
                }
            }
            break;
        }
        case AstraSoundpadBuiltInApplause: {
            const double length = seconds(sound);
            for (int person = 0; person < 40; person++) {
                const double interval = 0.17 + 0.0011 * (double)(nextRandom(&random) % 100);
                const double frequency = 900.0 + 14.0 * (double)(nextRandom(&random) % 100);
                const double level = 0.3 + 0.007 * (double)(nextRandom(&random) % 100);
                double t = 0.004 * (double)(nextRandom(&random) % 100);
                while (t < length - 0.05) {
                    const double envelope = fmin(1.0, t / 0.4 + 0.3) * fmin(1.0, (length - t) / 1.2);
                    addClap(out, count, t, frequency, level * envelope, &random);
                    t += interval * (1.0 + 0.12 * noise(&random));
                }
            }
            break;
        }
        case AstraSoundpadBuiltInFail:
            addBrass(out, count, 0.0, 0.36, 293.7, 1.1, 0.0, 0.0, 1.0);
            addBrass(out, count, 0.4, 0.36, 277.2, 1.1, 0.0, 0.0, 1.0);
            addBrass(out, count, 0.8, 0.36, 261.6, 1.1, 0.0, 0.0, 1.0);
            addBrass(out, count, 1.2, 1.4, 246.9, 1.1, -1.5, 0.45, 1.0);
            break;
        case AstraSoundpadBuiltInCrickets:
            for (double start = 0.15; start < 2.8; start += 0.72) {
                for (int pulse = 0; pulse < 4; pulse++) {
                    const size_t first = (size_t)((start + 0.055 * pulse) * RATE), frames = (size_t)(0.04 * RATE);
                    for (size_t n = 0; n < frames && first + n < count; n++) {
                        const double t = (double)n / RATE;
                        out[first + n] += sin(TAU * 3900.0 * t) * sin(TAU * 0.5 * t / 0.04);
                    }
                }
            }
            break;
        default: {
            // The partials of a small bell.
            const double partials[] = {1.0, 2.76, 5.4}, levels[] = {1.0, 0.5, 0.25}, decays[] = {3.0, 5.0, 9.0};
            for (size_t i = 0; i < count; i++) {
                const double t = (double)i / RATE;
                for (int p = 0; p < 3; p++) {
                    out[i] += sin(TAU * 1318.5 * partials[p] * t) * levels[p] * exp(-t * decays[p]) * fmin(1.0, t / 0.002);
                }
            }
            break;
        }
    }

    // All as loud as each other, near -16 dBFS on average while they sound, with their peaks rounded off.
    double sum = 0.0, peak = 0.0;
    size_t loud = 0;
    for (size_t i = 0; i < count; i++) {
        peak = fmax(peak, fabs(out[i]));
    }
    for (size_t i = 0; i < count; i++) {
        if (fabs(out[i]) > peak * 0.05) {
            sum += out[i] * out[i];
            loud++;
        }
    }
    const double scale = loud != 0 ? 0.16 / sqrt(sum / (double)loud) : 0.0;
    for (size_t i = 0; i < count; i++) {
        const double fade = fmin(1.0, (double)(count - i) / (0.02 * RATE));
        samples[i] = (int16_t)(tanh(out[i] * scale * fade * 1.1) * 30000.0);
    }
    free(out);
    return true;
}
