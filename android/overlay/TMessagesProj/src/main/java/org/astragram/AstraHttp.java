package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Small HTTPS client for AstraGram's own services. Callbacks run on the main thread; code 0 means no connection. */
public class AstraHttp {
    public interface Callback {
        void run(int code, String body);
    }

    public interface FileCallback {
        void run(File file);
    }

    public interface Progress {
        void run(long loaded, long total);
    }

    public static final ExecutorService executor = Executors.newFixedThreadPool(3);
    private static final int MAX_BODY = 16 * 1024 * 1024;

    public static void get(String url, Map<String, String> headers, Callback callback) {
        request("GET", url, headers, null, 20000, callback);
    }

    public static void postJson(String url, Map<String, String> headers, String json, Callback callback) {
        request("POST", url, headers, json, 60000, callback);
    }

    public static void request(String method, String url, Map<String, String> headers, String json, int timeout, Callback callback) {
        executor.execute(() -> {
            int code = 0;
            String body = "";
            try {
                StringBuilder result = new StringBuilder();
                code = requestSync(method, url, headers, json, timeout, result);
                body = result.toString();
            } catch (Throwable e) {
                FileLog.e(e);
                android.util.Log.w("AstraGram", "no answer: " + e.getClass().getSimpleName());
            }
            final int finalCode = code;
            final String finalBody = body;
            AndroidUtilities.runOnUIThread(() -> callback.run(finalCode, finalBody));
        });
    }

    public static int requestSync(String method, String url, Map<String, String> headers, String json, int timeout, StringBuilder out) throws Exception {
        HttpURLConnection connection = open(url, headers, timeout);
        try {
            connection.setRequestMethod(method);
            if (json != null) {
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", "application/json");
                try (OutputStream stream = connection.getOutputStream()) {
                    stream.write(json.getBytes(StandardCharsets.UTF_8));
                }
            }
            int code = connection.getResponseCode();
            InputStream stream = code >= 400 ? connection.getErrorStream() : connection.getInputStream();
            if (stream != null) {
                try (InputStream input = stream) {
                    ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                    byte[] buffer = new byte[16384];
                    int read;
                    while ((read = input.read(buffer)) > 0 && bytes.size() < MAX_BODY) {
                        bytes.write(buffer, 0, read);
                    }
                    out.append(new String(bytes.toByteArray(), StandardCharsets.UTF_8));
                }
            }
            return code;
        } finally {
            connection.disconnect();
        }
    }

    private static HttpURLConnection open(String url, Map<String, String> headers, int timeout) throws Exception {
        // The emulator's way to the computer it runs on, for the checks of a debug build only.
        boolean local = url.startsWith("http://10.0.2.2:") && (org.telegram.messenger.ApplicationLoader.applicationContext.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0;
        if (!url.startsWith("https://") && !local) {
            throw new IllegalArgumentException("only https");
        }
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(Math.min(timeout, 20000));
        connection.setReadTimeout(timeout);
        connection.setUseCaches(false);
        connection.setRequestProperty("User-Agent", "AstraGram-Android");
        if (headers != null) {
            for (Map.Entry<String, String> header : headers.entrySet()) {
                connection.setRequestProperty(header.getKey(), header.getValue());
            }
        }
        return connection;
    }

    /** Downloads to {@code target} through a temporary file; the callback gets null when it failed. */
    public static void download(String url, File target, Progress progress, FileCallback callback) {
        download(url, target, Long.MAX_VALUE, progress, callback);
    }

    /** The same for an address from a stranger: nothing longer than {@code limit} bytes reaches the disk. */
    static void download(String url, File target, long limit, Progress progress, FileCallback callback) {
        executor.execute(() -> {
            File result = null;
            File temp = new File(target.getPath() + ".part");
            try {
                HttpURLConnection connection = open(url, null, 30000);
                try {
                    if (connection.getResponseCode() == 200) {
                        long total = connection.getContentLength();
                        long loaded = 0;
                        try (InputStream input = connection.getInputStream(); FileOutputStream output = new FileOutputStream(temp)) {
                            byte[] buffer = new byte[65536];
                            int read;
                            long shown = 0;
                            while ((read = input.read(buffer)) > 0) {
                                loaded += read;
                                if (loaded > limit) {
                                    throw new java.io.IOException("too long");
                                }
                                output.write(buffer, 0, read);
                                if (progress != null && loaded - shown > 200000) {
                                    shown = loaded;
                                    final long value = loaded;
                                    AndroidUtilities.runOnUIThread(() -> progress.run(value, total));
                                }
                            }
                        }
                        if ((total <= 0 || loaded == total) && temp.renameTo(target)) {
                            result = target;
                        }
                    }
                } finally {
                    connection.disconnect();
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            if (result == null) {
                temp.delete();
            }
            final File file = result;
            AndroidUtilities.runOnUIThread(() -> callback.run(file));
        });
    }
}
