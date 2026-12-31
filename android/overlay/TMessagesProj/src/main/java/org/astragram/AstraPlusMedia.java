package org.astragram;

import android.content.ContentResolver;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.media.ExifInterface;
import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import android.net.Uri;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.ui.Components.AnimatedFileNative;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.UUID;
import java.util.concurrent.TimeUnit;

/** The photos and silent clips behind Plus profiles: made small enough to send, sent, and kept by the server's ids. */
class AstraPlusMedia {
    private static final int MAX_FILES = 60, MAX_BYTES = 8 * 1024 * 1024, MAX_PHOTO = 1280, MAX_VIDEO = 960, MAX_MS = 10_000;
    /** The files on their way and who waits for them. */
    private static final HashMap<String, ArrayList<FileCallback>> loading = new HashMap<>();

    interface FileCallback {
        /** null: it could not be got now. */
        void run(File file);
    }

    interface MediaCallback {
        /** id, kind and color, as in a look; null: the file could not be read. */
        void run(JSONObject media);
    }

    private static File folder() {
        File folder = new File(ApplicationLoader.applicationContext.getCacheDir(), "astragram-plus-media");
        folder.mkdirs();
        return folder;
    }

    static boolean isValid(JSONObject media) {
        return media != null && media.optString("id").matches("[0-9a-f]{32}");
    }

    static File file(JSONObject media) {
        return new File(folder(), media.optString("id") + ("photo".equals(media.optString("kind")) ? ".jpg" : ".mp4"));
    }

    /** The file, downloaded first when it is not here. Until it comes the profile's colour stays. */
    static void load(JSONObject media, FileCallback callback) {
        if (!isValid(media)) {
            callback.run(null);
            return;
        }
        File file = file(media);
        if (file.length() > 0) {
            file.setLastModified(System.currentTimeMillis());
            callback.run(file);
            return;
        }
        reload(media, callback);
    }

    /** Downloads the file, over the one that is here if there is one. */
    static void reload(JSONObject media, FileCallback callback) {
        if (!AstraBot.isAvailable()) {
            callback.run(null);
            return;
        }
        File file = file(media);
        ArrayList<FileCallback> waiting = loading.get(file.getName());
        if (waiting != null) {
            waiting.add(callback);
            return;
        }
        ArrayList<FileCallback> callbacks = new ArrayList<>();
        callbacks.add(callback);
        loading.put(file.getName(), callbacks);
        AstraHttp.download(AstraBot.server() + "/plus/media/" + media.optString("id"), file, null, result -> {
            loading.remove(file.getName());
            if (result != null) {
                trim();
            }
            for (FileCallback each : callbacks) {
                each.run(result);
            }
        });
    }

    /** Keeps the files used last. */
    private static void trim() {
        File[] files = folder().listFiles();
        if (files == null || files.length <= MAX_FILES) {
            return;
        }
        Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        for (int i = MAX_FILES; i < files.length; i++) {
            files[i].delete();
        }
    }

    /** The device's own file under the id the server gave it, so that it is not downloaded back. */
    static void rename(JSONObject media, JSONObject uploaded) {
        if (isValid(media) && isValid(uploaded)) {
            try {
                AndroidUtilities.copyFile(file(media), file(uploaded));
            } catch (Exception e) {
                FileLog.e(e);
            }
        }
    }

    // Making.

    /** Encoding takes up to a minute and a half: the queue that others share does not wait for it. */
    private static final org.telegram.messenger.DispatchQueue making = new org.telegram.messenger.DispatchQueue("astraClip");

    /** Of something from the gallery. */
    static void make(Uri uri, MediaCallback callback) {
        making.postRunnable(() -> {
            JSONObject media = null;
            File source = new File(folder(), "source.tmp");
            try {
                ContentResolver resolver = ApplicationLoader.applicationContext.getContentResolver();
                String type = resolver.getType(uri);
                try (InputStream input = resolver.openInputStream(uri); OutputStream output = new FileOutputStream(source)) {
                    byte[] buffer = new byte[65536];
                    int read;
                    while ((read = input.read(buffer)) > 0) {
                        output.write(buffer, 0, read);
                    }
                }
                boolean moves = type != null && (type.startsWith("video/") || type.equals("image/gif"));
                media = moves ? makeVideo(source) : null;
                if (media == null && (type == null || type.startsWith("image/"))) {
                    media = makePhoto(source);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            source.delete();
            JSONObject result = media;
            AndroidUtilities.runOnUIThread(() -> callback.run(result));
        });
    }

    private static JSONObject media(String kind, Bitmap picture) {
        return AstraBot.json("id", UUID.randomUUID().toString().replace("-", ""), "kind", kind, "color", color(picture));
    }

    /** The picture's average colour, dark enough for white texts. */
    private static int color(Bitmap picture) {
        Bitmap small = Bitmap.createScaledBitmap(picture, 8, 8, true);
        int red = 0, green = 0, blue = 0;
        for (int i = 0; i < 64; i++) {
            int pixel = small.getPixel(i % 8, i / 8);
            red += (pixel >> 16) & 0xff;
            green += (pixel >> 8) & 0xff;
            blue += pixel & 0xff;
        }
        return AstraPlusArt.darkened((red / 64) << 16 | (green / 64) << 8 | blue / 64, 0.28);
    }

    private static JSONObject makePhoto(File source) throws Exception {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(source.getPath(), options);
        options.inJustDecodeBounds = false;
        options.inSampleSize = Math.max(1, Integer.highestOneBit(Math.max(1, Math.max(options.outWidth, options.outHeight) / MAX_PHOTO)));
        Bitmap picture = BitmapFactory.decodeFile(source.getPath(), options);
        if (picture == null) {
            return null;
        }
        int orientation = new ExifInterface(source.getPath()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1);
        Matrix matrix = new Matrix();
        float scale = Math.min(1, MAX_PHOTO / (float) Math.max(picture.getWidth(), picture.getHeight()));
        matrix.postScale(orientation == 2 || orientation == 4 ? -scale : scale, scale);
        matrix.postRotate(orientation == 3 || orientation == 4 ? 180 : orientation == 6 ? 90 : orientation == 8 ? 270 : 0);
        Bitmap scaled = Bitmap.createBitmap(picture, 0, 0, picture.getWidth(), picture.getHeight(), matrix, true);
        // A see-through picture: JPEG has no transparency.
        Bitmap opaque = Bitmap.createBitmap(scaled.getWidth(), scaled.getHeight(), Bitmap.Config.ARGB_8888);
        opaque.eraseColor(0xff000000);
        new Canvas(opaque).drawBitmap(scaled, 0, 0, null);
        JSONObject media = media("photo", opaque);
        File file = file(media);
        try (OutputStream output = new FileOutputStream(file)) {
            opaque.compress(Bitmap.CompressFormat.JPEG, 82, output);
        }
        if (file.length() == 0 || file.length() > MAX_BYTES) {
            file.delete();
            return null;
        }
        return media;
    }

    /** The first ten seconds of a video or a GIF, without its sound. */
    private static JSONObject makeVideo(File source) {
        int[] info = new int[5];
        AnimatedFileNative decoder = AnimatedFileNative.createDecoderFrom(source.getPath(), info, UserConfig.selectedAccount, 0, null, false);
        if (decoder == null) {
            return null;
        }
        MediaCodec codec = null;
        MediaMuxer muxer = null;
        JSONObject media = null;
        File temp = new File(folder(), "clip.tmp");
        boolean done = false;
        try {
            int sourceWidth = decoder.getWidth(), sourceHeight = decoder.getHeight();
            int rotation = ((decoder.getRotation() % 360) + 360) % 360;
            boolean turned = rotation % 180 != 0;
            float scale = Math.min(1, MAX_VIDEO / (float) Math.max(sourceWidth, sourceHeight));
            // Encoders take sides in sixteens everywhere.
            int width = Math.max(16, Math.round((turned ? sourceHeight : sourceWidth) * scale) / 16 * 16);
            int height = Math.max(16, Math.round((turned ? sourceWidth : sourceHeight) * scale) / 16 * 16);
            MediaFormat format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height);
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            format.setInteger(MediaFormat.KEY_BIT_RATE, 2_500_000);
            format.setInteger(MediaFormat.KEY_FRAME_RATE, 30);
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2);
            codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            codec.start();
            muxer = new MediaMuxer(temp.getPath(), MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            Bitmap frame = Bitmap.createBitmap(sourceWidth, sourceHeight, Bitmap.Config.ARGB_8888);
            Bitmap scaled = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(scaled);
            Matrix matrix = new Matrix();
            matrix.postTranslate(-sourceWidth / 2f, -sourceHeight / 2f);
            matrix.postRotate(rotation);
            matrix.postScale(width / (float) (turned ? sourceHeight : sourceWidth), height / (float) (turned ? sourceWidth : sourceHeight));
            matrix.postTranslate(width / 2f, height / 2f);
            Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
            int[] pixels = new int[width * height];
            MediaCodec.BufferInfo buffer = new MediaCodec.BufferInfo();
            int track = -1, last = -1000, frames = 0;
            boolean isEnd = false, isOut = false;
            long deadline = System.currentTimeMillis() + 90_000;
            while (!isOut && System.currentTimeMillis() < deadline) {
                if (!isEnd) {
                    int time = 0;
                    // Thirty frames a second are enough.
                    while (true) {
                        if (decoder.getVideoFrame(frame, false, 0, 0, false) == 0) {
                            isEnd = true;
                            break;
                        }
                        time = decoder.getProgress(TimeUnit.MILLISECONDS);
                        if (time < last || time > MAX_MS || frames > 0 && time == last && frames > 400) {
                            isEnd = true;
                            break;
                        }
                        if (time - last >= 30) {
                            break;
                        }
                    }
                    int index;
                    while ((index = codec.dequeueInputBuffer(10_000)) < 0) {
                        track = drain(codec, muxer, buffer, track, 0);
                        if (System.currentTimeMillis() > deadline) {
                            throw new RuntimeException("the encoder is stuck");
                        }
                    }
                    if (isEnd) {
                        codec.queueInputBuffer(index, 0, 0, (last + 33) * 1000L, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                    } else {
                        last = time;
                        scaled.eraseColor(0xff000000);
                        canvas.drawBitmap(frame, matrix, paint);
                        if (frames++ == 0) {
                            media = media("video", scaled);
                        }
                        scaled.getPixels(pixels, 0, width, 0, 0, width, height);
                        Image image = codec.getInputImage(index);
                        fill(image, pixels, width, height);
                        codec.queueInputBuffer(index, 0, width * height * 3 / 2, time * 1000L, 0);
                    }
                }
                track = drain(codec, muxer, buffer, track, isEnd ? 10_000 : 0);
                isOut = track == -2;
            }
            done = isOut && frames > 0;
        } catch (Throwable e) {
            FileLog.e(e);
        } finally {
            decoder.recycle();
            try {
                if (codec != null) {
                    codec.release();
                }
                if (muxer != null) {
                    muxer.release();
                }
            } catch (Throwable e) {
                FileLog.e(e);
                done = false;
            }
        }
        if (!done || media == null || temp.length() == 0 || temp.length() > MAX_BYTES || !temp.renameTo(file(media))) {
            temp.delete();
            return null;
        }
        return media;
    }

    /** Writes what the encoder has made. Returns the track, or -2 after the last frame. */
    private static int drain(MediaCodec codec, MediaMuxer muxer, MediaCodec.BufferInfo info, int track, long wait) {
        while (true) {
            int index = codec.dequeueOutputBuffer(info, wait);
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.getOutputFormat());
                muxer.start();
            } else if (index >= 0) {
                ByteBuffer data = codec.getOutputBuffer(index);
                if (info.size > 0 && track >= 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                    data.position(info.offset);
                    data.limit(info.offset + info.size);
                    muxer.writeSampleData(track, data, info);
                }
                codec.releaseOutputBuffer(index, false);
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                    return -2;
                }
            } else {
                return track;
            }
        }
    }

    private static void fill(Image image, int[] pixels, int width, int height) {
        Image.Plane[] planes = image.getPlanes();
        ByteBuffer y = planes[0].getBuffer(), u = planes[1].getBuffer(), v = planes[2].getBuffer();
        int yRow = planes[0].getRowStride(), yStep = planes[0].getPixelStride(), row = planes[1].getRowStride(), step = planes[1].getPixelStride();
        int vRow = planes[2].getRowStride(), vStep = planes[2].getPixelStride();
        for (int line = 0; line < height; line++) {
            for (int x = 0; x < width; x++) {
                int pixel = pixels[line * width + x], r = (pixel >> 16) & 0xff, g = (pixel >> 8) & 0xff, b = pixel & 0xff;
                y.put(line * yRow + x * yStep, (byte) (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16));
                if ((line & 1) == 0 && (x & 1) == 0) {
                    u.put(line / 2 * row + x / 2 * step, (byte) (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128));
                    v.put(line / 2 * vRow + x / 2 * vStep, (byte) (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128));
                }
            }
        }
    }

    /** Sends the file; the answer is that of `/api/plus`. */
    static void upload(int account, JSONObject media, AstraBot.Callback callback) {
        String token = AstraBot.token(AstraBot.userId(account));
        if (!AstraBot.isAvailable() || token == null || AstraBot.isTest(account)) {
            callback.run(null, 0);
            return;
        }
        String address = AstraBot.server() + "/api/plus/media";
        AstraHttp.executor.execute(() -> {
            JSONObject object = null;
            int code = 0;
            try {
                File file = file(media);
                HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
                try {
                    connection.setRequestMethod("POST");
                    connection.setDoOutput(true);
                    connection.setConnectTimeout(20000);
                    connection.setReadTimeout(120000);
                    connection.setFixedLengthStreamingMode(file.length());
                    connection.setRequestProperty("User-Agent", "AstraGram-Android");
                    connection.setRequestProperty("Authorization", "Bearer " + token);
                    connection.setRequestProperty("Content-Type", "photo".equals(media.optString("kind")) ? "image/jpeg" : "video/mp4");
                    connection.setRequestProperty("x-color", "" + media.optInt("color"));
                    connection.setRequestProperty("x-crop", media.optInt("zoom", 1000) + "," + media.optInt("x", 500) + "," + media.optInt("y", 500));
                    try (InputStream input = new FileInputStream(file); OutputStream output = connection.getOutputStream()) {
                        byte[] buffer = new byte[65536];
                        int read;
                        while ((read = input.read(buffer)) > 0) {
                            output.write(buffer, 0, read);
                        }
                    }
                    code = connection.getResponseCode();
                    if (code == 200) {
                        java.util.Scanner scanner = new java.util.Scanner(connection.getInputStream(), "UTF-8").useDelimiter("\\A");
                        object = new JSONObject(scanner.hasNext() ? scanner.next() : "{}");
                    }
                } finally {
                    connection.disconnect();
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            JSONObject answer = object;
            int status = code;
            AndroidUtilities.runOnUIThread(() -> callback.run(answer, status));
        });
    }
}
