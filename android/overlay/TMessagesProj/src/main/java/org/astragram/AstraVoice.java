package org.astragram;

import org.webrtc.audio.AstraAudioHook;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/**
 * The voice changer of calls, voice and round video messages.
 *
 * Pitch: a delay line whose read head runs faster or slower than the write head. When the head gets too close or too
 * far, it jumps by the lag at which the voice repeats best and crossfades, so whole periods are repeated or skipped and
 * the length of the stream does not change.
 */
public class AstraVoice {
    public static final int NONE = 0;
    public static final int HIGHER = 1;
    public static final int LOWER = 2;
    public static final int HELIUM = 3;
    public static final int MONSTER = 4;
    public static final int ROBOT = 5;

    private static final AstraVoice call = new AstraVoice();
    private static final AstraVoice record = new AstraVoice();

    /** Joins the sound of calls. */
    public static void install() {
        AstraSoundpad.stop(); // what the last call left
        if (AstraAudioHook.CURRENT[0] != null) {
            return;
        }
        AstraAudioHook.CURRENT[0] = new AstraAudioHook() {
            @Override
            public void onCapture(ByteBuffer buffer, int bytes, int sampleRate, int channels) {
                call.process(AstraConfig.voiceEffectInCalls ? AstraConfig.voiceEffect : NONE, buffer, 0, bytes, sampleRate, channels);
                AstraSoundpad.mixCapture(buffer, bytes, sampleRate, channels);
            }

            @Override
            public void onPlayout(ByteBuffer buffer, int bytes, int sampleRate, int channels) {
                AstraSoundpad.mixPlayout(buffer, bytes, sampleRate, channels);
            }
        };
    }

    public static void recording(ByteBuffer buffer, int offset, int bytes, int sampleRate, int channels) {
        record.process(AstraConfig.voiceEffectInRecordings ? AstraConfig.voiceEffect : NONE, buffer, offset, bytes, sampleRate, channels);
    }

    private static final int RING = 16384;
    private static final int MASK = RING - 1;

    private int effect;
    private double rate;
    private double ratio;
    private float[] ring;
    private long write;
    private double read;
    private double fading;
    private int fadeLength;
    private int fadeRemaining;
    private int window;
    private int minLag;
    private int maxLag;
    private double minDelay;
    private double maxDelay;
    private float[][] lowPass;
    private float[] comb;
    private int combIndex;
    private double phase;

    private static double ratio(int effect) {
        switch (effect) {
            case HIGHER:
                return 1.28;
            case LOWER:
                return 0.80;
            case HELIUM:
                return 1.70;
            case MONSTER:
                return 0.62;
            default:
                return 1.0;
        }
    }

    private void configure(int effect, double rate) {
        this.effect = effect;
        this.rate = rate;
        ratio = ratio(effect);
        ring = new float[RING];
        fadeLength = (int) (rate * 0.008);
        fadeRemaining = 0;
        window = (int) (rate * 0.008);
        // A jump must be longer than what the head drifts while it fades, or the delay runs out jump by jump.
        minLag = (int) Math.max(rate * 0.004, Math.abs(ratio - 1.0) * fadeLength + rate * 0.001);
        maxLag = (int) (rate * 0.016);
        minDelay = Math.max(window + 8.0, (ratio - 1.0) * fadeLength + 8.0);
        maxDelay = window + maxLag + 8.0;
        write = RING;
        read = RING - minDelay;
        comb = new float[(int) (rate / 95.0)];
        combIndex = 0;
        phase = 0;
        lowPass = null;
        if (ratio > 1.0) {
            // Raising the pitch folds the top of the band back into it: cut that part first (4th-order Butterworth).
            lowPass = new float[2][7];
            double[] q = {0.54119610, 1.30656296};
            double w = 2 * Math.PI * 0.46 / ratio;
            for (int i = 0; i < 2; i++) {
                double alpha = Math.sin(w) / (2.0 * q[i]);
                double a0 = 1.0 + alpha;
                lowPass[i][0] = lowPass[i][2] = (float) ((1.0 - Math.cos(w)) * 0.5 / a0);
                lowPass[i][1] = (float) ((1.0 - Math.cos(w)) / a0);
                lowPass[i][3] = (float) (-2.0 * Math.cos(w) / a0);
                lowPass[i][4] = (float) ((1.0 - alpha) / a0);
            }
        }
    }

    private static float filter(float[] f, float x) {
        float y = f[0] * x + f[5];
        f[5] = f[1] * x - f[3] * y + f[6];
        f[6] = f[2] * x - f[4] * y;
        return y;
    }

    private float at(long index) {
        return ring[(int) (index & MASK)];
    }

    private float interpolate(double position) {
        long i = (long) position;
        float t = (float) (position - i);
        float a = at(i - 1), b = at(i), d = at(i + 1), e = at(i + 2);
        float c1 = 0.5f * (d - a);
        float c2 = a - 2.5f * b + 2.0f * d - 0.5f * e;
        float c3 = 0.5f * (e - a) + 1.5f * (b - d);
        return ((c3 * t + c2) * t + c1) * t + b;
    }

    private float similarity(long from, long to, int step) {
        float cross = 0, energy = 1e-9f;
        for (int i = 0; i < window; i += step) {
            float x = at(from + i), y = at(to + i);
            cross += x * y;
            energy += y * y;
        }
        return cross / (float) Math.sqrt(energy);
    }

    private int bestLag(int direction) {
        long from = (long) read;
        int step = Math.max(1, (int) (rate / 12000.0));
        int best = minLag;
        float bestValue = Float.NEGATIVE_INFINITY;
        for (int lag = minLag; lag <= maxLag; lag += step) {
            float value = similarity(from, from + direction * lag, step);
            if (value > bestValue) {
                bestValue = value;
                best = lag;
            }
        }
        int center = best;
        bestValue = Float.NEGATIVE_INFINITY;
        for (int lag = Math.max(minLag, center - step); lag <= Math.min(maxLag, center + step); lag++) {
            float value = similarity(from, from + direction * lag, 1);
            if (value > bestValue) {
                bestValue = value;
                best = lag;
            }
        }
        return best;
    }

    private float shift(float x) {
        if (lowPass != null) {
            x = filter(lowPass[1], filter(lowPass[0], x));
        }
        ring[(int) (write & MASK)] = x;
        write++;
        if (fadeRemaining == 0) {
            double delay = write - read;
            int direction = ratio > 1.0 && delay < minDelay ? -1 : ratio < 1.0 && delay > maxDelay ? 1 : 0;
            if (direction != 0) {
                fading = read;
                read += direction * bestLag(direction);
                fadeRemaining = fadeLength;
            }
        }
        float y = interpolate(read);
        read += ratio;
        if (fadeRemaining > 0) {
            float old = (float) fadeRemaining / (fadeLength + 1);
            y = y * (1.0f - old) + interpolate(fading) * old;
            fading += ratio;
            fadeRemaining--;
        }
        return y;
    }

    private float robot(float x) {
        // A comb rings at one fixed pitch whatever the speaker's is, and a slow ring modulator makes it buzz.
        float y = 0.45f * x + 0.72f * comb[combIndex];
        comb[combIndex] = y;
        combIndex = (combIndex + 1) % comb.length;
        float carrier = (float) Math.sin(phase);
        phase += 2 * Math.PI * 47.0 / rate;
        if (phase > 2 * Math.PI) {
            phase -= 2 * Math.PI;
        }
        return y * (0.55f + 0.45f * carrier);
    }

    synchronized void process(int effect, ByteBuffer buffer, int offset, int bytes, int sampleRate, int channels) {
        if (effect <= NONE || effect > ROBOT || channels <= 0 || sampleRate < 8000 || sampleRate > 192000) {
            this.effect = NONE;
            return;
        }
        if (this.effect != effect || rate != sampleRate) {
            configure(effect, sampleRate);
        }
        ByteOrder order = buffer.order();
        buffer.order(ByteOrder.nativeOrder());
        int frame = channels * 2;
        for (int i = offset; i + frame <= offset + bytes; i += frame) {
            float x = 0;
            for (int c = 0; c < channels; c++) {
                x += buffer.getShort(i + c * 2);
            }
            x /= 32768f * channels;
            float y = effect == ROBOT ? robot(x) : shift(x);
            short value = (short) Math.round(Math.max(-1f, Math.min(1f, y)) * 32767f);
            for (int c = 0; c < channels; c++) {
                buffer.putShort(i + c * 2, value);
            }
        }
        buffer.order(order);
    }
}
