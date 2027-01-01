package org.astragram;

import android.text.TextUtils;

import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLMethod;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.text.DateFormat;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.Map;

/** A chat as text: export, statistics and what AI summaries read. */
public class AstraHistory {
    public interface Callback {
        /** With an error the messages are those that are on the device. */
        void run(ArrayList<MessageObject> messages, String error);
    }

    private static class Request {
        int account;
        long dialogId;
        long threadId;
        int limit;
        boolean saved;
        boolean direct;
        boolean topic;
        /** Below this message the device's copy of the chat has gaps; 0 when it has none that matter. */
        int gap;
        final HashMap<Integer, TLRPC.Message> messages = new HashMap<>();
        int fetched;
        String error;
        Callback callback;
    }

    /**
     * The newest messages of a chat, or of one of its topics, oldest first: those on the device, the kept deleted ones
     * too, and from the server only what is missing here.
     */
    public static void recent(int account, long dialogId, long threadId, int limit, Callback callback) {
        MessagesController controller = MessagesController.getInstance(account);
        Request request = new Request();
        request.account = account;
        request.dialogId = dialogId;
        request.threadId = threadId;
        request.limit = limit;
        request.callback = callback;
        TLGen_Chat chat = dialogId < 0 ? controller.getChat(-dialogId) : null;
        request.saved = threadId != 0 && dialogId == UserConfig.getInstance(account).getClientUserId();
        request.direct = threadId != 0 && ChatObject.isMonoForum(chat);
        request.topic = threadId != 0 && (request.saved || request.direct || ChatObject.isForum(chat) || dialogId > 0);
        AstraDeleted.kept(account, dialogId, threadId, limit, kept -> {
            for (TLRPC.Message message : kept) {
                request.messages.put(message.id, message);
            }
            MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> readDevice(request));
        });
    }

    /** On the storage queue. */
    private static void readDevice(Request request) {
        MessagesStorage storage = MessagesStorage.getInstance(request.account);
        long selfId = UserConfig.getInstance(request.account).getClientUserId();
        String where = "uid = " + request.dialogId + (request.topic ? " AND topic_id = " + request.threadId : "");
        String thread = request.threadId != 0 && !request.topic ? " AND (reply_to_message_id = " + request.threadId + " OR mid = " + request.threadId + ")" : "";
        boolean complete = false;
        int count = 0;
        int lowest = 0;
        SQLiteCursor cursor = null;
        try {
            cursor = storage.getDatabase().queryFinalized("SELECT data, mid, date FROM " + (request.topic ? "messages_topics" : "messages_v2") + " WHERE " + where + thread + " AND mid > 0 ORDER BY mid DESC LIMIT " + request.limit);
            while (cursor.next()) {
                TLRPC.Message message = AstraDeleted.read(cursor.byteArrayValue(0), selfId, request.dialogId, cursor.intValue(1), cursor.intValue(2));
                if (message != null) {
                    request.messages.put(message.id, message);
                }
                lowest = cursor.intValue(1);
                count++;
            }
            cursor.dispose();
            if (thread.isEmpty()) {
                // A gap is stored as (start, end); (1, 1) says that the chat's beginning is on the device.
                cursor = storage.getDatabase().queryFinalized("SELECT start, end FROM " + (request.topic ? "messages_holes_topics" : "messages_holes") + " WHERE " + where);
                while (cursor.next()) {
                    int start = cursor.intValue(0);
                    int end = cursor.intValue(1);
                    if (start == 1 && end == 1) {
                        complete = true;
                    } else if (count < request.limit || end > lowest) {
                        request.gap = Math.max(request.gap, end);
                    }
                }
                cursor.dispose();
            }
            cursor = null;
            complete = request.gap == 0 && (complete || count >= request.limit);
        } catch (Throwable e) {
            FileLog.e(e);
            complete = false;
            if (cursor != null) {
                cursor.dispose();
            }
        }
        ArrayList<TLGen_User> users = new ArrayList<>();
        ArrayList<TLGen_Chat> chats = new ArrayList<>();
        try {
            HashSet<Long> userIds = new HashSet<>();
            HashSet<Long> chatIds = new HashSet<>();
            for (TLRPC.Message message : request.messages.values()) {
                long from = MessageObject.getFromChatId(message);
                (from > 0 ? userIds : chatIds).add(Math.abs(from));
            }
            chatIds.remove(0L);
            if (!userIds.isEmpty()) {
                storage.getUsersInternal(new ArrayList<>(userIds), users);
            }
            if (!chatIds.isEmpty()) {
                storage.getChatsInternal(TextUtils.join(",", chatIds), chats);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        final boolean enough = complete;
        AndroidUtilities.runOnUIThread(() -> {
            MessagesController.getInstance(request.account).putUsers(users, true);
            MessagesController.getInstance(request.account).putChats(chats, true);
            if (enough) {
                finish(request);
                return;
            }
            for (Integer id : request.messages.keySet()) {
                request.fetched += request.gap != 0 && id >= request.gap ? 1 : 0;
            }
            load(request, request.fetched == 0 ? 0 : request.gap);
        });
    }

    private static void load(Request request, int offset) {
        MessagesController controller = MessagesController.getInstance(request.account);
        TLMethod<?> query;
        if (request.saved || request.direct) {
            TLMethod_messages_getSavedHistory saved = new TLMethod_messages_getSavedHistory();
            saved.parent_peer = request.direct ? controller.getInputPeer(request.dialogId) : null;
            saved.peer = controller.getInputPeer(request.threadId);
            saved.offset_id = offset;
            saved.limit = 100;
            query = saved;
        } else if (request.threadId != 0) {
            TLMethod_messages_getReplies replies = new TLMethod_messages_getReplies();
            replies.peer = controller.getInputPeer(request.dialogId);
            replies.msg_id = (int) request.threadId;
            replies.offset_id = offset;
            replies.limit = 100;
            query = replies;
        } else {
            TLMethod_messages_getHistory history = new TLMethod_messages_getHistory();
            history.peer = controller.getInputPeer(request.dialogId);
            history.offset_id = offset;
            history.limit = 100;
            query = history;
        }
        ConnectionsManager.getInstance(request.account).sendRequest(query, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (!(response instanceof TLGen_messages_Messages)) {
                request.error = AstraStrings.t("Не удалось загрузить всю историю с сервера. Проверьте соединение.", "The whole history could not be loaded from the server. Check the connection.");
                finish(request);
                return;
            }
            TLGen_messages_Messages page = (TLGen_messages_Messages) response;
            controller.putUsers(page.users, false);
            controller.putChats(page.chats, false);
            int next = 0;
            for (TLRPC.Message message : page.messages) {
                next = message.id;
                if (!(message instanceof TLRPC.TL_messageEmpty)) {
                    message.dialog_id = request.dialogId;
                    request.messages.put(message.id, message);
                    request.fetched++;
                }
            }
            if (page.messages.size() < 100 || next == 0 || request.fetched >= request.limit) {
                finish(request);
            } else {
                load(request, next);
            }
        }));
    }

    private static void finish(Request request) {
        Utilities.globalQueue.postRunnable(() -> {
            ArrayList<Integer> ids = new ArrayList<>(request.messages.keySet());
            Collections.sort(ids, Collections.reverseOrder());
            ArrayList<MessageObject> result = new ArrayList<>();
            for (int i = 0; i < Math.min(ids.size(), request.limit); i++) {
                result.add(new MessageObject(request.account, request.messages.get(ids.get(i)), false, false));
            }
            Collections.reverse(result);
            AndroidUtilities.runOnUIThread(() -> request.callback.run(result, request.error));
        });
    }

    private static String author(MessageObject message) {
        String name = DialogObject.getName(message.currentAccount, message.getFromChatId());
        return TextUtils.isEmpty(name) ? "?" : name;
    }

    private static String label(MessageObject message) {
        if (message.isVoice()) {
            return AstraStrings.t("[голосовое]", "[voice]");
        } else if (message.isRoundVideo()) {
            return AstraStrings.t("[видеосообщение]", "[video message]");
        } else if (message.isAnyKindOfSticker()) {
            return AstraStrings.t("[стикер]", "[sticker]");
        } else if (message.isMusic()) {
            return AstraStrings.t("[музыка]", "[music]");
        } else if (message.isGif()) {
            return "[gif]";
        } else if (message.isVideo()) {
            return AstraStrings.t("[видео]", "[video]");
        } else if (message.isPhoto()) {
            return AstraStrings.t("[фото]", "[photo]");
        } else if (message.getDocument() != null) {
            return AstraStrings.t("[файл]", "[file]");
        } else if (message.isPoll()) {
            return AstraStrings.t("[опрос]", "[poll]");
        } else if (message.messageOwner.media instanceof TLRPC.TL_messageMediaGeo || message.messageOwner.media instanceof TLRPC.TL_messageMediaVenue) {
            return AstraStrings.t("[геопозиция]", "[location]");
        }
        return null;
    }

    public static String transcript(ArrayList<MessageObject> messages) {
        SimpleDateFormat format = new SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US);
        StringBuilder result = new StringBuilder();
        for (MessageObject message : messages) {
            String text = message.messageOwner.message == null ? "" : message.messageOwner.message;
            String label = label(message);
            if (label != null) {
                text = text.isEmpty() ? label : label + " " + text;
            }
            if (!text.isEmpty()) {
                result.append(result.length() == 0 ? "" : "\n").append('[').append(format.format(new Date(message.messageOwner.date * 1000L))).append("] ").append(author(message)).append(": ").append(text);
            }
        }
        return result.toString();
    }

    public static String statistics(ArrayList<MessageObject> messages) {
        HashMap<Long, Integer> authors = new HashMap<>();
        HashMap<Long, String> names = new HashMap<>();
        int[] hours = new int[24];
        int media = 0;
        int characters = 0;
        Calendar calendar = Calendar.getInstance();
        for (MessageObject message : messages) {
            long author = message.getFromChatId();
            if (!names.containsKey(author)) {
                names.put(author, author(message));
            }
            Integer count = authors.get(author);
            authors.put(author, count == null ? 1 : count + 1);
            media += label(message) != null ? 1 : 0;
            characters += message.messageOwner.message == null ? 0 : message.messageOwner.message.length();
            calendar.setTimeInMillis(message.messageOwner.date * 1000L);
            hours[calendar.get(Calendar.HOUR_OF_DAY)]++;
        }
        StringBuilder lines = new StringBuilder(AstraStrings.t("Сообщений: ", "Messages: ")).append(messages.size());
        if (!messages.isEmpty()) {
            DateFormat format = DateFormat.getDateInstance(DateFormat.MEDIUM, LocaleController.getInstance().getCurrentLocale());
            lines.append(AstraStrings.t("\nПериод: ", "\nPeriod: ")).append(format.format(new Date(messages.get(0).messageOwner.date * 1000L))).append(" – ").append(format.format(new Date(messages.get(messages.size() - 1).messageOwner.date * 1000L)));
        }
        lines.append(AstraStrings.t("\nМедиа: ", "\nMedia: ")).append(media).append(AstraStrings.t("\nСимволов: ", "\nCharacters: ")).append(characters);
        lines.append(AstraStrings.t("\n\nПо участникам:", "\n\nBy author:"));
        ArrayList<Map.Entry<Long, Integer>> sorted = new ArrayList<>(authors.entrySet());
        Collections.sort(sorted, (a, b) -> !a.getValue().equals(b.getValue()) ? b.getValue() - a.getValue() : names.get(a.getKey()).compareTo(names.get(b.getKey())));
        int[] counts = new int[sorted.size()];
        for (int i = 0; i < counts.length; i++) {
            counts[i] = sorted.get(i).getValue();
        }
        int[] percents = percentages(counts);
        for (int i = 0; i < counts.length; i++) {
            lines.append("\n• ").append(names.get(sorted.get(i).getKey())).append(": ").append(counts[i]).append(" (").append(percents[i]).append("%)");
        }
        int busiest = 0;
        for (int i = 1; i < 24; i++) {
            if (hours[i] > hours[busiest]) {
                busiest = i;
            }
        }
        if (hours[busiest] > 0) {
            lines.append(AstraStrings.t("\n\nСамый активный час: ", "\n\nBusiest hour: ")).append(String.format(Locale.US, "%02d:00", busiest));
        }
        return lines.toString();
    }

    /** Whole percentages that add up to 100: the points lost to rounding go to the largest remainders. */
    static int[] percentages(int[] counts) {
        long total = 0;
        for (int count : counts) {
            total += count;
        }
        int[] result = new int[counts.length];
        if (total == 0) {
            return result;
        }
        int missing = 100;
        ArrayList<Integer> order = new ArrayList<>();
        for (int i = 0; i < counts.length; i++) {
            result[i] = (int) (counts[i] * 100L / total);
            missing -= result[i];
            order.add(i);
        }
        final long finalTotal = total;
        Collections.sort(order, (a, b) -> Long.compare(counts[b] * 100L % finalTotal, counts[a] * 100L % finalTotal));
        for (int i = 0; i < missing; i++) {
            result[order.get(i)]++;
        }
        return result;
    }
}
