#include <AstraVoice/AstraVoiceDSP.h>

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
#define CHECK(condition, ...) do { if (!(condition)) { failures++; printf("FAIL %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

// A voice-like tone: a fundamental with harmonics falling off.
static void fillVoice(int16_t *out, size_t frames, size_t channels, double rate, double pitch) {
    for (size_t i = 0; i < frames; i++) {
        double x = 0.0;
        for (int h = 1; h <= 10; h++) {
            x += sin(6.283185307179586 * pitch * h * (double)i / rate + h * h) / h;
        }
        for (size_t j = 0; j < channels; j++) {
            out[i * channels + j] = (int16_t)(x * 6000.0);
        }
    }
}

// Goertzel's algorithm: the strength of one frequency.
static double magnitude(const int16_t *x, size_t frames, size_t channels, double rate, double frequency) {
    double k = 2.0 * cos(6.283185307179586 * frequency / rate), s1 = 0.0, s2 = 0.0;
    for (size_t i = 0; i < frames; i++) {
        double s = x[i * channels] + k * s1 - s2;
        s2 = s1;
        s1 = s;
    }
    return sqrt(fabs(s1 * s1 + s2 * s2 - k * s1 * s2)) / (double)frames;
}

static double rms(const int16_t *x, size_t count) {
    double sum = 0.0;
    for (size_t i = 0; i < count; i++) {
        sum += (double)x[i] * x[i];
    }
    return sqrt(sum / (double)count);
}

static void process(AstraVoiceChanger *c, int effect, int16_t *x, size_t frames, size_t channels, double rate, size_t chunk) {
    for (size_t i = 0; i < frames; i += chunk) {
        AstraVoiceChangerProcessInt16(c, effect, x + i * channels, frames - i < chunk ? frames - i : chunk, channels, rate);
    }
}

static void testPitch(int effect, double ratio, double rate, double pitch, size_t channels) {
    size_t frames = (size_t)rate;
    int16_t *x = malloc(frames * channels * 2), *y = malloc(frames * channels * 2);
    fillVoice(x, frames, channels, rate, pitch);
    memcpy(y, x, frames * channels * 2);
    AstraVoiceChanger *a = AstraVoiceChangerCreate();
    process(a, effect, y, frames, channels, rate, 480);

    size_t skip = (size_t)(rate / 4);
    double best = 0.0, bestFrequency = 0.0;
    for (double f = pitch * ratio * 0.7; f < pitch * ratio * 1.4; f += 1.0) {
        double m = magnitude(y + skip * channels, frames - skip, channels, rate, f);
        if (m > best) {
            best = m;
            bestFrequency = f;
        }
    }
    CHECK(fabs(bestFrequency / (pitch * ratio) - 1.0) < 0.03, "effect %d rate %.0f pitch %.0f: got %.1f, want %.1f", effect, rate, pitch, bestFrequency, pitch * ratio);
    double level = rms(y + skip * channels, (frames - skip) * channels) / rms(x, frames * channels);
    CHECK(level > 0.7 && level < 1.2, "effect %d rate %.0f pitch %.0f: level %.2f", effect, rate, pitch, level);

    // Never a jump much steeper than the voice's own.
    int stepIn = 0, stepOut = 0;
    for (size_t i = skip; i < frames; i++) {
        int dx = abs(x[i * channels] - x[(i - 1) * channels]), dy = abs(y[i * channels] - y[(i - 1) * channels]);
        stepIn = dx > stepIn ? dx : stepIn;
        stepOut = dy > stepOut ? dy : stepOut;
    }
    CHECK(stepOut < stepIn * fmax(1.0, ratio) * 1.5, "effect %d rate %.0f pitch %.0f: click, step %d against %d", effect, rate, pitch, stepOut, stepIn);

    // The size of the device's buffers does not matter.
    AstraVoiceChanger *b = AstraVoiceChangerCreate();
    process(b, effect, x, frames, channels, rate, 1013);
    CHECK(memcmp(x, y, frames * channels * 2) == 0, "effect %d: depends on the chunk size", effect);
    AstraVoiceChangerFree(a);
    AstraVoiceChangerFree(b);
    free(x);
    free(y);
}

int main(void) {
    static const double ratios[] = { 1.0, 1.28, 0.80, 1.70, 0.62 };
    static const double rates[] = { 8000.0, 16000.0, 44100.0, 48000.0, 96000.0 };
    static const double pitches[] = { 95.0, 130.0, 210.0, 300.0 };
    for (int effect = 1; effect <= 4; effect++) {
        for (int r = 0; r < 5; r++) {
            for (int p = 0; p < 4; p++) {
                testPitch(effect, ratios[effect], rates[r], pitches[p], r == 3 ? 2 : 1);
            }
        }
    }

    enum { count = 48000 };
    static int16_t x[count], y[count];
    for (int i = 0; i < count; i++) {
        x[i] = (int16_t)(rand() % 65536 - 32768);
    }
    AstraVoiceChanger *c = AstraVoiceChangerCreate();
    memcpy(y, x, sizeof(x));
    process(c, AstraVoiceEffectNone, y, count, 1, 48000.0, 480);
    CHECK(memcmp(x, y, sizeof(x)) == 0, "off must not touch the samples");
    process(c, 99, y, count, 1, 48000.0, 480);
    process(c, AstraVoiceEffectHigher, y, count, 1, 0.0, 480);
    CHECK(memcmp(x, y, sizeof(x)) == 0, "an unknown effect or rate must not touch the samples");
    // Full-scale noise while the effect and the rate change between the buffers.
    for (int i = 0; i < 2000; i++) {
        AstraVoiceChangerProcessInt16(c, rand() % 7 - 1, y + rand() % 40000, (size_t)(rand() % 4000), 1, rates[rand() % 5]);
    }

    fillVoice(x, count, 1, 48000.0, 120.0);
    memcpy(y, x, sizeof(x));
    process(c, AstraVoiceEffectNone, y, 1, 1, 48000.0, 1);
    process(c, AstraVoiceEffectRobot, y, count, 1, 48000.0, 480);
    CHECK(memcmp(x, y, sizeof(x)) != 0 && rms(y, count) > rms(x, count) * 0.2 && rms(y, count) < rms(x, count) * 1.5, "robot level %.2f", rms(y, count) / rms(x, count));

    static float f[count];
    memset(x, 0, sizeof(x));
    process(c, AstraVoiceEffectMonster, x, count, 1, 48000.0, 480);
    CHECK(rms(x, count) < 1.0, "silence must stay silent after a change of effect");
    for (int i = 0; i < count; i++) {
        f[i] = (float)sin(i * 0.02);
    }
    AstraVoiceChangerProcessFloat(c, AstraVoiceEffectHelium, f, count, 1, 48000.0);
    for (int i = 0; i < count; i++) {
        if (!(fabsf(f[i]) <= 1.0f)) {
            CHECK(0, "float sample out of range");
            break;
        }
    }
    AstraVoiceChangerFree(c);
    AstraVoiceChangerFree(NULL);

    AstraVoiceSetEffects(2, 5);
    CHECK(AstraVoiceCallEffect() == 2 && AstraVoiceRecordingEffect() == 5, "effects are not kept");

    printf(failures == 0 ? "OK\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
