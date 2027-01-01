package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.SerializedData;
import org.telegram.tgnet.TLMethod;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_ephemeral;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * What messages of an account with Local Premium were sent as. The server takes the custom emoji and the Premium effects
 * out and refuses checklists, which go as a plain list. This device keeps the original and puts it back over every copy
 * of the server whose text is still the one sent.
 */
class AstraLocalContent {
    private static class Content {
        /** The text the server has, with the custom emoji in it. */
        TLRPC.TL_textWithEntities text = new TLRPC.TL_textWithEntities();
        TLRPC.TL_messageMediaToDo todo;
        long effect;

        Content(String text, ArrayList<TLRPC.MessageEntity> entities) {
            this.text.text = text == null ? "" : text;
            if (entities != null) {
                for (TLRPC.MessageEntity each : entities) {
                    if (each instanceof TLRPC.TL_messageEntityCustomEmoji) {
                        this.text.entities.add(each);
                    }
                }
            }
        }

        boolean isEmpty() {
            return text.entities.isEmpty() && todo == null && effect == 0;
        }

        String save() {
            return AstraLocalPremium.bytes(text) + (todo != null ? " " + AstraLocalPremium.bytes(todo) : effect != 0 ? " -" : "") + (effect != 0 ? " " + effect : "");
        }

        static Content parse(String saved) {
            if (TextUtils.isEmpty(saved)) {
                return null;
            }
            try {
                String[] parts = saved.split(" ");
                SerializedData data = AstraLocalPremium.data(parts[0]);
                TLRPC.TL_textWithEntities text = TLRPC.TL_textWithEntities.TLdeserialize(data, data.readInt32(true), true);
                Content result = new Content(text.text, text.entities);
                if (parts.length > 1 && !parts[1].equals("-")) {
                    data = AstraLocalPremium.data(parts[1]);
                    result.todo = (TLRPC.TL_messageMediaToDo) TLRPC.MessageMedia.TLdeserialize(data, data.readInt32(true), true);
                }
                if (parts.length > 2) {
                    result.effect = Long.parseLong(parts[2]);
                }
                return result;
            } catch (Throwable e) {
                FileLog.e(e);
                return null;
            }
        }
    }

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", Context.MODE_PRIVATE);
    }

    private static String key(int account, long channel, int id) {
        return AstraLocalPremium.self(account) + "_m" + channel + "_" + id;
    }

    private static long dialog(int account, TLGen_InputPeer peer) {
        return peer instanceof TLGen_InputPeer_inputPeerSelf ? AstraLocalPremium.self(account) : DialogObject.getPeerDialogId(peer);
    }

    private static void put(int account, long channel, int id, Content content) {
        String key = key(account, channel, id);
        if (content != null && !content.isEmpty()) {
            AstraLocalStore.put(key, content.save());
        } else if (AstraLocalStore.contains(key)) {
            AstraLocalStore.put(key, null);
        }
    }

    // Scheduled messages: they have IDs of their own, and the server sends each as a new message.

    private static class Scheduled {
        long dialog;
        int id;
        // Below zero: a checklist sent at once, whose answer has not come (the app may be closed before it does).
        /** When it goes, and when it was kept: what the chat had before is not it. */
        int date, kept;
        Content content;
    }

    private static final ConcurrentHashMap<Long, CopyOnWriteArrayList<Scheduled>> scheduled = new ConcurrentHashMap<>();

    private static CopyOnWriteArrayList<Scheduled> scheduled(int account) {
        long self = AstraLocalPremium.self(account);
        CopyOnWriteArrayList<Scheduled> list = scheduled.get(self);
        if (list != null) {
            return list;
        }
        list = new CopyOnWriteArrayList<>();
        try {
            JSONArray saved = new JSONArray(prefs().getString(self + "_scheduled", "[]"));
            int now = ConnectionsManager.getInstance(account).getCurrentTime();
            for (int i = 0; i < saved.length(); i++) {
                JSONObject each = saved.getJSONObject(i);
                Scheduled item = new Scheduled();
                item.dialog = each.getLong("dialog");
                item.id = each.getInt("id");
                item.date = each.getInt("date");
                item.kept = each.getInt("kept");
                item.content = Content.parse(each.getString("content"));
                if (item.content != null && item.date > now - 30 * 86400) {
                    list.add(item);
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        CopyOnWriteArrayList<Scheduled> other = scheduled.putIfAbsent(self, list);
        return other == null ? list : other;
    }

    private static void saveScheduled(int account) {
        JSONArray result = new JSONArray();
        try {
            for (Scheduled each : scheduled(account)) {
                result.put(new JSONObject().put("dialog", each.dialog).put("id", each.id).put("date", each.date).put("kept", each.kept).put("content", each.content.save()));
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        prefs().edit().putString(AstraLocalPremium.self(account) + "_scheduled", result.toString()).apply();
    }

    private static Scheduled find(int account, long dialog, int id) {
        for (Scheduled each : scheduled(account)) {
            if (each.dialog == dialog && each.id == id) {
                return each;
            }
        }
        return null;
    }

    private static int unansweredId(long random) {
        return (int) (random & 0x3fffffff) | 0x80000000;
    }

    private static boolean hasUnanswered(CopyOnWriteArrayList<Scheduled> list) {
        for (Scheduled each : list) {
            if (each.id < 0) {
                return true;
            }
        }
        return false;
    }

    private static synchronized void putScheduled(int account, long dialog, int id, int date, Content content) {
        Scheduled item = find(account, dialog, id);
        if (item != null) {
            scheduled(account).remove(item);
        }
        if (content != null && !content.isEmpty()) {
            Scheduled added = new Scheduled();
            added.dialog = dialog;
            added.id = id;
            added.date = date;
            added.kept = item != null ? item.kept : ConnectionsManager.getInstance(account).getCurrentTime();
            added.content = content;
            scheduled(account).add(added);
        } else if (item == null) {
            return;
        }
        saveScheduled(account);
    }

    /** What the scheduled message that became this one was sent as. */
    private static synchronized Content sentFromSchedule(int account, TLRPC.Message message) {
        long channel = message.peer_id.channel_id;
        Content kept = Content.parse(AstraLocalStore.get(key(account, channel, message.id)));
        if (kept != null) {
            return kept; // another copy of the message got here first
        }
        long dialog = MessageObject.getDialogId(message);
        Scheduled found = null;
        for (Scheduled each : scheduled(account)) {
            if (each.dialog == dialog && each.kept <= message.date + 60 && (each.id > 0 ? message.from_scheduled : message.date < each.kept + 86400) && each.content.text.text.equals(message.message) && (found == null || each.date < found.date)) {
                found = each;
            }
        }
        if (found == null) {
            return null;
        }
        put(account, channel, message.id, found.content);
        scheduled(account).remove(found);
        saveScheduled(account);
        return found.content;
    }

    // Sending.

    private static final ConcurrentHashMap<Long, TLRPC.TL_messageMediaToDo> todos = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<Long, Long> effects = new ConcurrentHashMap<>();

    private static boolean hasEmoji(ArrayList<TLRPC.MessageEntity> entities) {
        if (entities != null) {
            for (int i = 0; i < entities.size(); i++) {
                if (entities.get(i) instanceof TLRPC.TL_messageEntityCustomEmoji) {
                    return true;
                }
            }
        }
        return false;
    }

    private static boolean takesPremium(int account, long effect) {
        if (effect == 0) {
            return false;
        }
        TLGen_AvailableEffect each = MessagesController.getInstance(account).getEffect(effect);
        return each != null && each.premium_required;
    }

    /** Whether the request goes to the server as another one. What the server would refuse is taken out of it. */
    static boolean intercept(int account, TLObject object, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        if (object instanceof TLRPC.TL_messages_sendMessage) {
            TLRPC.TL_messages_sendMessage request = (TLRPC.TL_messages_sendMessage) object;
            if (takesPremium(account, request.effect)) {
                effects.put(request.random_id, request.effect);
                request.effect = 0;
                request.flags &= ~262144;
            }
        } else if (object instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
            if (takesPremium(account, request.effect)) {
                effects.put(request.random_id, request.effect);
                request.effect = 0;
                request.flags &= ~262144;
            }
            if (request.media instanceof TLRPC.TL_inputMediaTodo) {
                sendTodoAsText(account, request, ((TLRPC.TL_inputMediaTodo) request.media).todo, onComplete, onCompleteTimestamp);
                return true;
            }
        } else if (object instanceof TLMethod_messages_sendMultiMedia) {
            TLMethod_messages_sendMultiMedia request = (TLMethod_messages_sendMultiMedia) object;
            if (takesPremium(account, request.effect)) {
                if (!request.multi_media.isEmpty()) {
                    effects.put(request.multi_media.get(0).random_id, request.effect);
                }
                request.effect = 0;
                request.flags &= ~262144;
            }
        } else if (object instanceof TLMethod_messages_editMessage) {
            editTodoAsText(account, (TLMethod_messages_editMessage) object);
        } else if (object instanceof TLMethod_messages_appendTodoList) {
            TLMethod_messages_appendTodoList append = (TLMethod_messages_appendTodoList) object;
            Content kept = Content.parse(AstraLocalStore.get(key(account, append.peer == null ? 0 : append.peer.channel_id, append.msg_id)));
            if (kept != null && kept.todo != null) {
                kept.todo.todo.list.addAll(append.list);
                TLRPC.TL_inputMediaTodo media = new TLRPC.TL_inputMediaTodo();
                media.todo = kept.todo.todo;
                TLMethod_messages_editMessage edit = new TLMethod_messages_editMessage();
                edit.peer = append.peer;
                edit.id = append.msg_id;
                edit.media = media;
                edit.flags |= 16384;
                ConnectionsManager.getInstance(account).sendRequest(edit, (response, error) -> {
                    if (response instanceof TLGen_Updates && onComplete == null && onCompleteTimestamp == null) {
                        MessagesController.getInstance(account).processUpdates((TLGen_Updates) response, false);
                    }
                    AstraGhost.answer(onComplete, onCompleteTimestamp, response, error);
                });
                return true;
            }
        }
        return false;
    }

    private static String plainText(TLGen_TodoList todo) {
        StringBuilder text = new StringBuilder(todo.title == null ? "" : todo.title.text);
        for (TLGen_TodoItem item : todo.list) {
            text.append("\n• ").append(item.title == null ? "" : item.title.text);
        }
        return text.toString();
    }

    private static void sendTodoAsText(int account, TLRPC.TL_messages_sendMedia media, TLGen_TodoList todo, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        TLRPC.TL_messages_sendMessage request = new TLRPC.TL_messages_sendMessage();
        request.message = plainText(todo);
        request.no_webpage = true;
        request.peer = media.peer;
        request.silent = media.silent;
        request.background = media.background;
        request.clear_draft = media.clear_draft;
        request.noforwards = media.noforwards;
        request.random_id = media.random_id;
        request.reply_to = media.reply_to;
        request.schedule_date = media.schedule_date;
        request.send_as = media.send_as;
        request.allow_paid_stars = media.allow_paid_stars;
        request.effect = media.effect;
        request.quick_reply_shortcut = media.quick_reply_shortcut;
        request.flags = (media.reply_to != null ? 1 : 0) | (media.schedule_date != 0 ? 1024 : 0) | (media.send_as != null ? 8192 : 0) | (media.allow_paid_stars != 0 ? media.flags & 2097152 : 0)
            | (media.effect != 0 ? 262144 : 0) | (media.quick_reply_shortcut != null ? 131072 : 0);
        TLRPC.TL_messageMediaToDo kept = new TLRPC.TL_messageMediaToDo();
        kept.todo = todo;
        todos.put(media.random_id, kept);
        if (media.schedule_date == 0 && media.quick_reply_shortcut == null) {
            Content content = new Content(request.message, null);
            content.todo = kept;
            putScheduled(account, dialog(account, media.peer), unansweredId(media.random_id), ConnectionsManager.getInstance(account).getCurrentTime(), content);
        }
        ConnectionsManager.getInstance(account).sendRequest(request, onComplete, onCompleteTimestamp, null, null, ConnectionsManager.RequestFlagInvokeAfter, ConnectionsManager.DEFAULT_DATACENTER_ID, ConnectionsManager.ConnectionTypeGeneric, true);
    }

    static void received(int account, TLObject request, TLObject response) {
        if (request instanceof TLRPC.TL_messages_sendMessage) {
            TLRPC.TL_messages_sendMessage sent = (TLRPC.TL_messages_sendMessage) request;
            keep(account, sent.random_id, sent.message, sent.entities, sent.schedule_date, response);
        } else if (request instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia sent = (TLRPC.TL_messages_sendMedia) request;
            keep(account, sent.random_id, sent.message, sent.entities, sent.schedule_date, response);
        } else if (request instanceof TLMethod_messages_sendMultiMedia) {
            TLMethod_messages_sendMultiMedia sent = (TLMethod_messages_sendMultiMedia) request;
            for (TLGen_InputSingleMedia each : sent.multi_media) {
                keep(account, each.random_id, each.message, each.entities, sent.schedule_date, response);
            }
        } else if (request instanceof TLMethod_messages_editMessage) {
            edited(account, (TLMethod_messages_editMessage) request);
        } else if (request instanceof TLMethod_messages_deleteScheduledMessages && !scheduled(account).isEmpty()) {
            TLMethod_messages_deleteScheduledMessages deleted = (TLMethod_messages_deleteScheduledMessages) request;
            for (int id : deleted.id) {
                putScheduled(account, dialog(account, deleted.peer), id, 0, null);
            }
        }
    }

    private static void keep(int account, long random, String text, ArrayList<TLRPC.MessageEntity> entities, int date, TLObject response) {
        TLRPC.TL_messageMediaToDo todo = todos.remove(random);
        if (todo != null) {
            for (Scheduled each : scheduled(account)) {
                if (each.id == unansweredId(random)) {
                    putScheduled(account, each.dialog, each.id, 0, null);
                }
            }
        }
        Long effect = effects.remove(random);
        if (todo == null && effect == null && !hasEmoji(entities)) {
            return;
        }
        Content content = new Content(text, todo == null ? entities : null);
        content.todo = todo;
        content.effect = effect == null ? 0 : effect;
        if (response instanceof TLGen_Updates_updateShortSentMessage) {
            TLGen_Updates_updateShortSentMessage sent = (TLGen_Updates_updateShortSentMessage) response;
            put(account, 0, sent.id, content);
            if (todo != null) {
                sent.media = todo;
                sent.flags |= 512;
            } else if (!content.text.entities.isEmpty()) {
                sent.entities = merged(sent.entities, content);
                sent.flags |= 128;
            }
            return;
        }
        if (!(response instanceof TLGen_Updates)) {
            return;
        }
        ArrayList<TLGen_Update> list = ((TLGen_Updates) response).updates;
        int id = 0;
        for (TLGen_Update each : list) {
            if (each instanceof TLGen_Update_updateMessageID && ((TLGen_Update_updateMessageID) each).random_id == random) {
                id = ((TLGen_Update_updateMessageID) each).id;
            }
        }
        for (TLGen_Update each : list) {
            boolean isScheduled = each instanceof TLGen_Update_updateNewScheduledMessage;
            TLRPC.Message message = each instanceof TLGen_Update_updateNewMessage ? ((TLGen_Update_updateNewMessage) each).message
                : each instanceof TLGen_Update_updateNewChannelMessage ? ((TLGen_Update_updateNewChannelMessage) each).message
                : isScheduled ? ((TLGen_Update_updateNewScheduledMessage) each).message : null;
            if (id == 0 || message == null || message.id != id || message.peer_id == null) {
                continue;
            }
            if (isScheduled) {
                putScheduled(account, MessageObject.getDialogId(message), id, message.date != 0 ? message.date : date, content);
            } else {
                put(account, message.peer_id.channel_id, id, content);
            }
            apply(content, message);
        }
    }

    // The server's copies.

    private static ArrayList<TLRPC.MessageEntity> merged(ArrayList<TLRPC.MessageEntity> entities, Content content) {
        ArrayList<TLRPC.MessageEntity> result = new ArrayList<>();
        if (entities != null) {
            for (TLRPC.MessageEntity each : entities) {
                if (!(each instanceof TLRPC.TL_messageEntityCustomEmoji)) {
                    result.add(each);
                }
            }
        }
        result.addAll(content.text.entities);
        Collections.sort(result, (a, b) -> a.offset != b.offset ? Integer.compare(a.offset, b.offset) : Integer.compare(b.length, a.length));
        return result;
    }

    private static void apply(Content content, TLRPC.Message message) {
        if (content.effect != 0 && message.effect == 0) {
            message.effect = content.effect;
            message.flags2 |= 4;
        }
        boolean isSame = content.text.text.equals(message.message);
        if (content.todo != null) {
            boolean isPlain = message.media == null || message.media instanceof TLRPC.TL_messageMediaEmpty || message.media instanceof TLRPC.TL_messageMediaWebPage;
            if (isSame && isPlain || message.media instanceof TLRPC.TL_messageMediaToDo) {
                message.media = content.todo;
                message.flags |= 512;
                message.message = "";
                message.entities = new ArrayList<>();
            }
        } else if (isSame && !content.text.entities.isEmpty()) {
            message.entities = merged(message.entities, content);
            message.flags |= 128;
        }
    }

    /** Puts what the account's own message was sent as over the server's copy. */
    static void restore(int account, TLRPC.Message message) {
        if (!message.out || message.peer_id == null || (message.flags & 1073741824) != 0) {
            return;
        }
        String saved = AstraLocalStore.get(key(account, message.peer_id.channel_id, message.id));
        Content content = saved == null ? null : Content.parse(saved);
        CopyOnWriteArrayList<Scheduled> waiting = scheduled(account);
        if (!waiting.isEmpty() && (content == null || !content.text.text.equals(message.message))) {
            Scheduled item = find(account, MessageObject.getDialogId(message), message.id);
            if (item != null && (item.content.text.text.equals(message.message) || item.content.todo != null && message.media instanceof TLRPC.TL_messageMediaToDo && content == null)) {
                content = item.content;
            } else if (content == null && (message.from_scheduled || hasUnanswered(waiting)) && !TextUtils.isEmpty(message.message)) {
                content = sentFromSchedule(account, message);
            }
        }
        if (content != null) {
            apply(content, message);
        }
    }

    // Editing.

    /** What a request sends as text, until its answer comes. */
    private static final Map<TLObject, Content> edits = Collections.synchronizedMap(new WeakHashMap<>());

    private static Content kept(int account, TLMethod_messages_editMessage request) {
        if (request.schedule_date != 0) {
            Scheduled item = find(account, dialog(account, request.peer), request.id);
            return item == null ? null : item.content;
        }
        return Content.parse(AstraLocalStore.get(key(account, request.peer == null ? 0 : request.peer.channel_id, request.id)));
    }

    private static boolean isOther(TLMethod_messages_editMessage request) {
        return request instanceof TL_ephemeral.TL_editMessage || request.quick_reply_shortcut_id != 0;
    }

    private static void editTodoAsText(int account, TLMethod_messages_editMessage request) {
        if (!(request.media instanceof TLRPC.TL_inputMediaTodo) || isOther(request)) {
            return;
        }
        Content current = kept(account, request);
        if (current == null || current.todo == null) {
            return;
        }
        TLRPC.TL_messageMediaToDo todo = new TLRPC.TL_messageMediaToDo();
        todo.todo = ((TLRPC.TL_inputMediaTodo) request.media).todo;
        HashSet<Integer> ids = new HashSet<>();
        for (TLGen_TodoItem item : todo.todo.list) {
            ids.add(item.id);
        }
        for (TLGen_TodoCompletion each : current.todo.completions) {
            if (ids.contains(each.id)) {
                todo.completions.add(each);
                todo.flags |= 1;
            }
        }
        Content content = new Content(plainText(todo.todo), null);
        content.todo = todo;
        edits.put(request, content);
        request.message = content.text.text;
        request.media = null;
        request.entities = new ArrayList<>();
        request.no_webpage = true;
        request.flags = request.flags & ~(16384 | 8) | 2048;
    }

    private static void edited(int account, TLMethod_messages_editMessage request) {
        if (isOther(request)) {
            return;
        }
        Content current = kept(account, request);
        Content content = edits.remove(request);
        if (content == null) {
            if (request.message == null) {
                if (request.schedule_date != 0 && current != null) {
                    putScheduled(account, dialog(account, request.peer), request.id, request.schedule_date, current);
                }
                return;
            }
            content = new Content(request.message, request.entities);
            if (current != null && current.todo != null && current.text.text.equals(request.message)) {
                content.todo = current.todo; // only its time was changed
            }
        }
        content.effect = current == null ? 0 : current.effect;
        if (request.schedule_date != 0) {
            putScheduled(account, dialog(account, request.peer), request.id, request.schedule_date, content);
        } else {
            put(account, request.peer == null ? 0 : request.peer.channel_id, request.id, content);
        }
    }

    /** For the server nothing changed when only the custom emoji did: the edit is done here. */
    static TLObject refused(int account, TLObject object, TLRPC.TL_error error) {
        if (!(object instanceof TLMethod_messages_editMessage) || error.text == null || !error.text.contains("MESSAGE_NOT_MODIFIED")) {
            return null;
        }
        TLMethod_messages_editMessage request = (TLMethod_messages_editMessage) object;
        if (isOther(request) || !edits.containsKey(request) && !hasEmoji(request.entities) && kept(account, request) == null) {
            return null;
        }
        edited(account, request);
        refresh(account, request);
        TLGen_Updates_updates updates = new TLGen_Updates_updates();
        updates.date = ConnectionsManager.getInstance(account).getCurrentTime();
        return updates;
    }

    /** Shows the message as it is kept now: the server's copy goes the way of an edited one. */
    private static void refresh(int account, TLMethod_messages_editMessage edit) {
        TLMethod<?> object;
        TLGen_InputMessage_inputMessageID input = new TLGen_InputMessage_inputMessageID();
        input.id = edit.id;
        if (edit.schedule_date != 0) {
            TLMethod_messages_getScheduledMessages request = new TLMethod_messages_getScheduledMessages();
            request.peer = edit.peer;
            request.id.add(edit.id);
            object = request;
        } else if (edit.peer != null && edit.peer.channel_id != 0) {
            TLMethod_channels_getMessages request = new TLMethod_channels_getMessages();
            request.channel = MessagesController.getInstance(account).getInputChannel(edit.peer.channel_id);
            request.id.add(input);
            object = request;
        } else {
            TLMethod_messages_getMessages request = new TLMethod_messages_getMessages();
            request.id.add(input);
            object = request;
        }
        ConnectionsManager.getInstance(account).sendRequest(object, (response, error) -> {
            if (!(response instanceof TLGen_messages_Messages)) {
                return;
            }
            TLGen_messages_Messages result = (TLGen_messages_Messages) response;
            ArrayList<TLGen_Update> list = new ArrayList<>();
            for (TLRPC.Message message : result.messages) {
                if (message.id != edit.id || message instanceof TLRPC.TL_messageEmpty || message.peer_id == null) {
                    continue;
                }
                if (edit.schedule_date != 0) {
                    TLGen_Update_updateNewScheduledMessage update = new TLGen_Update_updateNewScheduledMessage();
                    update.message = message;
                    list.add(update);
                } else if (message.peer_id.channel_id != 0) {
                    TLGen_Update_updateEditChannelMessage update = new TLGen_Update_updateEditChannelMessage();
                    update.message = message;
                    list.add(update);
                } else {
                    TLGen_Update_updateEditMessage update = new TLGen_Update_updateEditMessage();
                    update.message = message;
                    list.add(update);
                }
            }
            if (!list.isEmpty()) {
                MessagesController.getInstance(account).processUpdateArray(list, result.users, result.chats, false, 0);
            }
        });
    }

    /** What was checked in a checklist the server has as a list; false: the checklist is the server's. */
    static boolean toggle(int account, TLMethod_messages_toggleTodoCompleted request) {
        long channel = request.peer == null ? 0 : request.peer.channel_id;
        Content kept = Content.parse(AstraLocalStore.get(key(account, channel, request.msg_id)));
        if (kept == null || kept.todo == null) {
            return false;
        }
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        for (int id : request.completed) {
            MessageObject.toggleTodo(account, AstraLocalPremium.self(account), kept.todo, id, true, now);
        }
        for (int id : request.incompleted) {
            MessageObject.toggleTodo(account, AstraLocalPremium.self(account), kept.todo, id, false, now);
        }
        put(account, channel, request.msg_id, kept);
        return true;
    }
}
