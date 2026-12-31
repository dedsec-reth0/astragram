package org.astragram;

import android.system.Os;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DispatchQueue;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.ImageLocation;
import org.telegram.messenger.MessageObject;
import org.telegram.tgnet.TLRPC;

import java.io.File;
import java.util.Arrays;

/**
 * Files of deleted messages. The server gives them out no longer, so they are kept next to the message database, where
 * clearing Telegram's cache does not reach them, within the space the user allows (`keptMediaLimitGB`).
 */
public class AstraKeptMedia {
    private static final DispatchQueue queue = new DispatchQueue("astraKeptMedia");

    private static File directory() {
        File directory = new File(ApplicationLoader.getFilesDirFixed(), "astragram_media");
        directory.mkdirs();
        return directory;
    }

    public static void keep(int account, TLRPC.Message message) {
        if (message == null || message.media == null) {
            return;
        }
        final TLRPC.Document document = message.media.document;
        final TLRPC.Photo photo = message.media.photo;
        if (document == null && photo == null) {
            return;
        }
        queue.postRunnable(() -> {
            File file = FileLoader.getInstance(account).getPathToMessage(message, false);
            if (file == null || file.getPath().isEmpty()) {
                return;
            }
            if (file.exists()) {
                copy(file, new File(directory(), file.getName()));
                trim();
                return;
            }
            // Not loaded yet: for a short while the server still gives the file out by its reference.
            if (document != null && document.size > 50L * 1024 * 1024) {
                return;
            }
            AndroidUtilities.runOnUIThread(() -> {
                MessageObject object = new MessageObject(account, message, false, false);
                if (document != null) {
                    FileLoader.getInstance(account).loadFile(document, object, FileLoader.PRIORITY_NORMAL_UP, message.media.ttl_seconds != 0 ? 1 : 0);
                } else {
                    TLRPC.PhotoSize size = FileLoader.getClosestPhotoSizeWithSize(photo.sizes, AndroidUtilities.getPhotoSize());
                    if (size != null) {
                        FileLoader.getInstance(account).loadFile(ImageLocation.getForPhoto(size, photo), object, "jpg", FileLoader.PRIORITY_NORMAL_UP, message.media.ttl_seconds != 0 ? 1 : 0);
                    }
                }
            });
            queue.postRunnable(() -> {
                if (file.exists()) {
                    copy(file, new File(directory(), file.getName()));
                    trim();
                }
            }, 60000);
        });
    }

    /** Puts a kept file back where Telegram looks for it, when its cache has been cleared. */
    public static void restore(int account, TLRPC.Message message) {
        if (message.media == null || message.media.document == null && message.media.photo == null) {
            return;
        }
        File file = FileLoader.getInstance(account).getPathToMessage(message, false);
        if (file == null || file.getPath().isEmpty() || file.exists()) {
            return;
        }
        File saved = new File(directory(), file.getName());
        if (saved.exists()) {
            copy(saved, file);
        }
    }

    /** Whether a copy of the message's file is kept apart from the cache. */
    static boolean has(int account, TLRPC.Message message) {
        File file = FileLoader.getInstance(account).getPathToMessage(message, false);
        return file != null && !file.getName().isEmpty() && (new File(directory(), file.getName()).exists() || new File(directory(), file.getName() + ".enc").exists());
    }

    private static void copy(File from, File to) {
        if (to.exists()) {
            return;
        }
        try {
            if (to.getParentFile() != null) {
                to.getParentFile().mkdirs();
            }
            Os.link(from.getPath(), to.getPath());
        } catch (Throwable link) {
            // Another volume, or a system that forbids hard links.
            try {
                AndroidUtilities.copyFile(from, to);
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
    }

    /** "Burn now": the media expires as Telegram would have made it expire. */
    static void burn(int account, org.telegram.messenger.MessageObject message) {
        File file = FileLoader.getInstance(account).getPathToMessage(message.messageOwner);
        if (file != null && !file.getName().isEmpty()) {
            String name = file.getName();
            new File(directory(), name).delete();
            new File(directory(), name + ".enc").delete();
        }
        if (message.messageOwner.media != null) {
            java.util.ArrayList<File> files = new java.util.ArrayList<>();
            if (file != null) {
                files.add(file);
                files.add(new File(file.getPath() + ".enc"));
            }
            FileLoader.getInstance(account).deleteFiles(files, 0);
        }
        java.util.ArrayList<Integer> ids = new java.util.ArrayList<>();
        ids.add(message.getId());
        org.telegram.messenger.MessagesStorage.getInstance(account).astraExpireMedia(message.getDialogId(), ids);
    }

    static long size() {
        long size = 0;
        File[] files = directory().listFiles();
        if (files != null) {
            for (File file : files) {
                size += file.length();
            }
        }
        return size;
    }

    private static void trim() {
        int limit = AstraConfig.keptMediaLimitGB;
        File[] files = directory().listFiles();
        if (limit <= 0 || files == null) {
            return;
        }
        long size = size();
        long allowed = limit * 1024L * 1024L * 1024L;
        if (size <= allowed) {
            return;
        }
        Arrays.sort(files, (a, b) -> Long.compare(a.lastModified(), b.lastModified()));
        for (File file : files) {
            if (size <= allowed) {
                break;
            }
            size -= file.length();
            file.delete();
        }
    }

    static void clear() {
        File[] files = directory().listFiles();
        if (files != null) {
            for (File file : files) {
                file.delete();
            }
        }
    }
}
