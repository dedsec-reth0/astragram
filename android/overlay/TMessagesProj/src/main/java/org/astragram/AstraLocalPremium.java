package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.TextUtils;
import android.util.Base64;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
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
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_account;
import org.telegram.tgnet.tl.TL_stories;
import org.telegram.tgnet.tl.TL_update;
import org.telegram.ui.Components.Reactions.ReactionsLayoutInBubble;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Local Premium: what Telegram's server takes only from real Premium is kept on this device and put back over what the
 * server sends. Requests the server would refuse are answered here, others go without the part it would refuse. An
 * account with real Premium never gets here.
 */
public class AstraLocalPremium {
    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", Context.MODE_PRIVATE);
    }

    /** The app shows the account as Premium, and the server does not. */
    public static boolean is(int account) {
        UserConfig config = UserConfig.getInstance(account);
        return AstraConfig.localPremium && config.isClientActivated() && !config.isRealPremium();
    }

    static long self(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    static String bytes(TLObject object) {
        SerializedData data = new SerializedData(object.getObjectSize());
        object.serializeToStream(data);
        String result = Base64.encodeToString(data.toByteArray(), Base64.NO_WRAP);
        data.cleanup();
        return result;
    }

    static SerializedData data(String text) {
        return new SerializedData(Base64.decode(text, Base64.NO_WRAP));
    }

    static void put(int account, String key, TLObject value) {
        prefs().edit().putString(self(account) + "_" + key, value == null ? "" : bytes(value)).apply();
    }

    /** null: nothing is kept; empty: it was turned off here. */
    static String get(int account, String key) {
        return prefs().getString(self(account) + "_" + key, null);
    }

    // The look: the emoji status and the colours.

    static JSONObject look(int account) {
        String saved = get(account, "look");
        try {
            return !is(account) ? null : saved == null ? new JSONObject() : new JSONObject(saved);
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    private static void setLook(int account, Object... pairs) {
        JSONObject look = look(account);
        if (look == null) {
            return;
        }
        for (int i = 0; i < pairs.length; i += 2) {
            try {
                look.put((String) pairs[i], pairs[i + 1] == null ? JSONObject.NULL : pairs[i + 1]);
            } catch (Exception ignore) {
            }
            if (pairs[i + 1] == null) {
                look.remove((String) pairs[i]);
            }
        }
        prefs().edit().putString(self(account) + "_look", look.toString()).apply();
        AndroidUtilities.runOnUIThread(() -> {
            AstraGifts.changed();
            AstraGifts.sendProfile(account);
        });
    }

    /** What the others' AstraGram gets of it; JSON's null takes it off there. */
    static Object shared(int account) {
        JSONObject look = look(account);
        if (look == null) {
            return JSONObject.NULL;
        }
        try {
            JSONObject result = new JSONObject(look.toString());
            for (String key : new String[]{"status", "backgroundEmoji", "profileBackgroundEmoji"}) {
                if (result.has(key)) {
                    result.put(key, result.optString(key));
                }
            }
            return result;
        } catch (Exception e) {
            return JSONObject.NULL;
        }
    }

    // Requests.

    private static TLRPC.TL_updates updates(int account) {
        TLRPC.TL_updates updates = new TLRPC.TL_updates();
        updates.date = ConnectionsManager.getInstance(account).getCurrentTime();
        return updates;
    }

    /** The server's answer to a request it would refuse, made here; null: the request is the server's. */
    static TLObject answer(int account, TLObject object) {
        if (object instanceof TL_account.updateEmojiStatus) {
            TLRPC.EmojiStatus status = ((TL_account.updateEmojiStatus) object).emoji_status;
            if (status instanceof TLRPC.TL_emojiStatus) {
                TLRPC.TL_emojiStatus emoji = (TLRPC.TL_emojiStatus) status;
                setLook(account, "status", emoji.document_id, "statusUntil", (emoji.flags & 1) != 0 ? emoji.until : null);
            } else {
                setLook(account, "status", null, "statusUntil", null);
            }
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TL_account.updateColor) {
            TL_account.updateColor request = (TL_account.updateColor) object;
            boolean profile = request.for_profile;
            TLRPC.PeerColor color = request.color;
            boolean plain = color == null || color instanceof TLRPC.TL_peerColor;
            setLook(account, profile ? "profileColor" : "nameColor", color != null && plain && (color.flags & 1) != 0 ? color.color : null,
                profile ? "profileBackgroundEmoji" : "backgroundEmoji", color != null && plain && (color.flags & 2) != 0 ? color.background_emoji_id : null);
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TL_account.updateBusinessWorkHours || object instanceof TL_account.updateBusinessLocation || object instanceof TL_account.updateBusinessIntro
            || object instanceof TL_account.updateBusinessGreetingMessage || object instanceof TL_account.updateBusinessAwayMessage) {
            // The business screens put the value over the account's before they ask the server.
            AndroidUtilities.runOnUIThread(() -> keepBusiness(account), 300);
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TL_stories.TL_stories_activateStealthMode) {
            prefs().edit().putInt(self(account) + "_stealth", ConnectionsManager.getInstance(account).getCurrentTime() + (int) MessagesController.getInstance(account).config.stealthModeFuture.getSeconds()).apply();
            return updates(account);
        }
        if (isStealth(account) && (object instanceof TL_stories.TL_stories_readStories || object instanceof TL_stories.TL_stories_incrementStoryViews)) {
            return new TLRPC.TL_boolTrue();
        }
        TLObject boosts = AstraLocalBusiness.boosts(account, object);
        if (boosts != null) {
            return boosts;
        }
        TLObject business = AstraLocalBusiness.answer(account, object);
        if (business != null) {
            return business;
        }
        if (object instanceof TLRPC.TL_messages_toggleTodoCompleted || object instanceof TLRPC.TL_messages_appendTodoList) {
            return changeTodo(account, object);
        }
        return null;
    }

    static boolean isStealth(int account) {
        return prefs().getInt(self(account) + "_stealth", 0) > ConnectionsManager.getInstance(account).getCurrentTime();
    }

    /** Whether the request is answered here, sent as another one or changed for the server. */
    static boolean intercept(int account, TLObject object, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        if (!is(account)) {
            return false;
        }
        TLObject answer = answer(account, object);
        if (answer != null) {
            return AstraGhost.answer(onComplete, onCompleteTimestamp, answer, null);
        }
        if (object instanceof TLRPC.TL_messages_sendReaction) {
            keepReactions(account, (TLRPC.TL_messages_sendReaction) object);
        } else if (object instanceof TLRPC.TL_messages_sendMessage) {
            TLRPC.TL_messages_sendMessage request = (TLRPC.TL_messages_sendMessage) object;
            if (takesPremium(account, request.effect)) {
                request.effect = 0;
                request.flags &= ~262144;
            }
        } else if (object instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
            if (takesPremium(account, request.effect)) {
                request.effect = 0;
                request.flags &= ~262144;
            }
            if (request.media instanceof TLRPC.TL_inputMediaTodo && DialogObject.getPeerDialogId(request.peer) != self(account)) {
                sendTodoAsText(account, request, ((TLRPC.TL_inputMediaTodo) request.media).todo, onComplete, onCompleteTimestamp);
                return true;
            }
        }
        return false;
    }

    private static boolean takesPremium(int account, long effect) {
        if (effect == 0) {
            return false;
        }
        TLRPC.TL_availableEffect each = MessagesController.getInstance(account).getEffect(effect);
        return each != null && each.premium_required;
    }

    /** Changes the server's answer before the app sees it. */
    static void received(int account, TLObject request, TLObject response) {
        if (response == null || !is(account)) {
            return;
        }
        if (request instanceof TLRPC.TL_messages_sendMessage) {
            TLRPC.TL_messages_sendMessage sent = (TLRPC.TL_messages_sendMessage) request;
            TLRPC.TL_messageMediaToDo todo = todos.remove(sent.random_id);
            if (todo != null || hasEmoji(sent.entities)) {
                keepContent(account, sent.random_id, sent.message, todo == null ? sent.entities : null, todo, response);
            }
        } else if (request instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia sent = (TLRPC.TL_messages_sendMedia) request;
            if (hasEmoji(sent.entities)) {
                keepContent(account, sent.random_id, sent.message, sent.entities, null, response);
            }
        } else if (request instanceof TLRPC.TL_messages_editMessage) {
            TLRPC.TL_messages_editMessage sent = (TLRPC.TL_messages_editMessage) request;
            String key = key(account, sent.peer, sent.id);
            if (hasEmoji(sent.entities)) {
                keep(key, sent.message, sent.entities, null);
            } else if (sent.message != null) {
                prefs().edit().remove(key).apply();
            }
        } else if (request instanceof TLRPC.TL_users_getFullUser && response instanceof TLRPC.TL_users_userFull && ((TLRPC.TL_users_userFull) response).full_user.id == self(account)) {
            showBusiness(account, ((TLRPC.TL_users_userFull) response).full_user);
        } else {
            AstraLocalBusiness.received(account, request, response);
        }
    }

    // Custom emoji and checklists.

    private static final ConcurrentHashMap<Long, TLRPC.TL_messageMediaToDo> todos = new ConcurrentHashMap<>();

    private static boolean hasEmoji(ArrayList<TLRPC.MessageEntity> entities) {
        for (TLRPC.MessageEntity each : entities) {
            if (each instanceof TLRPC.TL_messageEntityCustomEmoji) {
                return true;
            }
        }
        return false;
    }

    private static void sendTodoAsText(int account, TLRPC.TL_messages_sendMedia media, TLRPC.TodoList todo, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        TLRPC.TL_messages_sendMessage request = new TLRPC.TL_messages_sendMessage();
        StringBuilder text = new StringBuilder(todo.title == null ? "" : todo.title.text);
        for (TLRPC.TodoItem item : todo.list) {
            text.append("\n• ").append(item.title.text);
        }
        request.message = text.toString();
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
        request.flags = (media.reply_to != null ? 1 : 0) | (media.schedule_date != 0 ? 1024 : 0) | (media.send_as != null ? 8192 : 0) | (media.allow_paid_stars != 0 ? media.flags & 2097152 : 0);
        TLRPC.TL_messageMediaToDo kept = new TLRPC.TL_messageMediaToDo();
        kept.todo = todo;
        todos.put(media.random_id, kept);
        ConnectionsManager.getInstance(account).sendRequest(request, onComplete, onCompleteTimestamp, null, null, ConnectionsManager.RequestFlagInvokeAfter, ConnectionsManager.DEFAULT_DATACENTER_ID, ConnectionsManager.ConnectionTypeGeneric, true);
    }

    static String key(int account, TLRPC.InputPeer peer, int id) {
        long channel = peer == null ? 0 : peer.channel_id;
        return self(account) + "_m" + channel + "_" + id;
    }

    private static String key(int account, TLRPC.Message message) {
        return self(account) + "_m" + (message.peer_id == null ? 0 : message.peer_id.channel_id) + "_" + message.id;
    }

    private static void keep(String key, String text, ArrayList<TLRPC.MessageEntity> entities, TLRPC.TL_messageMediaToDo todo) {
        TLRPC.TL_textWithEntities kept = new TLRPC.TL_textWithEntities();
        kept.text = text == null ? "" : text;
        if (entities != null) {
            kept.entities = entities;
        }
        prefs().edit().putString(key, bytes(kept) + (todo == null ? "" : " " + bytes(todo))).apply();
    }

    private static void keepContent(int account, long random, String text, ArrayList<TLRPC.MessageEntity> entities, TLRPC.TL_messageMediaToDo todo, TLObject response) {
        if (response instanceof TLRPC.TL_updateShortSentMessage) {
            TLRPC.TL_updateShortSentMessage sent = (TLRPC.TL_updateShortSentMessage) response;
            keep(self(account) + "_m0_" + sent.id, text, entities, todo);
            if (todo != null) {
                sent.media = todo;
                sent.flags |= 512;
            } else {
                sent.entities = entities;
                sent.flags |= 128;
            }
            return;
        }
        if (!(response instanceof TLRPC.Updates)) {
            return;
        }
        ArrayList<TLRPC.Update> list = ((TLRPC.Updates) response).updates;
        int id = 0;
        for (TLRPC.Update each : list) {
            if (each instanceof TL_update.TL_updateMessageID && ((TL_update.TL_updateMessageID) each).random_id == random) {
                id = ((TL_update.TL_updateMessageID) each).id;
            }
        }
        for (TLRPC.Update each : list) {
            TLRPC.Message message = each instanceof TL_update.TL_updateNewMessage ? ((TL_update.TL_updateNewMessage) each).message
                : each instanceof TL_update.TL_updateNewChannelMessage ? ((TL_update.TL_updateNewChannelMessage) each).message : null;
            if (message != null && message.id == id) {
                keep(key(account, message), text, entities, todo);
                restore(account, message);
            }
        }
    }

    /** Puts what the message was sent as over the server's copy, as long as its text is the one sent. */
    public static void restore(int account, TLRPC.Message message) {
        if (message == null || message.id <= 0 || !is(account)) {
            return;
        }
        if (message.out && message.peer_id != null) {
            String kept = prefs().getString(key(account, message), null);
            if (kept != null) {
                try {
                    String[] parts = kept.split(" ");
                    SerializedData data = data(parts[0]);
                    TLRPC.TL_textWithEntities text = TLRPC.TL_textWithEntities.TLdeserialize(data, data.readInt32(true), true);
                    if (parts.length > 1) {
                        if (text.text.equals(message.message) || message.media instanceof TLRPC.TL_messageMediaToDo) {
                            SerializedData todo = data(parts[1]);
                            message.media = TLRPC.MessageMedia.TLdeserialize(todo, todo.readInt32(true), true);
                            message.flags |= 512;
                        }
                    } else if (text.text.equals(message.message)) {
                        message.entities = text.entities;
                        message.flags |= 128;
                    }
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            }
        }
        if (message.reactions != null || prefs().contains(reactionsKey(account, message))) {
            message.reactions = withReactions(account, message, message.reactions);
        }
    }

    private static TLObject changeTodo(int account, TLObject object) {
        boolean toggles = object instanceof TLRPC.TL_messages_toggleTodoCompleted;
        String key = toggles ? key(account, ((TLRPC.TL_messages_toggleTodoCompleted) object).peer, ((TLRPC.TL_messages_toggleTodoCompleted) object).msg_id)
            : key(account, ((TLRPC.TL_messages_appendTodoList) object).peer, ((TLRPC.TL_messages_appendTodoList) object).msg_id);
        String kept = prefs().getString(key, null);
        if (kept == null || !kept.contains(" ")) {
            return null;
        }
        String[] parts = kept.split(" ");
        SerializedData data = data(parts[1]);
        TLRPC.TL_messageMediaToDo todo = (TLRPC.TL_messageMediaToDo) TLRPC.MessageMedia.TLdeserialize(data, data.readInt32(true), true);
        if (toggles) {
            for (int id : ((TLRPC.TL_messages_toggleTodoCompleted) object).completed) {
                MessageObject.toggleTodo(account, self(account), todo, id, true, ConnectionsManager.getInstance(account).getCurrentTime());
            }
            for (int id : ((TLRPC.TL_messages_toggleTodoCompleted) object).incompleted) {
                MessageObject.toggleTodo(account, self(account), todo, id, false, ConnectionsManager.getInstance(account).getCurrentTime());
            }
        } else {
            todo.todo.list.addAll(((TLRPC.TL_messages_appendTodoList) object).list);
        }
        prefs().edit().putString(key, parts[0] + " " + bytes(todo)).apply();
        return updates(account);
    }

    // Reactions.

    private static String reactionsKey(int account, TLRPC.Message message) {
        return self(account) + "_r" + (message.peer_id == null ? 0 : message.peer_id.channel_id) + "_" + message.id;
    }

    private static String text(TLRPC.Reaction reaction) {
        return reaction instanceof TLRPC.TL_reactionCustomEmoji ? "" + ((TLRPC.TL_reactionCustomEmoji) reaction).document_id : reaction instanceof TLRPC.TL_reactionEmoji ? ((TLRPC.TL_reactionEmoji) reaction).emoticon : "";
    }

    /** The server takes one ordinary reaction: the last. The others stay here. */
    private static void keepReactions(int account, TLRPC.TL_messages_sendReaction request) {
        String key = self(account) + "_r" + (request.peer == null ? 0 : request.peer.channel_id) + "_" + request.msg_id;
        TLRPC.Reaction ordinary = null;
        for (TLRPC.Reaction each : request.reaction) {
            if (each instanceof TLRPC.TL_reactionEmoji) {
                ordinary = each;
            }
        }
        ArrayList<String> kept = new ArrayList<>();
        for (TLRPC.Reaction each : request.reaction) {
            if (each != ordinary && !text(each).isEmpty()) {
                kept.add(text(each));
            }
        }
        if (kept.isEmpty()) {
            prefs().edit().remove(key).apply();
            return;
        }
        prefs().edit().putString(key, TextUtils.join(" ", kept)).apply();
        request.reaction = new ArrayList<>();
        if (ordinary != null) {
            request.reaction.add(ordinary);
        } else {
            request.flags &= ~1;
        }
    }

    public static TLRPC.TL_messageReactions withReactions(int account, TLRPC.Message message, TLRPC.TL_messageReactions reactions) {
        String kept = message == null || !is(account) ? null : prefs().getString(reactionsKey(account, message), null);
        if (kept == null) {
            return reactions;
        }
        if (reactions == null) {
            reactions = new TLRPC.TL_messageReactions();
            reactions.can_see_list = message.dialog_id > 0;
            message.flags |= 1048576;
        }
        for (String each : kept.split(" ")) {
            TLRPC.Reaction reaction;
            if (each.matches("-?\\d{5,}")) {
                reaction = new TLRPC.TL_reactionCustomEmoji();
                ((TLRPC.TL_reactionCustomEmoji) reaction).document_id = Long.parseLong(each);
            } else {
                reaction = new TLRPC.TL_reactionEmoji();
                ((TLRPC.TL_reactionEmoji) reaction).emoticon = each;
            }
            TLRPC.ReactionCount found = null;
            int order = 0;
            for (TLRPC.ReactionCount count : reactions.results) {
                order = Math.max(order, count.chosen_order + 1);
                if (ReactionsLayoutInBubble.equalsTLReaction(count.reaction, reaction)) {
                    found = count;
                }
            }
            if (found == null) {
                found = new TLRPC.TL_reactionCount();
                found.reaction = reaction;
                reactions.results.add(found);
            }
            if (!found.chosen) {
                found.chosen = true;
                found.chosen_order = order;
                found.flags |= 1;
                found.count++;
            }
        }
        return reactions;
    }

    // Business settings.

    private static void keepBusiness(int account) {
        TLRPC.UserFull full = MessagesController.getInstance(account).getUserFull(self(account));
        if (full == null) {
            return;
        }
        put(account, "hours", full.business_work_hours);
        put(account, "location", full.business_location);
        put(account, "intro", full.business_intro);
        put(account, "greeting", full.business_greeting_message);
        put(account, "away", full.business_away_message);
    }

    static TLRPC.UserFull business(int account) {
        TLRPC.UserFull full = new TLRPC.TL_userFull();
        showBusiness(account, full);
        return full;
    }

    private static void showBusiness(int account, TLRPC.UserFull full) {
        try {
            String hours = get(account, "hours"), location = get(account, "location"), intro = get(account, "intro"), greeting = get(account, "greeting"), away = get(account, "away");
            if (hours == null) {
                return;
            }
            full.flags2 &= ~(1 | 2 | 4 | 8 | 16);
            SerializedData data;
            full.business_work_hours = hours.isEmpty() ? null : TL_account.TL_businessWorkHours.TLdeserialize(data = data(hours), data.readInt32(true), true);
            full.business_location = location == null || location.isEmpty() ? null : TLRPC.TL_businessLocation.TLdeserialize(data = data(location), data.readInt32(true), true);
            full.business_intro = intro == null || intro.isEmpty() ? null : TL_account.TL_businessIntro.TLdeserialize(data = data(intro), data.readInt32(true), true);
            full.business_greeting_message = greeting == null || greeting.isEmpty() ? null : TL_account.TL_businessGreetingMessage.TLdeserialize(data = data(greeting), data.readInt32(true), true);
            full.business_away_message = away == null || away.isEmpty() ? null : TL_account.TL_businessAwayMessage.TLdeserialize(data = data(away), data.readInt32(true), true);
            full.flags2 |= (full.business_work_hours != null ? 1 : 0) | (full.business_location != null ? 2 : 0) | (full.business_greeting_message != null ? 4 : 0) | (full.business_away_message != null ? 8 : 0) | (full.business_intro != null ? 16 : 0);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
