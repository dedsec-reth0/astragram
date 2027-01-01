package org.astragram;

import android.content.res.AssetFileDescriptor;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.ui.ActionBar.BaseFragment;

import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.UUID;

/**
 * Sounds the user plays into a call. The user's own sounds stay on this device: an index and a file of raw mono 16-bit
 * samples at 48 kHz each.
 */
public class AstraSoundpad {
    static final int MAX_OWN = 24;
    private static final int RATE = 48000;
    private static final int MAX_SAMPLES = 10 * RATE;

    static class Sound {
        String id;
        String asset;
        String emoji;
        String name;
        double duration;

        boolean isOwn() {
            return id != null;
        }

        String key() {
            return id != null ? id : asset;
        }
    }

    private static class Clip {
        short[] samples;
        double capture;
        double playout;
    }

    public interface AddCallback {
        void run(String message);
    }

    private static volatile Clip clip;
    private static volatile float volume = -1;
    private static final HashMap<String, short[]> loaded = new HashMap<>();
    private static int generation;

    // The sounds.

    private static File folder() {
        File folder = new File(ApplicationLoader.getFilesDirFixed(), "astragram_soundpad");
        folder.mkdirs();
        return folder;
    }

    private static JSONArray own() {
        try {
            return new JSONArray(AstraConfig.prefs().getString("soundpad", "[]"));
        } catch (Throwable e) {
            return new JSONArray();
        }
    }

    static ArrayList<Sound> sounds() {
        ArrayList<Sound> result = new ArrayList<>();
        JSONArray own = own();
        for (int i = 0; i < own.length(); i++) {
            JSONObject entry = own.optJSONObject(i);
            Sound sound = new Sound();
            sound.id = entry.optString("id");
            sound.duration = entry.optDouble("duration", 1);
            String name = entry.optString("name").trim();
            sound.emoji = "🎙";
            if (!name.isEmpty() && name.codePointAt(0) >= 0x2000 && !Character.isLetterOrDigit(name.codePointAt(0))) {
                int space = name.indexOf(' ');
                sound.emoji = space > 0 ? name.substring(0, space) : name.substring(0, Character.charCount(name.codePointAt(0)));
                name = name.substring(sound.emoji.length()).trim();
            }
            sound.name = name;
            result.add(sound);
        }
        // Recordings in the public domain (CC0); their authors are in astragram/soundpad/sources.tsv.
        Object[][] items = {
            {"fart", "💩", "Пук", "Fart", 1.55}, {"applause", "👏", "Аплодисменты", "Applause", 4.8}, {"laugh", "😂", "Смех", "Laughter", 3.75},
            {"party", "🎉", "Праздник", "Party", 4.4}, {"trombone", "😢", "Тромбон", "Trombone", 4.73}, {"drums", "🥁", "Ба-дум-тсс", "Ba Dum Tss", 2.81},
            {"horn", "📯", "Гудок", "Air Horn", 2.01}, {"crickets", "🦗", "Сверчки", "Crickets", 3.68}, {"bell", "🔔", "Динь", "Ding", 2.96}
        };
        for (Object[] item : items) {
            Sound sound = new Sound();
            sound.asset = (String) item[0];
            sound.emoji = (String) item[1];
            sound.name = AstraStrings.t((String) item[2], (String) item[3]);
            sound.duration = (Double) item[4];
            result.add(sound);
        }
        return result;
    }

    // Playback.

    static float volume() {
        if (volume < 0) {
            volume = AstraConfig.prefs().getFloat("soundpadVolume", 0.7f);
        }
        return volume;
    }

    static void setVolume(float value) {
        volume = Math.max(0, Math.min(1, value));
        if (track != null) {
            track.setVolume(volume);
        }
        AstraConfig.prefs().edit().putFloat("soundpadVolume", volume).apply();
    }

    interface PlayCallback {
        void run(boolean started);
    }

    static void play(Sound sound, PlayCallback callback) {
        final int id = ++generation;
        AstraHttp.executor.execute(() -> {
            short[] samples = null;
            try {
                synchronized (loaded) {
                    samples = loaded.get(sound.key());
                }
                if (samples == null) {
                    samples = sound.isOwn() ? readOwn(sound.id) : decode(null, "astragram/sounds/astra_sound_" + sound.asset + ".mp3");
                    synchronized (loaded) {
                        loaded.put(sound.key(), samples);
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            final short[] result = samples;
            AndroidUtilities.runOnUIThread(() -> {
                if (id != generation) {
                    return;
                }
                if (result != null && result.length > 0) {
                    volume();
                    Clip next = new Clip();
                    next.samples = result;
                    clip = next;
                    if (org.telegram.messenger.voip.VoIPService.getSharedInstance() == null) {
                        preview(result);
                    }
                }
                callback.run(result != null && result.length > 0);
            });
        });
    }

    /** The call is over: the decoded sounds take a megabyte each. */
    public static void release() {
        stop();
        synchronized (loaded) {
            loaded.clear();
        }
    }

    static void stop() {
        generation++;
        clip = null;
        stopPreview();
    }

    private static android.media.AudioTrack track;

    /** Without a call nothing mixes the sound in: the phone plays it by itself. */
    private static void preview(short[] samples) {
        stopPreview();
        try {
            android.media.AudioTrack next = new android.media.AudioTrack(android.media.AudioManager.STREAM_MUSIC, RATE, android.media.AudioFormat.CHANNEL_OUT_MONO,
                android.media.AudioFormat.ENCODING_PCM_16BIT, samples.length * 2, android.media.AudioTrack.MODE_STATIC);
            track = next;
            next.write(samples, 0, samples.length);
            next.setVolume(volume());
            next.play();
        } catch (Throwable e) {
            FileLog.e(e);
            stopPreview();
        }
    }

    private static void stopPreview() {
        if (track != null) {
            track.release();
            track = null;
        }
    }

    static void mixCapture(ByteBuffer buffer, int bytes, int sampleRate, int channels) {
        Clip current = clip;
        if (current != null) {
            current.capture = mix(current.samples, current.capture, buffer, bytes, sampleRate, channels);
        }
    }

    static void mixPlayout(ByteBuffer buffer, int bytes, int sampleRate, int channels) {
        Clip current = clip;
        if (current != null) {
            current.playout = mix(current.samples, current.playout, buffer, bytes, sampleRate, channels);
        }
    }

    private static double mix(short[] samples, double position, ByteBuffer buffer, int bytes, int sampleRate, int channels) {
        if (position >= samples.length || channels <= 0 || sampleRate <= 0) {
            return position;
        }
        ByteOrder order = buffer.order();
        buffer.order(ByteOrder.nativeOrder());
        double step = (double) RATE / sampleRate;
        for (int i = 0; i + channels * 2 <= bytes; i += channels * 2) {
            int index = (int) position;
            if (index >= samples.length) {
                break;
            }
            float a = samples[index];
            float b = index + 1 < samples.length ? samples[index + 1] : 0;
            int value = (int) ((a + (b - a) * (float) (position - index)) * volume);
            for (int c = 0; c < channels; c++) {
                int sum = buffer.getShort(i + c * 2) + value;
                buffer.putShort(i + c * 2, (short) Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, sum)));
            }
            position += step;
        }
        buffer.order(order);
        return position;
    }

    // The user's own sounds.

    private static short[] readOwn(String id) throws Exception {
        File file = new File(folder(), id + ".pcm");
        byte[] bytes = new byte[(int) file.length()];
        try (DataInputStream input = new DataInputStream(new FileInputStream(file))) {
            input.readFully(bytes);
        }
        short[] samples = new short[bytes.length / 2];
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(samples);
        return samples;
    }

    static void askAndAdd(BaseFragment fragment, MessageObject message) {
        AstraUI.input(fragment.getParentActivity(), AstraStrings.soundpadName(), AstraStrings.soundpadNameHint(), AstraStrings.soundpadNamePlaceholder(), AstraStrings.soundpadNameDefault(), name -> {
            String trimmed = name.trim();
            if (trimmed.isEmpty()) {
                return;
            }
            AstraMedia.file(message, file -> add(file, AstraUI.cut(trimmed, 32), text -> AstraUI.toast(fragment, text)));
        });
    }

    static void add(File file, String name, AddCallback callback) {
        if (own().length() >= MAX_OWN) {
            callback.run(AstraStrings.soundpadFull());
            return;
        }
        AstraHttp.executor.execute(() -> {
            String id = UUID.randomUUID().toString();
            short[] samples = null;
            try {
                samples = file == null ? null : decode(file, null);
                if (samples != null) {
                    ByteBuffer bytes = ByteBuffer.allocate(samples.length * 2).order(ByteOrder.LITTLE_ENDIAN);
                    bytes.asShortBuffer().put(samples);
                    try (FileOutputStream output = new FileOutputStream(new File(folder(), id + ".pcm"))) {
                        output.write(bytes.array());
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
                samples = null;
            }
            final double duration = samples == null ? 0 : (double) samples.length / RATE;
            AndroidUtilities.runOnUIThread(() -> {
                if (duration <= 0) {
                    callback.run(AstraStrings.soundpadFailed());
                    return;
                }
                try {
                    AstraConfig.prefs().edit().putString("soundpad", own().put(new JSONObject().put("id", id).put("name", name).put("duration", duration)).toString()).apply();
                    callback.run(AstraStrings.soundpadAdded());
                } catch (Throwable e) {
                    callback.run(AstraStrings.soundpadFailed());
                }
            });
        });
    }

    static void rename(Sound sound, String name) {
        try {
            JSONArray own = own();
            for (int i = 0; i < own.length(); i++) {
                if (own.getJSONObject(i).getString("id").equals(sound.id)) {
                    own.getJSONObject(i).put("name", name);
                }
            }
            AstraConfig.prefs().edit().putString("soundpad", own.toString()).apply();
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    static void delete(Sound sound) {
        try {
            JSONArray own = own();
            JSONArray result = new JSONArray();
            for (int i = 0; i < own.length(); i++) {
                if (!own.getJSONObject(i).getString("id").equals(sound.id)) {
                    result.put(own.getJSONObject(i));
                }
            }
            AstraConfig.prefs().edit().putString("soundpad", result.toString()).apply();
            new File(folder(), sound.id + ".pcm").delete();
            synchronized (loaded) {
                loaded.remove(sound.key());
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    /** The first ten seconds after the silence at the start, mono at 48 kHz, as loud as the built-in sounds. */
    private static short[] decode(File file, String asset) throws Exception {
        MediaExtractor extractor = new MediaExtractor();
        MediaCodec codec = null;
        short[] samples = new short[MAX_SAMPLES * 2];
        int count = 0;
        try {
            if (file != null) {
                extractor.setDataSource(file.getPath());
            } else {
                try (AssetFileDescriptor descriptor = ApplicationLoader.applicationContext.getAssets().openFd(asset)) {
                    extractor.setDataSource(descriptor.getFileDescriptor(), descriptor.getStartOffset(), descriptor.getLength());
                }
            }
            MediaFormat format = null;
            for (int i = 0; i < extractor.getTrackCount(); i++) {
                if (extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME).startsWith("audio/")) {
                    format = extractor.getTrackFormat(i);
                    extractor.selectTrack(i);
                    break;
                }
            }
            if (format == null) {
                return null;
            }
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME));
            codec.configure(format, null, null, 0);
            codec.start();
            int rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            int channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            boolean inputDone = false;
            double position = 0;
            long deadline = System.currentTimeMillis() + 20000;
            while (count < samples.length && System.currentTimeMillis() < deadline) {
                if (!inputDone) {
                    int index = codec.dequeueInputBuffer(5000);
                    if (index >= 0) {
                        int size = extractor.readSampleData(codec.getInputBuffer(index), 0);
                        if (size < 0) {
                            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                            inputDone = true;
                        } else {
                            codec.queueInputBuffer(index, 0, size, extractor.getSampleTime(), 0);
                            extractor.advance();
                        }
                    }
                }
                int index = codec.dequeueOutputBuffer(info, 5000);
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    rate = codec.getOutputFormat().getInteger(MediaFormat.KEY_SAMPLE_RATE);
                    channels = codec.getOutputFormat().getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                } else if (index >= 0) {
                    ByteBuffer buffer = codec.getOutputBuffer(index).order(ByteOrder.nativeOrder());
                    int frames = info.size / 2 / channels;
                    double step = (double) rate / RATE;
                    for (; position < frames && count < samples.length; position += step) {
                        int sum = 0;
                        for (int c = 0; c < channels; c++) {
                            sum += buffer.getShort(info.offset + ((int) position * channels + c) * 2);
                        }
                        samples[count++] = (short) (sum / channels);
                    }
                    position -= frames;
                    codec.releaseOutputBuffer(index, false);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        break;
                    }
                }
            }
        } finally {
            extractor.release();
            if (codec != null) {
                codec.release();
            }
        }
        final int threshold = 500;
        int start = 0;
        while (start < count && Math.abs(samples[start]) <= threshold) {
            start++;
        }
        if (start == count) {
            return null;
        }
        start = Math.max(0, start - RATE * 3 / 100);
        short[] result = new short[Math.min(MAX_SAMPLES, count - start)];
        double peak = 1;
        double sum = 0;
        int loud = 0;
        for (int i = 0; i < result.length; i++) {
            double value = Math.abs((double) samples[start + i]);
            peak = Math.max(peak, value);
            if (value > threshold) {
                sum += value * value;
                loud++;
            }
        }
        // Up to 4 times louder: more would lift the noise of a quiet recording.
        double gain = asset != null ? 1 : Math.min(4, Math.min(5000 / Math.max(1, Math.sqrt(sum / Math.max(1, loud))), 30000 / peak));
        int fade = Math.max(1, Math.min(result.length, RATE / 50));
        for (int i = 0; i < result.length; i++) {
            result[i] = (short) (samples[start + i] * gain * Math.min(1, (double) (result.length - i) / fade));
        }
        return result;
    }
}
