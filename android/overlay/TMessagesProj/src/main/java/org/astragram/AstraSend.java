package org.astragram;

import android.os.SystemClock;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.VideoEditedInfo;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.SerializedData;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.BulletinFactory;

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;

/** What happens to a message on its way out: templates, plugins, "without sound", "via schedule". */
public class AstraSend {
    /** "Send via schedule": how far ahead a text is scheduled, in seconds. */
    private static final int DELAY = 12;

    /** Album id -> its time: Telegram sends an album whole only when every message has the same one. */
    private static final LinkedHashMap<String, Integer> albumTimes = new LinkedHashMap<String, Integer>() {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, Integer> eldest) {
            return size() > 50;
        }
    };

    /** Changes the message as the settings ask. False: nothing is sent (a plugin said so). */
    public static boolean prepare(int account, SendMessagesHelper.SendMessageParams message) {
        if (message.retryMessageObject != null || message.peer == 0) {
            return true;
        }
        boolean template = message.quick_reply_shortcut != null || message.quick_reply_shortcut_id != 0
            || message.sendMessageChatArguments != null && (message.sendMessageChatArguments.quickReplyShortcut != null || message.sendMessageChatArguments.quickReplyShortcutId != 0 || message.sendMessageChatArguments.welcomeMessageChatId != 0);
        if (template) {
            return true;
        }
        if (AstraTranslate.hold(account, message)) {
            return false;
        }
        if (message.message != null && !message.message.isEmpty()) {
            if (!prepareText(account, message, false)) {
                return false;
            }
        } else if (message.caption != null && !message.caption.isEmpty()) {
            prepareText(account, message, true);
        }
        if (AstraConfig.sendSilentlyByDefault) {
            message.notify = false;
        }
        AstraActivityStats.noteSent(account);
        if (message.scheduleDate == 0 && message.payStars == 0 && message.stars == 0 && message.monoForumPeer == 0 && message.ephemeralReceiverBotId == 0
                && message.replyToStoryItem == null && message.sendingStory == null && message.suggestionParams == null && message.game == null && message.invoice == null && (message.dice_stake == 0 || message.astraOwnStake)
                && canSchedule(account, message.peer)) {
            if (message.ttl != 0) {
                notice(() -> AstraStrings.t("Одноразовое отправлено сразу: отложить его Telegram не даёт. Вы могли на мгновение появиться «в сети»", "View-once media was sent at once: Telegram does not let it be scheduled. You may have appeared online for a moment"), 5000);
                return true;
            }
            int delay = delay(message.document, message.photo, message.path, message.videoEditedInfo);
            String album = message.params == null ? null : message.params.get("groupId");
            if (TextUtils.isEmpty(album) || "0".equals(album)) {
                message.scheduleDate = now(account) + delay;
            } else {
                synchronized (albumTimes) {
                    Integer time = albumTimes.get(album);
                    if (time == null) {
                        // The rest of the album is not known here: ten of the first one.
                        albumTimes.put(album, time = now(account) + Math.max(delay, DELAY + 10) + 10);
                    }
                    message.scheduleDate = time;
                }
            }
            message.astraScheduled = true;
            AstraNotifications.noteScheduled(account, message.peer, message.scheduleDate);
            noticeDelay(message.scheduleDate - now(account));
        }
        return true;
    }

    private static long lastNotice;

    /** The message does not appear in the chat for some seconds: says when it will. */
    private static void noticeDelay(int seconds) {
        notice(() -> AstraStrings.t("Сообщение отправится через ", "The message will be sent in ") + seconds + " " + AstraUI.plural(seconds, "секунду", "секунды", "секунд", "second", "seconds"), 3000);
    }

    /** One for several messages sent at once. */
    private static void notice(java.util.function.Supplier<String> text, int duration) {
        AndroidUtilities.runOnUIThread(() -> {
            long time = SystemClock.elapsedRealtime();
            BaseFragment fragment = AstraUI.fragment();
            if (lastNotice != 0 && time - lastNotice < 1000 || fragment == null || fragment.getParentActivity() == null) {
                return;
            }
            lastNotice = time;
            BulletinFactory.of(fragment).createSimpleBulletin(R.raw.info, text.get(), 4, duration).show();
        }, 150);
    }

    /** What is written there is kept for later (quick replies, greetings, links), not sent. */
    static boolean isTemplate(ChatActivity chat) {
        int mode = chat.getChatMode();
        return mode == ChatActivity.MODE_QUICK_REPLIES || mode == ChatActivity.MODE_EDIT_BUSINESS_LINK || mode == ChatActivity.MODE_WELCOME_MESSAGES;
    }

    private static boolean prepareText(int account, SendMessagesHelper.SendMessageParams message, boolean caption) {
        String text = caption ? message.caption : message.message;
        if (AstraDoubleBottom.secret(text) != null) {
            return true;
        }
        String changed = template(text);
        AstraPlugins.Outgoing outgoing = AstraPlugins.outgoing(changed, AstraMessageDetails.botApiId(account, message.peer));
        if (outgoing != null) {
            if (outgoing.text == null) {
                return caption;
            }
            changed = outgoing.text;
        }
        if (!changed.equals(text)) {
            // The entities are positions in the text that was.
            message.entities = preserved(message.entities, text, changed);
            if (caption) {
                message.caption = changed;
            } else {
                message.message = changed;
            }
        }
        return true;
    }

    /**
     * The entities that still hold after `old` became `text`: those wholly before or wholly after the changed part (the
     * latter moved along with it). One that touches the change is dropped, as its text is no longer the same.
     */
    static ArrayList<TLRPC.MessageEntity> preserved(ArrayList<TLRPC.MessageEntity> entities, String old, String text) {
        if (entities == null) {
            return null;
        }
        int shorter = Math.min(old.length(), text.length());
        int prefix = 0;
        while (prefix < shorter && old.charAt(prefix) == text.charAt(prefix)) {
            prefix++;
        }
        // Not between the halves of an emoji.
        if (prefix > 0 && Character.isHighSurrogate(old.charAt(prefix - 1))) {
            prefix--;
        }
        int suffix = 0;
        while (suffix < shorter - prefix && old.charAt(old.length() - 1 - suffix) == text.charAt(text.length() - 1 - suffix)) {
            suffix++;
        }
        if (suffix > 0 && Character.isLowSurrogate(old.charAt(old.length() - suffix))) {
            suffix--;
        }
        int shift = text.length() - old.length();
        ArrayList<TLRPC.MessageEntity> result = new ArrayList<>();
        for (TLRPC.MessageEntity each : entities) {
            if (each.length <= 0 || each.offset < 0 || each.offset + each.length > old.length()) {
                continue;
            }
            if (each.offset + each.length <= prefix) {
                result.add(each);
            } else if (each.offset >= old.length() - suffix) {
                // The list may be another chat's too: the same text goes to several at once.
                SerializedData data = new SerializedData(each.getObjectSize());
                each.serializeToStream(data);
                SerializedData copy = new SerializedData(data.toByteArray());
                TLRPC.MessageEntity moved = TLRPC.MessageEntity.TLdeserialize(copy, copy.readInt32(false), false);
                if (moved != null) {
                    moved.offset += shift;
                    result.add(moved);
                }
            }
        }
        return result;
    }

    /** ";name" is the text the user saved under that name. */
    static String template(String text) {
        if (text.length() < 2 || text.charAt(0) != ';' || AstraConfig.messageTemplates.isEmpty()) {
            return text;
        }
        String name = text.substring(1).trim().toLowerCase();
        for (String entry : AstraConfig.messageTemplates) {
            int separator = entry.indexOf('=');
            if (separator > 0 && entry.substring(0, separator).trim().toLowerCase().equals(name)) {
                String value = entry.substring(separator + 1).trim().replace("\\n", "\n");
                return value.isEmpty() ? text : value;
            }
        }
        return text;
    }

    /** By the server's clock: a device clock that is behind would put the time less than 10 seconds ahead. */
    private static int now(int account) {
        return ConnectionsManager.getInstance(account).getCurrentTime();
    }

    /** The time of messages forwarded to a chat, 0 when they go at once. */
    public static int forwardDate(int account, long dialogId, int scheduleDate, long payStars, long monoForumPeer) {
        if (scheduleDate != 0 || payStars != 0 || monoForumPeer != 0 || !canSchedule(account, dialogId)) {
            return scheduleDate;
        }
        int time = now(account) + DELAY;
        AstraNotifications.noteScheduled(account, dialogId, time);
        noticeDelay(DELAY);
        return time;
    }

    /**
     * How far ahead a message is scheduled. The time must not have passed when its upload ends: a message scheduled less
     * than 10 seconds ahead is sent at once, and that shows the account online.
     */
    private static int delay(TLRPC.TL_document document, TLRPC.TL_photo photo, String path, VideoEditedInfo video) {
        boolean uploads = document != null && document.access_hash == 0 || photo != null && photo.access_hash == 0;
        if (!uploads) {
            return DELAY;
        }
        long size = document != null ? document.size : 0;
        if (video != null && video.estimatedSize > 0) {
            size = video.estimatedSize;
        } else if (size == 0 && path != null) {
            size = new File(path).length();
        }
        double megabytes = size / 1024.0 / 1024.0;
        boolean voice = document != null && (MessageObject.isVoiceDocument(document) || MessageObject.isRoundVideoDocument(document));
        int conversion = video != null && video.needConvert() ? (int) Math.min(120, video.estimatedDuration / 1000 / 3) : 0;
        if (voice && megabytes < 5) {
            return 17 + conversion;
        }
        return DELAY + (int) Math.max(6, Math.ceil(megabytes * 0.7)) + 1 + conversion;
    }

    private static boolean canSchedule(int account, long dialogId) {
        if (!AstraConfig.sendViaSchedule || !AstraConfig.hideOnlineStatus || DialogObject.isEncryptedDialog(dialogId) || dialogId == UserConfig.getInstance(account).getClientUserId()) {
            return false;
        }
        MessagesController messages = MessagesController.getInstance(account);
        if (messages.getSendPaidMessagesStars(dialogId) > 0) {
            return false;
        }
        if (dialogId > 0) {
            TLGen_User user = messages.getUser(dialogId);
            return user != null && DialogObject.getMessagesStarsPrice(messages.isUserContactBlocked(dialogId)) <= 0;
        }
        TLGen_Chat chat = messages.getChat(-dialogId);
        return chat != null && !ChatObject.isMonoForum(chat) && !ChatObject.isNotInChat(chat);
    }
}
