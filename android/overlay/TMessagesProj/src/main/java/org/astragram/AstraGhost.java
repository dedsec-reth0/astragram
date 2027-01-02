package org.astragram;

import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.TLMethod;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.Vector;
import org.telegram.tgnet.TLEnumObject;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.CountDownLatch;

/**
 * Ghost mode. Every request of the app goes through {@link ConnectionsManager}, so this is the one place that decides:
 * a request that would tell others something the user hides is not sent, and after a request that shows the account
 * online the server is told "offline".
 *
 * While read receipts are hidden a chat is still marked read on this device; the server keeps it unread.
 */
public class AstraGhost {
    /** Requests AstraGram makes itself, which ghost mode must let through. */
    private static final Set<TLObject> allowed = Collections.synchronizedSet(Collections.newSetFromMap(new IdentityHashMap<>()));

    /** Requests known to show the account online (names as {@link #name(TLObject)} gives them). */
    private static final Set<String> ONLINE = new HashSet<>(Arrays.asList(
        "messages.sendMessage", "messages.sendMedia", "messages.sendMultiMedia", "messages.forwardMessages",
        "messages.sendInlineBotResult", "messages.sendReaction", "messages.sendVote", "messages.editMessage",
        "messages.sendEncrypted", "messages.sendEncryptedFile", "messages.sendEncryptedService", "messages.sendEncryptedMultiMedia",
        "messages.readHistory", "messages.readDiscussion", "messages.readMentions", "messages.readReactions",
        "messages.readMessageContents", "messages.readEncryptedHistory", "messages.readSavedHistory",
        "channels.readHistory", "channels.readMessageContents",
        "stories.sendStory", "stories.sendReaction", "stories.readStories", "stories.incrementStoryViews",
        "phone.requestCall", "phone.acceptCall", "phone.joinGroupCall"));
    private static final String[] READ_ONLY_METHODS = {"get", "search", "check", "resolve", "export", "fetch", "received"};
    private static final String[] READ_ONLY_NAMESPACES = {"help.", "langpack.", "updates.", "upload.", "auth.", "payments.get", "stats."};
    private static final String[] ACTIVE_READS = {"messages.getMessagesViews", "messages.getBotCallbackAnswer", "stories.incrementStoryViews"};
    private static final String[] CALL_TRAFFIC = {"phone.sendSignalingData", "phone.saveCallDebug", "phone.saveCallLog", "phone.setCallRating", "phone.receivedCall", "phone.checkGroupCall"};

    /** Only the last state asked for matters: two "offline" requests within a moment say the same. */
    private static final long[] offlineSentAt = new long[UserConfig.MAX_ACCOUNT_COUNT];

    /** The request's name in the API, such as "messages.sendMessage". */
    static String name(TLObject object) {
        Class<?> type = object.getClass();
        String simple = type.getName();
        simple = simple.substring(simple.lastIndexOf('.') + 1);
        int dollar = simple.lastIndexOf('$');
        String outer = dollar > 0 ? simple.substring(0, dollar) : "";
        String inner = simple.substring(dollar + 1);
        if (inner.startsWith("TLMethod_")) {
            // Telegram's generated classes, TLMethod_messages_sendMessage (proguard-rules.pro keeps their names)
            inner = inner.substring(9).replaceFirst("_layer\\d+$", "");
        } else if (inner.startsWith("TL_")) {
            inner = inner.substring(3);
        }
        int underscore = inner.indexOf('_');
        if (underscore > 0) {
            return inner.substring(0, underscore) + "." + inner.substring(underscore + 1);
        }
        return outer.startsWith("TL_") ? outer.substring(3) + "." + inner : inner;
    }

    private static boolean startsWithAny(String value, String[] prefixes) {
        for (String prefix : prefixes) {
            if (value.startsWith(prefix)) {
                return true;
            }
        }
        return false;
    }

    /** Whether the server may show the account online for the request: everything that is not known to only read. */
    static boolean marksOnline(String name) {
        if (name.contains("updateStatus") || startsWithAny(name, CALL_TRAFFIC)) {
            return false;
        }
        if (startsWithAny(name, ACTIVE_READS)) {
            return true;
        }
        if (startsWithAny(name, READ_ONLY_NAMESPACES)) {
            return false;
        }
        int dot = name.lastIndexOf('.');
        return dot >= 0 && !startsWithAny(name.substring(dot + 1).toLowerCase(Locale.US), READ_ONLY_METHODS);
    }

    /** The ghost in the chat list's header. */
    public static void toggle(org.telegram.ui.ActionBar.BaseFragment from) {
        boolean enabled = !AstraConfig.isGhostModeFullyEnabled();
        AstraConfig.setGhostMode(enabled);
        if (AstraConfig.hapticFeedback && from.getFragmentView() != null) {
            from.getFragmentView().performHapticFeedback(android.view.HapticFeedbackConstants.KEYBOARD_TAP);
        }
        AstraUI.toast(from, enabled ? AstraStrings.t("Режим призрака включён", "Ghost mode is on") : AstraStrings.t("Режим призрака выключен", "Ghost mode is off"));
    }

    public static boolean isException(long dialogId) {
        return AstraConfig.ghostExceptions.contains(dialogId);
    }

    public static boolean hidesRead(long dialogId) {
        return AstraConfig.hideReadReceipts && !isException(dialogId);
    }

    /** True when the request must not be sent: its callback has been answered here. */
    public static boolean intercept(int account, TLObject object, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        if (allowed.remove(object)) {
            return false;
        }
        try {
            if (object instanceof TLMethod_account_updateStatus) {
                // "Offline" sent while the account is offline already would move "last seen" to now, so Telegram's own
                // timer does not send either of the two: AstraGram sends "offline" when something showed the account.
                return AstraConfig.hideOnlineStatus && answer(onComplete, onCompleteTimestamp, new TLEnumObject<>(TLGen_Bool.boolTrue), null);
            }
            if (AstraStudio.translate(account, object, onComplete, onCompleteTimestamp) || AstraNews.intercept(account, object, onComplete, onCompleteTimestamp)) {
                return true;
            }
            if (AstraLocalPremium.intercept(account, object, onComplete, onCompleteTimestamp)) {
                return true;
            }
            if (isHidden(object)) {
                TLRPC.TL_error error = new TLRPC.TL_error();
                error.code = -2000;
                error.text = "ASTRAGRAM_GHOST";
                return answer(onComplete, onCompleteTimestamp, null, error);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        return false;
    }

    public static void received(int account, TLObject request, TLObject response) {
        // Runs before the request's own callback is posted: an error here would lose the answer.
        try {
            if (AstraConfig.hideReadReceipts && response != null) {
                keepLocalReads(account, request, response);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        try {
            AstraLocalPremium.received(account, request, response);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    /** An answer in place of the server's error; null: the error stays. */
    public static TLObject refused(int account, TLObject request, TLRPC.TL_error error) {
        try {
            return AstraLocalPremium.refused(account, request, error);
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    static boolean answer(RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp, TLObject response, TLRPC.TL_error error) {
        Utilities.stageQueue.postRunnable(() -> {
            if (onComplete != null) {
                onComplete.run(response, error);
            } else if (onCompleteTimestamp != null) {
                onCompleteTimestamp.run(response, error, System.currentTimeMillis());
            }
        });
        return true;
    }

    // What the server says of the chats that were read here in secret.

    /**
     * The server keeps such chats unread, so its lists would turn them unread again. The answer is corrected on the stage
     * queue, ahead of the request's own callback (which is posted there after this).
     */
    private static void keepLocalReads(int account, TLObject request, TLObject response) {
        ArrayList<TLGen_Dialog> dialogs = null;
        ArrayList<TLRPC.TL_forumTopic> topics = null;
        long forum = 0;
        if (response instanceof TLGen_messages_Dialogs) {
            dialogs = ((TLGen_messages_Dialogs) response).dialogs;
        } else if (response instanceof TLGen_messages_PeerDialogs) {
            dialogs = ((TLGen_messages_PeerDialogs) response).dialogs;
        } else if (response instanceof TLGen_updates_ChannelDifference_channelDifferenceTooLong) {
            TLGen_updates_ChannelDifference_channelDifferenceTooLong difference = (TLGen_updates_ChannelDifference_channelDifferenceTooLong) response;
            if (difference.dialog != null) {
                dialogs = new ArrayList<>(Collections.singletonList(difference.dialog));
                DialogObject.initDialog(difference.dialog);
                forum = difference.dialog.id;
            }
            topics = new ArrayList<>();
            for (int i = 0; difference.topics != null && i < difference.topics.size(); i++) {
                if (difference.topics.get(i) instanceof TLRPC.TL_forumTopic) {
                    topics.add((TLRPC.TL_forumTopic) difference.topics.get(i));
                }
            }
        } else if (response instanceof TLGen_messages_ForumTopics) {
            topics = ((TLGen_messages_ForumTopics) response).topics;
            forum = DialogObject.getPeerDialogId(request instanceof TLMethod_messages_getForumTopics ? ((TLMethod_messages_getForumTopics) request).peer
                : request instanceof TLMethod_messages_getForumTopicsByID ? ((TLMethod_messages_getForumTopicsByID) request).peer : null);
        } else if (response instanceof TLGen_messages_SavedDialogs) {
            TLGen_InputPeer parent = request instanceof TLMethod_messages_getSavedDialogs ? ((TLMethod_messages_getSavedDialogs) request).parent_peer
                : request instanceof TLMethod_messages_getSavedDialogsByID ? ((TLMethod_messages_getSavedDialogsByID) request).parent_peer : null;
            ArrayList<TLGen_SavedDialog> saved = response instanceof TLGen_messages_SavedDialogs_savedDialogs ? ((TLGen_messages_SavedDialogs_savedDialogs) response).dialogs
                : response instanceof TLGen_messages_SavedDialogs_savedDialogsSlice ? ((TLGen_messages_SavedDialogs_savedDialogsSlice) response).dialogs : null;
            if (parent != null && saved != null && !saved.isEmpty()) {
                long id = DialogObject.getPeerDialogId(parent);
                if (hidesRead(id)) {
                    Utilities.stageQueue.postRunnable(() -> keepSavedDialogs(account, id, saved));
                }
            }
            return;
        } else {
            return;
        }
        ArrayList<TLGen_Dialog> finalDialogs = dialogs;
        ArrayList<TLRPC.TL_forumTopic> finalTopics = forum != 0 && hidesRead(forum) ? topics : null;
        long finalForum = forum;
        Utilities.stageQueue.postRunnable(() -> {
            try {
                if (finalDialogs != null) {
                    keepDialogs(account, finalDialogs);
                }
                if (finalTopics != null) {
                    keepTopics(account, finalForum, finalTopics);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    private static void keepDialogs(int account, ArrayList<TLGen_Dialog> dialogs) {
        HashMap<Long, TLGen_Dialog> unread = new HashMap<>();
        for (int i = 0; i < dialogs.size(); i++) {
            TLGen_Dialog dialog = dialogs.get(i);
            DialogObject.initDialog(dialog);
            if (dialog instanceof TLGen_Dialog_dialog && (dialog.unread_count != 0 || dialog.unread_mark) && hidesRead(dialog.id)) {
                unread.put(dialog.id, dialog);
            }
        }
        if (unread.isEmpty()) {
            return;
        }
        HashMap<Long, int[]> local = marks(account, "SELECT did, last_mid, inbox_max, unread_count, flags FROM dialogs WHERE did IN (" + android.text.TextUtils.join(",", unread.keySet()) + ")");
        for (TLGen_Dialog dialog : unread.values()) {
            int[] mark = local.get(dialog.id);
            if (mark == null) {
                continue;
            }
            Integer memory = MessagesController.getInstance(account).dialogs_read_inbox_max.get(dialog.id);
            int read = Math.min(mark[0], Math.max(mark[1], memory == null ? 0 : memory));
            if (read > dialog.read_inbox_max_id) {
                dialog.unread_count = left(dialog.top_message, dialog.unread_count, read, mark);
                dialog.read_inbox_max_id = read;
                dialog.unread_mark = (mark[3] & 1) != 0;
            }
        }
    }

    private static void keepTopics(int account, long dialogId, ArrayList<TLRPC.TL_forumTopic> topics) {
        boolean unread = false;
        for (int i = 0; i < topics.size(); i++) {
            unread |= topics.get(i).unread_count != 0;
        }
        if (!unread) {
            return;
        }
        HashMap<Long, int[]> local = topicMarks(account, dialogId);
        for (int i = 0; i < topics.size(); i++) {
            TLRPC.TL_forumTopic topic = topics.get(i);
            int[] mark = topic.unread_count == 0 ? null : local.get((long) topic.id);
            if (mark != null && Math.min(mark[0], mark[1]) > topic.read_inbox_max_id) {
                int read = Math.min(mark[0], mark[1]);
                topic.unread_count = left(topic.top_message, topic.unread_count, read, mark);
                topic.read_inbox_max_id = read;
            }
        }
    }

    private static boolean marked(TLGen_SavedDialog dialog) {
        return dialog instanceof TLGen_SavedDialog_monoForumDialog && ((TLGen_SavedDialog_monoForumDialog) dialog).unread_mark;
    }

    /** The chats of a channel's direct messages. */
    private static void keepSavedDialogs(int account, long dialogId, ArrayList<TLGen_SavedDialog> dialogs) {
        try {
            HashMap<Long, int[]> local = topicMarks(account, dialogId);
            for (int i = 0; i < dialogs.size(); i++) {
                TLGen_SavedDialog dialog = dialogs.get(i);
                int[] mark = dialog.unread_count == 0 && !marked(dialog) || dialog.peer == null ? null : local.get(DialogObject.getPeerDialogId(dialog.peer));
                if (mark != null && Math.min(mark[0], mark[1]) > dialog.read_inbox_max_id) {
                    int read = Math.min(mark[0], mark[1]);
                    dialog.unread_count = left(dialog.top_message, dialog.unread_count, read, mark);
                    dialog.read_inbox_max_id = read;
                    if (dialog instanceof TLGen_SavedDialog_monoForumDialog) {
                        ((TLGen_SavedDialog_monoForumDialog) dialog).unread_mark = false;
                    }
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    /** How many are unread after `read`: not more than the server counts, than there are ids, and than came since. */
    private static int left(int top, int server, int read, int[] mark) {
        return top <= read ? 0 : Math.max(0, Math.min(Math.min(server, top - read), mark[2] + Math.max(0, top - mark[0])));
    }

    private static HashMap<Long, int[]> topicMarks(int account, long dialogId) {
        return marks(account, "SELECT topic_id, top_message, max_read_id, unread_count, 0 FROM topics WHERE did = " + dialogId);
    }

    /** By chat or topic: the newest message known here, how far it is read, how many are unread, the flags. */
    private static HashMap<Long, int[]> marks(int account, String query) {
        HashMap<Long, int[]> result = new HashMap<>();
        CountDownLatch latch = new CountDownLatch(1);
        MessagesStorage storage = MessagesStorage.getInstance(account);
        storage.getStorageQueue().postRunnable(() -> {
            SQLiteCursor cursor = null;
            try {
                cursor = storage.getDatabase().queryFinalized(query);
                while (cursor.next()) {
                    result.put(cursor.longValue(0), new int[]{cursor.intValue(1), cursor.intValue(2), cursor.intValue(3), cursor.intValue(4)});
                }
            } catch (Throwable e) {
                FileLog.e(e);
            } finally {
                if (cursor != null) {
                    cursor.dispose();
                }
                latch.countDown();
            }
        });
        try {
            latch.await();
        } catch (InterruptedException e) {
            return new HashMap<>();
        }
        return result;
    }

    private static boolean isHidden(TLObject object) {
        // Typing shows the account online whatever chat it is in.
        if (AstraConfig.hideTyping || AstraConfig.hideOnlineStatus) {
            if (object instanceof TLMethod_messages_setTyping) {
                TLMethod_messages_setTyping request = (TLMethod_messages_setTyping) object;
                // Speaking in a call is not input.
                return !(request.action instanceof TLGen_SendMessageAction_speakingInGroupCallAction)
                    && (AstraConfig.hideOnlineStatus || !isException(DialogObject.getPeerDialogId(request.peer)));
            }
            if (object instanceof TLMethod_messages_setEncryptedTyping) {
                return AstraConfig.hideOnlineStatus || !isException(DialogObject.makeEncryptedDialogId(((TLMethod_messages_setEncryptedTyping) object).peer.chat_id));
            }
        }
        if (AstraConfig.hideReadReceipts) {
            if (object instanceof TLMethod_messages_reportReadMetrics) {
                return true;
            }
            if (object instanceof TLMethod_messages_readHistory) {
                return hidesRead(DialogObject.getPeerDialogId(((TLMethod_messages_readHistory) object).peer));
            }
            if (object instanceof TLMethod_channels_readHistory) {
                return hidesRead(-((TLMethod_channels_readHistory) object).channel.channel_id);
            }
            if (object instanceof TLMethod_messages_readDiscussion) {
                return hidesRead(DialogObject.getPeerDialogId(((TLMethod_messages_readDiscussion) object).peer));
            }
            if (object instanceof TLMethod_messages_readSavedHistory) {
                return hidesRead(DialogObject.getPeerDialogId(((TLMethod_messages_readSavedHistory) object).parent_peer));
            }
            if (object instanceof TLMethod_messages_readEncryptedHistory) {
                return hidesRead(DialogObject.makeEncryptedDialogId(((TLMethod_messages_readEncryptedHistory) object).peer.chat_id));
            }
        }
        // Listened voice messages stop in hidesContentRead: seen mentions and reactions use the same request and go through.
        if (AstraConfig.hideMessageContentsRead && object instanceof TLMethod_messages_reportMusicListen) {
            return true;
        }
        if (AstraConfig.hideStoryViews) {
            return object instanceof TLMethod_stories_readStories || object instanceof TLMethod_stories_incrementStoryViews;
        }
        return false;
    }

    /** A voice or video message that was played: its sender is not told, except for one that disappears once opened. */
    public static boolean hidesContentRead(MessageObject message) {
        return AstraConfig.hideMessageContentsRead && message != null && message.messageOwner != null && message.messageOwner.ttl == 0
            && (message.messageOwner.media == null || message.messageOwner.media.ttl_seconds == 0);
    }

    /** A voice or round message Telegram's server must not transcribe: its sender would see it as played. */
    public static boolean hidesTranscription(MessageObject message) {
        return hidesContentRead(message) && !message.isOut() && (message.isVoice() || message.isRoundVideo());
    }

    /** Said where this device cannot transcribe such a message itself. */
    public static void explainTranscription() {
        AndroidUtilities.runOnUIThread(() -> android.widget.Toast.makeText(org.telegram.messenger.ApplicationLoader.applicationContext,
            AstraStrings.t("В режиме призрака голосовые расшифровывает только телефон, а это сообщение он не может", "In ghost mode only the phone transcribes voice messages, and it can't transcribe this one"),
            android.widget.Toast.LENGTH_LONG).show());
    }

    /** What to do once the request has been answered without an error, or null. */
    public static Runnable afterRequest(int account, TLObject object) {
        if (!AstraConfig.hideOnlineStatus && !AstraConfig.hideReadReceipts) {
            return null;
        }
        try {
            final String name = name(object);
            if (!marksOnline(name)) {
                return null;
            }
            long peer = 0;
            int topic = 0;
            int message = 0;
            boolean scheduled = false;
            boolean interaction = false;
            if (object instanceof TLRPC.TL_messages_sendMessage) {
                TLRPC.TL_messages_sendMessage request = (TLRPC.TL_messages_sendMessage) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLRPC.TL_messages_sendMedia) {
                TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLMethod_messages_sendMultiMedia) {
                TLMethod_messages_sendMultiMedia request = (TLMethod_messages_sendMultiMedia) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLMethod_messages_sendInlineBotResult) {
                TLMethod_messages_sendInlineBotResult request = (TLMethod_messages_sendInlineBotResult) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLMethod_messages_forwardMessages) {
                TLMethod_messages_forwardMessages request = (TLMethod_messages_forwardMessages) object;
                peer = DialogObject.getPeerDialogId(request.to_peer);
                topic = topic(account, peer, request.reply_to, request.top_msg_id);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLMethod_messages_sendReaction) {
                TLMethod_messages_sendReaction request = (TLMethod_messages_sendReaction) object;
                // Taking a reaction back does not read the chat.
                peer = request.reaction == null || request.reaction.isEmpty() ? 0 : DialogObject.getPeerDialogId(request.peer);
                message = request.msg_id;
                interaction = true;
            } else if (object instanceof TLMethod_messages_sendVote) {
                peer = DialogObject.getPeerDialogId(((TLMethod_messages_sendVote) object).peer);
                message = ((TLMethod_messages_sendVote) object).msg_id;
                interaction = true;
            } else if (object instanceof TLMethod_messages_sendEncrypted) {
                peer = DialogObject.makeEncryptedDialogId(((TLMethod_messages_sendEncrypted) object).peer.chat_id);
            } else if (object instanceof TLMethod_messages_sendEncryptedFile) {
                peer = DialogObject.makeEncryptedDialogId(((TLMethod_messages_sendEncryptedFile) object).peer.chat_id);
            }
            final long finalPeer = peer;
            final int finalTopic = topic;
            final int finalMessage = message;
            // Reading a chat shows the account online, which is what sending through the schedule avoids.
            final boolean read = peer != 0 && AstraConfig.hideReadReceipts && !isException(peer)
                && (interaction ? AstraConfig.markReadAfterReaction : AstraConfig.markReadAfterSend)
                && !(scheduled && AstraConfig.hideOnlineStatus);
            final boolean certain = ONLINE.contains(name) && !scheduled;
            // "Offline" goes out right behind the request, and again after its answer.
            markOnline(account, certain);
            return () -> {
                try {
                    if (read) {
                        if (DialogObject.isEncryptedDialog(finalPeer)) {
                            AndroidUtilities.runOnUIThread(() -> pushReadOfSecretChat(account, finalPeer));
                        } else if (finalMessage != 0) {
                            pushReadOfMessage(account, finalPeer, finalMessage);
                        } else {
                            pushReadOfThread(account, finalPeer, finalTopic);
                        }
                    }
                    markOnline(account, certain);
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            };
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    private static int topic(int account, long peer, TLGen_InputReplyTo replyTo, int topMessage) {
        if (topMessage != 0) {
            return topMessage;
        }
        if (peer >= 0) {
            return 0;
        }
        if (replyTo instanceof TLGen_InputReplyTo_inputReplyToMessage && ((TLGen_InputReplyTo_inputReplyToMessage) replyTo).top_msg_id != 0) {
            return ((TLGen_InputReplyTo_inputReplyToMessage) replyTo).top_msg_id;
        }
        TLGen_Chat chat = MessagesController.getInstance(account).getChat(-peer);
        if (chat == null || !chat.forum) {
            return 0;
        }
        return replyTo != null && replyTo.reply_to_msg_id != 0 ? replyTo.reply_to_msg_id : 1;
    }

    private static void pushReadOfSecretChat(int account, long dialogId) {
        MessagesController controller = MessagesController.getInstance(account);
        TLGen_Dialog dialog = controller.dialogs_dict.get(dialogId);
        TLRPC.EncryptedChat chat = controller.getEncryptedChat(DialogObject.getEncryptedChatId(dialogId));
        // Unread here too: it was answered from a notification, not read.
        if (dialog == null || dialog.unread_count != 0 || !(chat instanceof TLRPC.TL_encryptedChat)) {
            return;
        }
        TLMethod_messages_readEncryptedHistory request = new TLMethod_messages_readEncryptedHistory();
        request.peer = new TLGen_InputEncryptedChat();
        request.peer.chat_id = chat.id;
        request.peer.access_hash = chat.access_hash;
        request.max_date = dialog.last_message_date;
        send(account, request);
    }

    /** The user reacted to or voted in a message: in a forum its topic is read, not the whole chat. */
    private static void pushReadOfMessage(int account, long dialogId, int messageId) {
        TLGen_Chat chat = dialogId < 0 ? MessagesController.getInstance(account).getChat(-dialogId) : null;
        if (chat == null || !chat.forum) {
            pushRead(account, dialogId, 0);
            return;
        }
        MessagesStorage storage = MessagesStorage.getInstance(account);
        storage.getStorageQueue().postRunnable(() -> {
            int topic = 0;
            SQLiteCursor cursor = null;
            try {
                cursor = storage.getDatabase().queryFinalized("SELECT topic_id FROM messages_topics WHERE uid = " + dialogId + " AND mid = " + messageId + " LIMIT 1");
                if (cursor.next()) {
                    topic = (int) cursor.longValue(0);
                }
                cursor.dispose();
                cursor = null;
                if (topic == 0) {
                    cursor = storage.getDatabase().queryFinalized("SELECT data FROM messages_v2 WHERE uid = " + dialogId + " AND mid = " + messageId + " LIMIT 1");
                    org.telegram.tgnet.NativeByteBuffer data = cursor.next() ? cursor.byteBufferValue(0) : null;
                    if (data != null) {
                        TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(false), false);
                        data.reuse();
                        topic = message == null ? 0 : (int) MessageObject.getTopicId(account, message, true);
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            } finally {
                if (cursor != null) {
                    cursor.dispose();
                }
            }
            int found = topic;
            AndroidUtilities.runOnUIThread(() -> pushReadOfThread(account, dialogId, found == 0 ? 1 : found));
        });
    }

    /** A topic of a forum by its own request; the chat too when it is shown as one. */
    private static void pushReadOfThread(int account, long dialogId, int topicId) {
        pushRead(account, dialogId, topicId);
        if (topicId == 0 || dialogId >= 0) {
            return;
        }
        MessagesController controller = MessagesController.getInstance(account);
        TLGen_Chat chat = controller.getChat(-dialogId);
        TLGen_Dialog dialog = controller.dialogs_dict.get(dialogId);
        if (chat != null && chat.forum && (chat.forum_tabs || dialog != null && dialog.view_forum_as_messages) && controller.getTopicsController().findTopic(-dialogId, topicId) != null) {
            pushRead(account, dialogId, 0);
        }
    }

    /** Tells the server how far the chat (or its topic) has been read on this device, once, in spite of ghost mode. */
    public static void pushRead(int account, long dialogId, int topicId) {
        MessagesController controller = MessagesController.getInstance(account);
        if (topicId != 0) {
            TLRPC.TL_forumTopic topic = controller.getTopicsController().findTopic(-dialogId, topicId);
            if (topic != null && topic.read_inbox_max_id > 0) {
                TLMethod_messages_readDiscussion request = new TLMethod_messages_readDiscussion();
                request.peer = controller.getInputPeer(dialogId);
                request.msg_id = topicId;
                request.read_max_id = topic.read_inbox_max_id;
                send(account, request);
                return;
            }
        }
        Integer max = controller.dialogs_read_inbox_max.get(dialogId);
        if (max != null && max > 0) {
            pushRead(account, dialogId, max, null);
        }
    }

    /** "Read until here" in a chat, a topic or the comments of a post. */
    static void readUntil(int account, long dialogId, long threadId, int maxId, Runnable done) {
        if (threadId == 0 || dialogId == UserConfig.getInstance(account).getClientUserId()) {
            pushRead(account, dialogId, maxId, done);
            return;
        }
        MessagesController controller = MessagesController.getInstance(account);
        TLMethod<?> request;
        if (dialogId < 0 && org.telegram.messenger.ChatObject.isMonoForum(controller.getChat(-dialogId))) {
            // A channel's direct messages: the thread is a person's id, not a message's.
            TLMethod_messages_readSavedHistory saved = new TLMethod_messages_readSavedHistory();
            saved.parent_peer = controller.getInputPeer(dialogId);
            saved.peer = controller.getInputPeer(threadId);
            saved.max_id = maxId;
            request = saved;
        } else {
            TLMethod_messages_readDiscussion discussion = new TLMethod_messages_readDiscussion();
            discussion.peer = controller.getInputPeer(dialogId);
            discussion.msg_id = (int) threadId;
            discussion.read_max_id = maxId;
            request = discussion;
        }
        allowed.add(request);
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (error == null) {
                org.telegram.messenger.AndroidUtilities.runOnUIThread(done);
            }
        });
    }

    /** "Read until here": a receipt up to {@code maxId} only. */
    public static void pushRead(int account, long dialogId, int maxId, Runnable done) {
        MessagesController controller = MessagesController.getInstance(account);
        TLMethod<?> request;
        TLGen_InputPeer peer = controller.getInputPeer(dialogId);
        if (peer instanceof TLGen_InputPeer_inputPeerChannel) {
            TLMethod_channels_readHistory channel = new TLMethod_channels_readHistory();
            channel.channel = controller.getInputChannel(-dialogId);
            channel.max_id = maxId;
            request = channel;
        } else {
            TLMethod_messages_readHistory history = new TLMethod_messages_readHistory();
            history.peer = peer;
            history.max_id = maxId;
            request = history;
        }
        allowed.add(request);
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof TLGen_messages_AffectedMessages) {
                TLGen_messages_AffectedMessages affected = (TLGen_messages_AffectedMessages) response;
                controller.processNewDifferenceParams(-1, affected.pts, -1, affected.pts_count);
            }
            if (done != null && error == null) {
                org.telegram.messenger.AndroidUtilities.runOnUIThread(done);
            }
        });
    }

    /** View-once media was opened: the sender is told so in ghost mode too. */
    public static void reportOpened(int account, long dialogId, int mid) {
        MessagesController controller = MessagesController.getInstance(account);
        if (DialogObject.isChatDialog(dialogId) && org.telegram.messenger.ChatObject.isChannel(controller.getChat(-dialogId))) {
            TLMethod_channels_readMessageContents request = new TLMethod_channels_readMessageContents();
            request.channel = controller.getInputChannel(-dialogId);
            request.id.add(mid);
            send(account, request);
        } else {
            TLMethod_messages_readMessageContents request = new TLMethod_messages_readMessageContents();
            request.id.add(mid);
            allowed.add(request);
            ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
                if (response instanceof TLGen_messages_AffectedMessages) {
                    TLGen_messages_AffectedMessages affected = (TLGen_messages_AffectedMessages) response;
                    controller.processNewDifferenceParams(-1, affected.pts, -1, affected.pts_count);
                }
            });
        }
    }

    private static void send(int account, TLMethod<?> request) {
        allowed.add(request);
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
        });
    }

    public static void sendOffline(int account) {
        long now = System.currentTimeMillis();
        synchronized (offlineSentAt) {
            if (now - offlineSentAt[account] < 300) {
                return;
            }
            offlineSentAt[account] = now;
        }
        TLMethod_account_updateStatus request = new TLMethod_account_updateStatus();
        request.offline = true;
        send(account, request);
    }

    private static final Runnable[] checks = new Runnable[UserConfig.MAX_ACCOUNT_COUNT];
    private static final long[] ownStatusAt = new long[UserConfig.MAX_ACCOUNT_COUNT];
    private static boolean checkedAll;

    static {
        for (int i = 0; i < checks.length; i++) {
            int account = i;
            checks[i] = () -> {
                if (AstraConfig.hideOnlineStatus && UserConfig.getInstance(account).isClientActivated()) {
                    checkOwnStatus(account);
                }
            };
        }
    }

    /**
     * Something shows the account online, or may do so: "offline" at once when it is certain, and in any case a look at
     * what the server shows, three seconds after the last such thing.
     */
    static void markOnline(int account, boolean certain) {
        if (!AstraConfig.hideOnlineStatus) {
            return;
        }
        if (certain) {
            sendOffline(account);
        }
        AndroidUtilities.cancelRunOnUIThread(checks[account]);
        AndroidUtilities.runOnUIThread(checks[account], 3000);
    }

    /** The server tells the account's own status, on the main thread. */
    public static void onOwnStatus(int account, TLGen_UserStatus status) {
        if (!AstraConfig.hideOnlineStatus || !(status instanceof TLGen_UserStatus_userStatusOnline) || status.expires <= ConnectionsManager.getInstance(account).getCurrentTime() + 2) {
            return;
        }
        long now = android.os.SystemClock.elapsedRealtime();
        if (ownStatusAt[account] == 0 || now - ownStatusAt[account] >= 10000) {
            ownStatusAt[account] = now;
            markOnline(account, true);
        }
    }

    private static final Runnable foregroundCheck = new Runnable() {
        @Override
        public void run() {
            markOnline(UserConfig.selectedAccount, false);
            AndroidUtilities.runOnUIThread(this, 30000);
        }
    };

    static void onResume() {
        AndroidUtilities.cancelRunOnUIThread(foregroundCheck);
        foregroundCheck.run();
        if (!checkedAll) {
            checkedAll = true;
            for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                if (UserConfig.getInstance(account).isClientActivated()) {
                    markOnline(account, false);
                }
            }
        }
    }

    static void onPause() {
        AndroidUtilities.cancelRunOnUIThread(foregroundCheck);
    }

    /** Asks the server how it shows the account, and answers "offline" when it is online. */
    private static void checkOwnStatus(int account) {
        TLMethod_users_getUsers request = new TLMethod_users_getUsers();
        request.id.add(new TLGen_InputUser_inputUserSelf());
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof Vector && !((Vector) response).objects.isEmpty()) {
                Object user = ((Vector) response).objects.get(0);
                if (user instanceof TLGen_User && ((TLGen_User) user).status instanceof TLGen_UserStatus_userStatusOnline
                    && ((TLGen_User) user).status.expires > ConnectionsManager.getInstance(account).getCurrentTime() + 2) {
                    sendOffline(account);
                }
            }
        });
    }

    /** The user has just switched hiding on or off. */
    public static void onSettingsChanged() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                if (AstraConfig.hideOnlineStatus) {
                    checkOwnStatus(account);
                }
            }
        }
    }
}
