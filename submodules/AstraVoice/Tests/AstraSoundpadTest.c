#include <AstraVoice/AstraSoundpad.h>

#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
#define CHECK(condition, ...) do { if (!(condition)) { failures++; printf("FAIL %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void testMixing(void) {
    int16_t clip[960], buffer[480 * 2];
    for (int i = 0; i < 960; i++) {
        clip[i] = 10000;
    }
    CHECK(!AstraSoundpadPlay(clip, 0, 48000.0, 1.0f), "an empty sound plays");
    CHECK(!AstraSoundpadPlay(clip, 960, 0.0, 1.0f), "a sound without a rate plays");
    CHECK(!AstraSoundpadHasCapture(), "something plays before the first sound");
    CHECK(AstraSoundpadPlay(clip, 960, 48000.0, 0.5f), "the sound does not play");

    // Stereo: in both channels, over the voice.
    for (int i = 0; i < 960; i++) {
        buffer[i] = 1000;
    }
    AstraSoundpadMixCapture(buffer, 480, 2, 48000.0);
    CHECK(buffer[0] == 6000 && buffer[1] == 6000 && buffer[959] == 6000, "mixed %d %d %d", buffer[0], buffer[1], buffer[959]);
    CHECK(AstraSoundpadHasCapture(), "ended after its first half");

    // The other side is at its own place.
    memset(buffer, 0, sizeof(buffer));
    AstraSoundpadMixPlayout(buffer, 480, 1, 48000.0);
    CHECK(buffer[0] == 5000 && buffer[479] == 5000, "playout %d %d", buffer[0], buffer[479]);

    // No overflow.
    AstraSoundpadSetVolume(1.0f);
    for (int i = 0; i < 480; i++) {
        buffer[i] = 30000;
    }
    AstraSoundpadMixCapture(buffer, 480, 1, 48000.0);
    CHECK(buffer[0] == INT16_MAX, "overflow %d", buffer[0]);
    CHECK(!AstraSoundpadHasCapture(), "still plays after its end");
    memset(buffer, 0, sizeof(buffer));
    AstraSoundpadMixCapture(buffer, 480, 1, 48000.0);
    CHECK(buffer[0] == 0, "sounds after its end");

    // Stop, also of the playout, which had not finished.
    AstraSoundpadStop();
    AstraSoundpadMixPlayout(buffer, 480, 1, 48000.0);
    CHECK(buffer[0] == 0, "sounds after Stop");
}

// The same length and pitch at a call's other rates.
static void testRates(void) {
    const double rates[] = {8000.0, 16000.0, 24000.0, 44100.0, 48000.0};
    int16_t clip[48000];
    for (int i = 0; i < 48000; i++) {
        clip[i] = (int16_t)(8000.0 * sin(6.283185307179586 * 440.0 * i / 48000.0));
    }
    for (size_t r = 0; r < sizeof(rates) / sizeof(rates[0]); r++) {
        CHECK(AstraSoundpadPlay(clip, 48000, 48000.0, 1.0f), "does not play");
        const size_t chunk = (size_t)(rates[r] / 100.0);
        int16_t buffer[480], last = 0;
        int crossings = 0, chunks = 0;
        while (AstraSoundpadHasCapture() && chunks < 200) {
            memset(buffer, 0, sizeof(buffer));
            AstraSoundpadMixCapture(buffer, chunk, 1, rates[r]);
            for (size_t i = 0; i < chunk; i++) {
                if (last < 0 && buffer[i] >= 0) {
                    crossings++;
                }
                last = buffer[i];
            }
            chunks++;
        }
        CHECK(chunks >= 100 && chunks <= 101, "%g Hz: %d chunks", rates[r], chunks);
        CHECK(abs(crossings - 440) <= 2, "%g Hz: pitch %d", rates[r], crossings);
    }
    AstraSoundpadStop();
}

static _Atomic bool threadsRun = true;

static void *mixThread(void *playout) {
    int16_t buffer[480];
    while (atomic_load(&threadsRun)) {
        memset(buffer, 0, sizeof(buffer));
        if (playout != NULL) {
            AstraSoundpadMixPlayout(buffer, 480, 1, 48000.0);
        } else {
            AstraSoundpadMixCapture(buffer, 480, 1, 48000.0);
        }
    }
    return NULL;
}

// Sounds replaced and stopped while both audio threads mix (run it with -fsanitize=address or thread, too).
static void testThreads(void) {
    pthread_t capture, playout;
    int marker = 0;
    int16_t clip[4800] = {0};
    pthread_create(&capture, NULL, mixThread, NULL);
    pthread_create(&playout, NULL, mixThread, &marker);
    for (int i = 0; i < 20000; i++) {
        AstraSoundpadPlay(clip, 4800, 48000.0, 0.5f);
        if (i % 3 == 0) {
            AstraSoundpadStop();
        }
    }
    atomic_store(&threadsRun, false);
    pthread_join(capture, NULL);
    pthread_join(playout, NULL);
    AstraSoundpadStop();
    CHECK(!AstraSoundpadHasCapture(), "plays after Stop");
}

static void testBuiltIn(const char *directory) {
    CHECK(AstraSoundpadBuiltInLength(-1) == 0 && AstraSoundpadBuiltInLength(AstraSoundpadBuiltInCount) == 0, "an unknown sound has a length");
    int16_t none;
    CHECK(!AstraSoundpadBuiltInRender(AstraSoundpadBuiltInCount, &none), "an unknown sound renders");
    for (int sound = 0; sound < AstraSoundpadBuiltInCount; sound++) {
        const size_t count = AstraSoundpadBuiltInLength(sound);
        CHECK(count > 48000 && count <= 480000, "sound %d: length %zu", sound, count);
        int16_t *samples = malloc(count * sizeof(int16_t));
        CHECK(AstraSoundpadBuiltInRender(sound, samples), "sound %d does not render", sound);
        int peak = 0;
        double sum = 0.0;
        for (size_t i = 0; i < count; i++) {
            peak = abs(samples[i]) > peak ? abs(samples[i]) : peak;
            sum += (double)samples[i] * samples[i];
        }
        const double rms = sqrt(sum / (double)count);
        CHECK(peak > 6000 && peak <= 30000, "sound %d: peak %d", sound, peak);
        CHECK(rms > 700.0 && rms < 9000.0, "sound %d: level %g", sound, rms);
        CHECK(abs(samples[0]) < 3000 && abs(samples[count - 1]) < 300, "sound %d: clicks %d %d", sound, samples[0], samples[count - 1]);
        printf("sound %d: %.1f s, peak %d, level %.0f\n", sound, (double)count / 48000.0, peak, rms);
        if (directory != NULL) {
            char path[1024];
            snprintf(path, sizeof(path), "%s/%d.pcm", directory, sound);
            FILE *file = fopen(path, "wb");
            if (file != NULL) {
                fwrite(samples, sizeof(int16_t), count, file);
                fclose(file);
            }
        }
        free(samples);
    }
}

// With a directory as its argument it also writes the built-in sounds there (raw mono s16 at 48 kHz) to listen to.
int main(int argc, char **argv) {
    testMixing();
    testRates();
    testThreads();
    testBuiltIn(argc > 1 ? argv[1] : NULL);
    printf(failures == 0 ? "OK\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
