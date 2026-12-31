package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.ImageLocation;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.Utilities;
import org.telegram.messenger.secretmedia.EncryptedFileInputStream;
import org.telegram.tgnet.TLRPC;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;

/** The file of a message, loaded if it is not on the device yet. */
public class AstraMedia {
    public interface FileCallback {
        void run(File file);
    }

    /** The message's file, a readable copy when Telegram keeps it encrypted (view-once media); null when missing. */
    static File local(MessageObject message) {
        String attach = message.messageOwner.attachPath;
        if (attach != null && !attach.isEmpty()) {
            File file = new File(attach);
            if (file.exists()) {
                return file;
            }
        }
        File file = FileLoader.getInstance(message.currentAccount).getPathToMessage(message.messageOwner);
        if (file == null || file.getPath().isEmpty()) {
            return null;
        }
        if (file.exists() && !file.getName().endsWith(".enc")) {
            return file;
        }
        File encrypted = file.getName().endsWith(".enc") ? file : new File(file.getPath() + ".enc");
        File key = new File(FileLoader.getInternalCacheDir(), encrypted.getName() + ".key");
        if (!encrypted.exists() || !key.exists()) {
            return null;
        }
        File directory = new File(ApplicationLoader.applicationContext.getCacheDir(), "sharing");
        directory.mkdirs();
        File result = new File(directory, encrypted.getName().replace(".enc", ""));
        try (InputStream input = new EncryptedFileInputStream(encrypted, key); OutputStream output = new FileOutputStream(result)) {
            byte[] buffer = new byte[65536];
            int read;
            while ((read = input.read(buffer, 0, buffer.length)) > 0) {
                output.write(buffer, 0, read);
            }
            return result;
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    public static boolean has(MessageObject message) {
        return message.getDocument() != null || message.messageOwner.media != null && message.messageOwner.media.photo != null;
    }

    /** The message is a file itself: not a text whose link preview or single emoji has one. */
    static boolean isFile(MessageObject message) {
        TLRPC.MessageMedia media = message.messageOwner.media;
        return media != null && !(media instanceof TLRPC.TL_messageMediaEmpty) && !(media instanceof TLRPC.TL_messageMediaWebPage)
            && !(media instanceof TLRPC.TL_messageMediaGame) && has(message);
    }

    public static void file(MessageObject message, FileCallback callback) {
        file(message, 120000, callback);
    }

    static void file(MessageObject message, long timeout, FileCallback callback) {
        Utilities.globalQueue.postRunnable(() -> {
            File here = local(message);
            if (here == null) {
                AstraKeptMedia.restore(message.currentAccount, message.messageOwner, (long[]) null);
                here = local(message);
            }
            final File file = here;
            AndroidUtilities.runOnUIThread(() -> {
                if (file != null) {
                    callback.run(file);
                } else {
                    load(message, timeout, callback);
                }
            });
        });
    }

    private static void load(MessageObject message, long wait, FileCallback callback) {
        int account = message.currentAccount;
        String name = message.getFileName();
        if (name == null || name.isEmpty()) {
            callback.run(null);
            return;
        }
        NotificationCenter center = NotificationCenter.getInstance(account);
        NotificationCenter.NotificationCenterDelegate[] observer = new NotificationCenter.NotificationCenterDelegate[1];
        Runnable[] timeout = new Runnable[1];
        boolean[] done = new boolean[1]; // the observer goes away later: a second notice must not answer again
        observer[0] = (id, acc, args) -> {
            if (done[0] || !name.equals(args[0])) {
                return;
            }
            done[0] = true;
            AndroidUtilities.cancelRunOnUIThread(timeout[0]);
            AndroidUtilities.runOnUIThread(() -> {
                center.removeObserver(observer[0], NotificationCenter.fileLoaded);
                center.removeObserver(observer[0], NotificationCenter.fileLoadFailed);
            });
            Utilities.globalQueue.postRunnable(() -> {
                File file = local(message);
                AndroidUtilities.runOnUIThread(() -> callback.run(file));
            });
        };
        timeout[0] = () -> {
            done[0] = true;
            center.removeObserver(observer[0], NotificationCenter.fileLoaded);
            center.removeObserver(observer[0], NotificationCenter.fileLoadFailed);
            callback.run(null);
        };
        center.addObserver(observer[0], NotificationCenter.fileLoaded);
        center.addObserver(observer[0], NotificationCenter.fileLoadFailed);
        AndroidUtilities.runOnUIThread(timeout[0], wait);
        TLRPC.Document document = message.getDocument();
        if (document != null) {
            FileLoader.getInstance(account).loadFile(document, message, FileLoader.PRIORITY_HIGH, message.shouldEncryptPhotoOrVideo() ? 2 : 0);
        } else {
            TLRPC.PhotoSize size = FileLoader.getClosestPhotoSizeWithSize(message.photoThumbs, AndroidUtilities.getPhotoSize());
            if (size != null) {
                FileLoader.getInstance(account).loadFile(ImageLocation.getForObject(size, message.photoThumbsObject), message, "jpg", FileLoader.PRIORITY_HIGH, message.shouldEncryptPhotoOrVideo() ? 2 : 0);
            }
        }
    }
}
