package org.astragram;

import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;

import java.text.DateFormat;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/** A chat as text: export, statistics and what AI summaries read. */
public class AstraHistory {
    public interface Callback {
        void run(ArrayList<MessageObject> messages);
    }

    /** The newest messages of a chat, or of one of its topics, oldest first. */
    public static void recent(int account, long dialogId, long threadId, int limit, Callback callback) {
        load(account, dialogId, threadId, limit, 0, new ArrayList<>(), callback);
    }

    private static void load(int account, long dialogId, long threadId, int limit, int offset, ArrayList<MessageObject> result, Callback callback) {
        MessagesController controller = MessagesController.getInstance(account);
        TLObject request;
        if (threadId != 0) {
            TLRPC.TL_messages_getReplies replies = new TLRPC.TL_messages_getReplies();
            replies.peer = controller.getInputPeer(dialogId);
            replies.msg_id = (int) threadId;
            replies.offset_id = offset;
            replies.limit = 100;
            request = replies;
        } else {
            TLRPC.TL_messages_getHistory history = new TLRPC.TL_messages_getHistory();
            history.peer = controller.getInputPeer(dialogId);
            history.offset_id = offset;
            history.limit = 100;
            request = history;
        }
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            int next = 0;
            int count = 0;
            if (response instanceof TLRPC.messages_Messages) {
                TLRPC.messages_Messages messages = (TLRPC.messages_Messages) response;
                controller.putUsers(messages.users, false);
                controller.putChats(messages.chats, false);
                count = messages.messages.size();
                for (TLRPC.Message message : messages.messages) {
                    if (message instanceof TLRPC.TL_messageEmpty) {
                        continue;
                    }
                    message.dialog_id = dialogId;
                    next = message.id;
                    result.add(new MessageObject(account, message, false, false));
                }
            }
            if (count < 100 || next == 0 || result.size() >= limit) {
                while (result.size() > limit) {
                    result.remove(result.size() - 1);
                }
                Collections.reverse(result);
                callback.run(result);
            } else {
                load(account, dialogId, threadId, limit, next, result, callback);
            }
        }));
    }

    private static String author(MessageObject message) {
        String name = DialogObject.getName(message.currentAccount, message.getFromChatId());
        return TextUtils.isEmpty(name) ? "?" : name;
    }

    private static String label(MessageObject message) {
        if (message.isVoice()) {
            return "[voice]";
        } else if (message.isRoundVideo()) {
            return "[video message]";
        } else if (message.isAnyKindOfSticker()) {
            return "[sticker]";
        } else if (message.isMusic()) {
            return "[music]";
        } else if (message.isGif()) {
            return "[gif]";
        } else if (message.isVideo()) {
            return "[video]";
        } else if (message.isPhoto()) {
            return "[photo]";
        } else if (message.getDocument() != null) {
            return "[file]";
        } else if (message.isPoll()) {
            return "[poll]";
        } else if (message.messageOwner.media instanceof TLRPC.TL_messageMediaGeo || message.messageOwner.media instanceof TLRPC.TL_messageMediaVenue) {
            return "[location]";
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
        HashMap<String, Integer> authors = new HashMap<>();
        int[] hours = new int[24];
        int media = 0;
        int characters = 0;
        Calendar calendar = Calendar.getInstance();
        for (MessageObject message : messages) {
            String author = author(message);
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
        ArrayList<Map.Entry<String, Integer>> sorted = new ArrayList<>(authors.entrySet());
        Collections.sort(sorted, (a, b) -> !a.getValue().equals(b.getValue()) ? b.getValue() - a.getValue() : a.getKey().compareTo(b.getKey()));
        int[] counts = new int[sorted.size()];
        for (int i = 0; i < counts.length; i++) {
            counts[i] = sorted.get(i).getValue();
        }
        int[] percents = percentages(counts);
        for (int i = 0; i < counts.length; i++) {
            lines.append("\n• ").append(sorted.get(i).getKey()).append(": ").append(counts[i]).append(" (").append(percents[i]).append("%)");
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
