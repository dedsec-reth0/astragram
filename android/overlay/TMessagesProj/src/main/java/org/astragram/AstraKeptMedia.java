package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.net.ConnectivityManager;
import android.os.Build;
import android.system.Os;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.DispatchQueue;
import org.telegram.messenger.DownloadController;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.ImageLocation;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.StatsController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.Cells.ChatMessageCell;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;

/**
 * Files of deleted messages and of view-once media. The server gives them out no longer, so they are kept next to the
 * message database, where clearing Telegram's cache does not reach them, within the space the user allows
 * (`keptMediaLimitGB`). Each account has its own folder; files kept before that lie beside those folders until
 * {@link #migrate} has moved them.
 */
public class AstraKeptMedia {
    private static final DispatchQueue queue = new DispatchQueue("astraKeptMedia");
    private static final long LARGEST = 150L * 1024 * 1024;
    private static final long LARGEST_AHEAD = 20L * 1024 * 1024;
    private static final int[] CHECKS = {10, 30, 60, 120, 300, 600, 1200, 1800};
    /** View-once media whose file was looked at since the launch. */
    private static final HashSet<String> seen = new HashSet<>();

    /** One file of a message: its place in Telegram's cache (null when only the name was asked) and its name here. */
    private static class Part {
        File path;
        String name;
        String fileName;
        TLRPC.Document document;
    }

    private static long user(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    private static File root() {
        File directory = new File(ApplicationLoader.getFilesDirFixed(), "astragram_media");
        directory.mkdirs();
        return directory;
    }

    private static File directory(long user) {
        File directory = new File(root(), "" + user);
        directory.mkdirs();
        return directory;
    }

    private static File[] files(File directory) {
        File[] files = directory.listFiles(File::isFile);
        return files == null ? new File[0] : files;
    }

    /** A photo may be loaded in either of two sizes, and a live photo has a video too. {@code account} -1: names only. */
    private static ArrayList<Part> parts(int account, TLRPC.Message message) {
        ArrayList<Part> parts = new ArrayList<>();
        TLRPC.MessageMedia media = message == null ? null : message.media;
        if (!(media instanceof TLRPC.TL_messageMediaPhoto) && !(media instanceof TLRPC.TL_messageMediaDocument)) {
            return parts;
        }
        if (media instanceof TLRPC.TL_messageMediaPhoto && media.photo != null) {
            TLRPC.PhotoSize best = FileLoader.getClosestPhotoSizeWithSize(media.photo.sizes, AndroidUtilities.getPhotoSize(true), false, null, true);
            TLRPC.PhotoSize usual = FileLoader.getClosestPhotoSizeWithSize(media.photo.sizes, AndroidUtilities.getPhotoSize(), false, null, true);
            add(parts, account, message, best);
            if (usual != best) {
                add(parts, account, message, usual);
            }
        }
        if (media.document != null && !(media.document instanceof TLRPC.TL_documentEmpty)) {
            add(parts, account, message, media.document);
        }
        return parts;
    }

    private static void add(ArrayList<Part> parts, int account, TLRPC.Message message, TLObject attach) {
        try {
            Part part = new Part();
            part.fileName = attach == null ? null : FileLoader.getAttachFileName(attach);
            if (part.fileName == null || part.fileName.isEmpty()) {
                return;
            }
            part.name = MessageObject.getDialogId(message) + "_" + part.fileName;
            part.document = attach instanceof TLRPC.Document ? (TLRPC.Document) attach : null;
            if (account >= 0) {
                part.path = FileLoader.getInstance(account).getPathToAttach(attach, null, message.media.ttl_seconds != 0, false);
                if (part.path == null || part.path.getName().isEmpty()) {
                    return;
                }
            }
            parts.add(part);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static File encrypted(File file) {
        return new File(file.getPath() + ".enc");
    }

    private static File key(File encrypted) {
        return new File(FileLoader.getInternalCacheDir(), encrypted.getName() + ".key");
    }

    /** A file kept before each account had its folder. A document of another size only has the same name. */
    private static File old(Part part) {
        String[] names = {part.path == null ? "" : part.path.getName(), part.fileName, part.document == null ? "" : FileLoader.getDocumentFileName(part.document)};
        for (String name : names) {
            File file = name == null || name.isEmpty() ? null : new File(root(), name);
            if (file != null && file.isFile() && (part.document == null || part.document.size == file.length())) {
                return file;
            }
        }
        return null;
    }

    // Keeping.

    /** Copies what this device has of the message, no more than {@code budget} allows (null: any size). */
    private static boolean save(int account, long user, TLRPC.Message message, long[] budget) {
        boolean saved = false;
        for (Part part : parts(account, message)) {
            File kept = new File(directory(user), part.name);
            File encrypted = encrypted(part.path);
            if (kept.exists() || encrypted(kept).exists()) {
                saved = true;
            } else if (encrypted.exists() && key(encrypted).exists()) {
                saved |= spend(encrypted, budget) && copy(key(encrypted), new File(kept.getPath() + ".enc.key")) && copy(encrypted, encrypted(kept));
            } else if (part.path.exists()) {
                saved |= spend(part.path, budget) && copy(part.path, kept);
            }
        }
        return saved;
    }

    private static boolean spend(File file, long[] budget) {
        if (budget == null) {
            return true;
        }
        if (file.length() > budget[0]) {
            return false;
        }
        budget[0] -= file.length();
        return true;
    }

    public static void keep(int account, TLRPC.Message message) {
        if (parts(-1, message).isEmpty()) {
            return;
        }
        final long user = user(account);
        queue.postRunnable(() -> {
            if (save(account, user, message, null)) {
                trim(user);
            } else {
                load(account, user, message);
            }
        });
    }

    /** The message is about to leave this device together with its file, so the copy is made at once if it is small. */
    static boolean keepNow(int account, TLRPC.Message message, long[] budget) {
        final long user = user(account);
        if (!save(account, user, message, budget)) {
            return false;
        }
        queue.postRunnable(() -> trim(user));
        return true;
    }

    /** View-once media was opened: the server forgets its file now. */
    public static void keepOpened(int account, TLRPC.Message message) {
        if (parts(-1, message).isEmpty()) {
            return;
        }
        final long user = user(account);
        queue.postRunnable(() -> {
            if (save(account, user, message, null)) {
                trim(user);
            } else {
                check(account, user, message, 0);
            }
        });
    }

    /** Not loaded yet: for a short while the server still gives the file out by its reference. */
    private static void load(int account, long user, TLRPC.Message message) {
        final TLRPC.Document document = message.media.document;
        final TLRPC.Photo photo = message.media.photo;
        if (document != null && document.size > LARGEST || !mayLoad(account, message)) {
            return;
        }
        AndroidUtilities.runOnUIThread(() -> {
            if (user(account) == user) {
                load(account, message, document, photo, FileLoader.PRIORITY_NORMAL_UP);
                check(account, user, message, 0);
            }
        });
    }

    private static void load(int account, TLRPC.Message message, TLRPC.Document document, TLRPC.Photo photo, int priority) {
        MessageObject object = new MessageObject(account, message, false, false);
        int cache = message.media.ttl_seconds != 0 ? 1 : 0;
        if (photo != null) {
            TLRPC.PhotoSize size = FileLoader.getClosestPhotoSizeWithSize(photo.sizes, AndroidUtilities.getPhotoSize());
            if (size != null && size.location != null) {
                FileLoader.getInstance(account).loadFile(ImageLocation.getForPhoto(size, photo), object, "jpg", priority, cache);
            }
        } else if (document != null) {
            FileLoader.getInstance(account).loadFile(document, object, priority, cache);
        }
    }

    private static void check(int account, long user, TLRPC.Message message, int step) {
        queue.postRunnable(() -> {
            if (user(account) != user) {
                return;
            }
            if (save(account, user, message, null)) {
                trim(user);
            } else if (step + 1 < CHECKS.length) {
                check(account, user, message, step + 1);
            }
        }, (CHECKS[step] - (step == 0 ? 0 : CHECKS[step - 1])) * 1000L);
    }

    /** The network's own limits: automatic downloads switched off for it, roaming, the system's Data Saver. */
    private static boolean mayLoad(int account, TLRPC.Message message) {
        DownloadController downloads = DownloadController.getInstance(account);
        if (downloads.getAutodownloadMask() == 0) {
            return false;
        }
        int network = ApplicationLoader.getAutodownloadNetworkType();
        if (network == StatsController.TYPE_ROAMING) {
            return downloads.canDownloadMedia(message) == 1;
        }
        if (network != StatsController.TYPE_WIFI && Build.VERSION.SDK_INT >= 24) {
            ConnectivityManager manager = (ConnectivityManager) ApplicationLoader.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE);
            return manager == null || manager.getRestrictBackgroundStatus() != ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED;
        }
        return true;
    }

    /**
     * A new message was stored. Once it is deleted its file cannot be had any more, so photos, voice messages and round
     * videos are loaded when they come. A channel's photos are many and rarely deleted: not over mobile data.
     */
    public static void onReceived(int account, TLRPC.Message message) {
        if (!AstraConfig.keepDeletedMessagesInChat && !AstraConfig.saveDeletedMessages || message.out || message.id <= 0 || message.media == null || message.media.ttl_seconds != 0 || message.noforwards) {
            return;
        }
        final TLRPC.Document document = message.media instanceof TLRPC.TL_messageMediaDocument ? message.media.document : null;
        final TLRPC.Photo photo = message.media instanceof TLRPC.TL_messageMediaPhoto ? message.media.photo : null;
        if (photo == null && (document == null || document.size > LARGEST_AHEAD || !MessageObject.isVoiceDocument(document) && !MessageObject.isRoundVideoDocument(document))) {
            return;
        }
        long dialogId = MessageObject.getDialogId(message);
        if (DialogObject.isEncryptedDialog(dialogId)) {
            return;
        }
        boolean wifi = ApplicationLoader.getAutodownloadNetworkType() == StatsController.TYPE_WIFI;
        if (message.date < System.currentTimeMillis() / 1000 - (wifi ? 24 * 3600 : 15 * 60)) {
            return;
        }
        if (dialogId < 0) {
            TLGen_Chat chat = MessagesController.getInstance(account).getChat(-dialogId);
            if (chat != null && chat.noforwards || ChatObject.isChannelAndNotMegaGroup(chat) && (document != null || !wifi || !AstraConfig.saveDeletedInChannels)) {
                return;
            }
        }
        if (!mayLoad(account, message)) {
            return;
        }
        final long user = user(account);
        AndroidUtilities.runOnUIThread(() -> {
            if (user(account) == user) {
                load(account, message, document, photo, FileLoader.PRIORITY_LOW);
            }
        });
    }

    // Bringing back.

    /**
     * Puts a kept file back where Telegram looks for it, when its cache has been cleared. Copies no more than
     * {@code budget} allows (null: any size); a file left out comes back when its message is shown.
     */
    static File restore(int account, TLRPC.Message message, long[] budget) {
        File result = null;
        for (Part part : parts(account, message)) {
            File file = restore(user(account), part, budget);
            if (result == null || !result.exists() && file.exists()) {
                result = file;
            }
        }
        return result;
    }

    private static File restore(long user, Part part, long[] budget) {
        File encrypted = encrypted(part.path);
        if (part.path.exists() || encrypted.exists() && key(encrypted).exists()) {
            return part.path.exists() ? part.path : encrypted;
        }
        File kept = new File(directory(user), part.name);
        File keptKey = new File(kept.getPath() + ".enc.key");
        if (encrypted(kept).exists() && keptKey.exists()) {
            // Another key belongs to a file that is being loaded anew.
            if ((!key(encrypted).exists() || same(key(encrypted), keptKey)) && fits(encrypted(kept), budget) && copy(keptKey, key(encrypted))) {
                encrypted.delete();
                copy(encrypted(kept), encrypted);
            }
            return encrypted;
        }
        File from = kept.exists() ? kept : old(part);
        if (from != null && fits(from, budget)) {
            copy(from, part.path);
        }
        return part.path;
    }

    private static boolean fits(File file, long[] budget) {
        return budget == null || file.length() <= 1024 * 1024 && spend(file, budget);
    }

    private static boolean same(File a, File b) {
        if (a.length() != b.length()) {
            return false;
        }
        try (InputStream first = new FileInputStream(a); InputStream second = new FileInputStream(b)) {
            for (int each; (each = first.read()) != -1; ) {
                if (each != second.read()) {
                    return false;
                }
            }
            return true;
        } catch (Throwable e) {
            return false;
        }
    }

    /** The same off the main thread; {@code done} runs on the main one. */
    static void restore(int account, TLRPC.Message message, Runnable done) {
        queue.postRunnable(() -> {
            try {
                restore(account, message, (long[]) null);
            } catch (Throwable e) {
                FileLog.e(e);
            }
            AndroidUtilities.runOnUIThread(done);
        });
    }

    /** A message is about to be shown, in {@code cell} or in the viewer (null): the file of a deleted one comes back. */
    public static void show(MessageObject message, ChatMessageCell cell) {
        if (message == null || message.messageOwner == null) {
            return;
        }
        final boolean once = message.isSecretMedia() && message.getId() > 0 && !message.scheduled && AstraDeleted.keepsViewOnce(message.messageOwner, message.getDialogId());
        if (!once && !AstraDeleted.isDeleted(message) || !AstraMedia.has(message)) {
            return;
        }
        final int account = message.currentAccount;
        if (message.mediaExists() || message.attachPathExists) {
            if (once && !message.isContentUnread() && seen.add(user(account) + "_" + message.getDialogId() + "_" + message.getId())) {
                keepOpened(account, message.messageOwner);
            }
            return;
        }
        queue.postRunnable(() -> {
            File file;
            try {
                file = restore(account, message.messageOwner, (long[]) null);
            } catch (Throwable e) {
                FileLog.e(e);
                return;
            }
            if (file == null || !file.exists()) {
                return;
            }
            AndroidUtilities.runOnUIThread(() -> {
                message.checkMediaExistance(false);
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.fileLoaded, message.getFileName(), file);
                if (cell != null && cell.getMessageObject() == message && cell.isAttachedToWindow()) {
                    // The picture may already be asked from the server, which no longer has it.
                    cell.getPhotoImage().cancelLoadImage();
                    message.forceUpdate = true;
                    cell.setIsUpdating(true);
                    cell.setMessageObject(message, cell.getCurrentMessagesGroup(), cell.isPinnedBottom(), cell.isPinnedTop(), cell.isFirstInChat(), cell.isLastInChatList());
                    cell.setIsUpdating(false);
                }
            });
        });
    }

    /** Whether a copy of the message's file is kept apart from the cache. */
    static boolean has(int account, TLRPC.Message message) {
        for (Part part : parts(account, message)) {
            File kept = new File(directory(user(account)), part.name);
            if (kept.exists() || encrypted(kept).exists() || old(part) != null) {
                return true;
            }
        }
        return false;
    }

    private static boolean link(File from, File to) {
        try {
            if (to.getParentFile() != null) {
                to.getParentFile().mkdirs();
            }
            Os.link(from.getPath(), to.getPath());
            return true;
        } catch (Throwable e) {
            // Another volume, or a system that forbids hard links.
            return false;
        }
    }

    /** The name appears only with the whole file behind it, since others take a file that exists for a complete one. */
    private static boolean copy(File from, File to) {
        if (to.exists() || link(from, to)) {
            return true;
        }
        File part = new File(to.getPath() + ".astra");
        try {
            if (AndroidUtilities.copyFile(from, part) && part.length() == from.length() && part.renameTo(to)) {
                return true;
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        part.delete();
        return false;
    }

    // Removing.

    /** "Burn now": the media expires as Telegram would have made it expire. */
    static void burn(int account, MessageObject message) {
        ArrayList<File> files = new ArrayList<>();
        for (Part part : parts(account, message.messageOwner)) {
            remove(user(account), part);
            File old = old(part);
            if (old != null) {
                old.delete();
            }
            new File(shared(), part.path.getName()).delete();
            // Telegram deletes the encrypted file first, and the plain one only where there is no other.
            files.add(part.path);
            files.add(part.path);
        }
        FileLoader.getInstance(account).deleteFiles(files, 0);
        ArrayList<Integer> ids = new ArrayList<>();
        ids.add(message.getId());
        MessagesStorage.getInstance(account).astraExpireMedia(message.getDialogId(), ids);
    }

    private static void remove(long user, Part part) {
        File kept = new File(directory(user), part.name);
        kept.delete();
        encrypted(kept).delete();
        new File(kept.getPath() + ".enc.key").delete();
    }

    /** The files of removed records, but those that a record which {@code stays} shows too. */
    static void remove(long user, ArrayList<TLRPC.Message> gone, ArrayList<TLRPC.Message> stays) {
        HashMap<String, Part> parts = new HashMap<>();
        for (TLRPC.Message message : gone) {
            for (Part part : parts(-1, message)) {
                parts.put(part.name, part);
            }
        }
        if (parts.isEmpty()) {
            return;
        }
        for (TLRPC.Message message : stays) {
            for (Part part : parts(-1, message)) {
                parts.remove(part.name);
            }
        }
        queue.postRunnable(() -> {
            for (Part part : parts.values()) {
                remove(user, part);
            }
        });
    }

    /** The account is logged out. */
    static void removeAll(long user) {
        queue.postRunnable(() -> {
            File directory = directory(user);
            for (File file : files(directory)) {
                file.delete();
            }
            directory.delete();
        });
    }

    /** Files that no record names, from before each account had its folder. */
    static void removeOld() {
        queue.postRunnable(() -> {
            for (File file : files(root())) {
                file.delete();
            }
        });
    }

    /** Readable copies made for saving and sharing (AstraMedia). */
    private static File shared() {
        return new File(ApplicationLoader.applicationContext.getCacheDir(), "sharing");
    }

    static void clearShared() {
        Utilities.globalQueue.postRunnable(() -> {
            for (File file : files(shared())) {
                file.delete();
            }
        });
    }

    static long size(long user, boolean withOld) {
        long size = 0;
        for (File file : files(directory(user))) {
            size += file.length();
        }
        if (withOld) {
            for (File file : files(root())) {
                size += file.length();
            }
        }
        return size;
    }

    private static void trim(long user) {
        int limit = AstraConfig.keptMediaLimitGB;
        if (limit <= 0) {
            return;
        }
        long size = size(user, false);
        long allowed = limit * 1024L * 1024L * 1024L;
        if (size <= allowed) {
            return;
        }
        File[] files = files(directory(user));
        // By the time a file came here: the one of its content may be the original's, years ago.
        HashMap<File, Long> times = new HashMap<>();
        for (File file : files) {
            long time = file.lastModified() / 1000;
            try {
                time = Os.stat(file.getPath()).st_ctime;
            } catch (Exception e) {
                FileLog.e(e);
            }
            times.put(file, time);
        }
        Arrays.sort(files, (a, b) -> Long.compare(times.get(a), times.get(b)));
        for (File file : files) {
            if (size <= allowed) {
                break;
            }
            if (file.getName().endsWith(".enc.key")) {
                continue; // it goes with its file
            }
            size -= file.length();
            file.delete();
            new File(file.getPath() + ".key").delete();
        }
    }

    /** Once: gives the files of the common folder to the accounts whose records name them. Runs on the database's queue. */
    static void migrate(SQLiteDatabase db) {
        SharedPreferences prefs = MessagesController.getGlobalMainSettings();
        if (prefs.getBoolean("astra_media_split", false)) {
            return;
        }
        if (files(root()).length > 0) {
            HashMap<File, ArrayList<File>> targets = new HashMap<>();
            for (String table : new String[]{"deleted", "edits"}) {
                try (Cursor cursor = db.rawQuery("SELECT user, dialog, mid, data FROM " + table, null)) {
                    while (cursor.moveToNext()) {
                        long user = cursor.getLong(0);
                        for (Part part : parts(-1, AstraDeleted.read(cursor.getBlob(3), user, cursor.getLong(1), cursor.getInt(2), 0))) {
                            File old = old(part);
                            File target = new File(directory(user), part.name);
                            if (old == null || target.exists()) {
                                continue;
                            }
                            ArrayList<File> list = targets.get(old);
                            if (list == null) {
                                targets.put(old, list = new ArrayList<>());
                            }
                            if (!list.contains(target)) {
                                list.add(target);
                            }
                        }
                    }
                }
            }
            for (HashMap.Entry<File, ArrayList<File>> entry : targets.entrySet()) {
                ArrayList<File> list = entry.getValue();
                boolean copied = true;
                for (int i = 1; i < list.size(); i++) {
                    copied &= copy(entry.getKey(), list.get(i));
                }
                if (copied) {
                    entry.getKey().renameTo(list.get(0));
                } else {
                    copy(entry.getKey(), list.get(0));
                }
            }
        }
        prefs.edit().putBoolean("astra_media_split", true).apply();
    }
}
