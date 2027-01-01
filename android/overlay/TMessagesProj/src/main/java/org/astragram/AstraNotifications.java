package org.astragram;

import androidx.core.content.pm.ShortcutManagerCompat;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Locale;
import org.telegram.tlgen.*;

/** Which messages notify, and what a notification may tell. */
public class AstraNotifications {
    /** Account and chat -> the times of the messages "Send via schedule" scheduled by itself. */
    private static final HashMap<String, ArrayList<Integer>> scheduled = new HashMap<>();

    static void noteScheduled(int account, long dialogId, int time) {
        synchronized (scheduled) {
            ArrayList<Integer> times = scheduled.get(account + ":" + dialogId);
            if (times == null) {
                scheduled.put(account + ":" + dialogId, times = new ArrayList<>());
            }
            times.add(time);
            if (times.size() > 100) {
                times.remove(0);
            }
        }
    }

    /** The user has just sent it: its arrival from the schedule needs no banner. */
    private static boolean isAutoScheduled(int account, MessageObject message) {
        if (!message.isOutOwner()) {
            return false;
        }
        synchronized (scheduled) {
            ArrayList<Integer> times = scheduled.get(account + ":" + message.getDialogId());
            if (times == null) {
                return false;
            }
            for (Iterator<Integer> iterator = times.iterator(); iterator.hasNext(); ) {
                int delay = message.messageOwner.date - iterator.next();
                // The server may send it some seconds after its time.
                if (delay >= -2 && delay <= 30) {
                    return true;
                }
            }
        }
        return false;
    }

    /** Whether the message must not notify at all. */
    public static boolean skips(int account, MessageObject message) {
        if (message == null || message.messageOwner == null) {
            return false;
        }
        return AstraHiddenChats.isHidden(account, message.getDialogId()) || isAutoScheduled(account, message) || !message.isOauthPush && !message.isStoryPush && AstraMessageFilter.hides(message);
    }

    /** One of the user's words is in it: it notifies even in a muted chat. */
    public static boolean isAlert(MessageObject message) {
        ArrayList<String> words = AstraConfig.keywordAlerts;
        if (words.isEmpty() || message == null || message.messageOwner == null || message.messageOwner.message == null || message.isOutOwner()) {
            return false;
        }
        String text = message.messageOwner.message.toLowerCase(Locale.ROOT);
        for (String word : words) {
            if (!word.trim().isEmpty() && text.contains(word.trim().toLowerCase(Locale.ROOT))) {
                return true;
            }
        }
        return false;
    }

    /** A mention or a pin: with the setting on, it notifies in a muted chat too, without a sound. */
    public static boolean isQuiet(MessageObject message) {
        return AstraConfig.quietMentionsAndPins && message != null && message.messageOwner != null && !message.isOutOwner()
            && (message.messageOwner.mentioned || message.messageOwner.action instanceof TLGen_MessageAction_messageActionPinMessage);
    }

    /** Whether a notification may name neither the chat nor the text. */
    public static boolean conceals(int account, long dialogId) {
        return AstraLock.isLocked(account, dialogId);
    }

    /** Whether the system learns nothing of the chat: the shortcut carries its name, and a bubble opens it without asking. */
    public static boolean hasNoShortcut(int account, long dialogId) {
        return conceals(account, dialogId) || AstraHiddenChats.isHiddenByAny(account, dialogId);
    }

    /** Takes back what the system learned of the chats before they were hidden or locked. */
    static void removeShortcuts() {
        ArrayList<String> ids = new ArrayList<>();
        for (long id : AstraConfig.lockedChats) {
            ids.add("ndid_" + id);
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                for (long id : AstraHiddenChats.allHidden(account)) {
                    ids.add("ndid_" + id);
                }
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        Utilities.globalQueue.postRunnable(() -> {
            try {
                ShortcutManagerCompat.removeLongLivedShortcuts(ApplicationLoader.applicationContext, ids);
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }
}
