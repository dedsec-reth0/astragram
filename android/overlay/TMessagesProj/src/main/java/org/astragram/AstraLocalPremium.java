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
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.SerializedData;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.TLEnumObject;
import org.telegram.tlgen.*;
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

    /** The look from a file of the account's other device, in place of the one here. */
    static void replaceLook(int account, JSONObject look, boolean isKept) {
        if (!isKept || UserConfig.getInstance(account).isRealPremium()) {
            return;
        }
        prefs().edit().remove(self(account) + "_look").remove(self(account) + "_statusGift").remove(self(account) + "_nameGift").apply();
        restore(account, look == null ? new JSONObject() : look);
    }

    /** The look the account has on its other device, where none is set here. It had Local Premium on there. */
    static void restore(int account, JSONObject look) {
        if (look == null || get(account, "look") != null || UserConfig.getInstance(account).isRealPremium()) {
            return;
        }
        JSONObject result = new JSONObject();
        try {
            for (java.util.Iterator<String> i = look.keys(); i.hasNext(); ) {
                String key = i.next();
                result.put(key, AstraBot.big(look, key));
            }
        } catch (Exception e) {
            return;
        }
        prefs().edit().putString(self(account) + "_look", result.toString()).apply();
        if (!AstraConfig.localPremium) {
            AstraConfig.set("localPremium", true);
            NotificationCenter.getGlobalInstance().postNotificationName(NotificationCenter.premiumStatusChangedGlobal);
            NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.currentUserPremiumStatusChanged);
        }
    }

    /** The gift worn as the emoji status, which only this device shows; null without one. */
    static TLRPC.EmojiStatus giftStatus(int account) {
        String saved = is(account) ? get(account, "statusGift") : null;
        if (TextUtils.isEmpty(saved)) {
            return null;
        }
        SerializedData data = data(saved);
        TLRPC.EmojiStatus status = TLRPC.EmojiStatus.TLdeserialize(data, data.readInt32(false), false);
        return DialogObject.getEmojiStatusUntil(status) > 0 && DialogObject.getEmojiStatusUntil(status) <= AstraOwn.now() ? null : status;
    }

    /** The gift's colour as the name's colour. */
    static TLRPC.PeerColor giftColor(int account) {
        String saved = is(account) ? get(account, "nameGift") : null;
        if (TextUtils.isEmpty(saved)) {
            return null;
        }
        SerializedData data = data(saved);
        return TLRPC.PeerColor.TLdeserialize(data, data.readInt32(false), false);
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

    private static TLGen_Updates_updates updates(int account) {
        TLGen_Updates_updates updates = new TLGen_Updates_updates();
        updates.date = ConnectionsManager.getInstance(account).getCurrentTime();
        return updates;
    }

    /** The server's answer to a request it would refuse, made here; null: the request is the server's. */
    static TLObject answer(int account, TLObject object) {
        if (object instanceof TLMethod_account_updateEmojiStatus) {
            TLRPC.EmojiStatus status = ((TLMethod_account_updateEmojiStatus) object).emoji_status;
            if (status instanceof TLRPC.TL_emojiStatus) {
                TLRPC.TL_emojiStatus emoji = (TLRPC.TL_emojiStatus) status;
                setLook(account, "status", emoji.document_id, "statusUntil", (emoji.flags & 1) != 0 ? emoji.until : null);
            } else {
                setLook(account, "status", null, "statusUntil", null);
            }
            TLGen_User me = UserConfig.getInstance(account).getCurrentUser();
            TLRPC.EmojiStatus gift = null;
            if (status instanceof TLRPC.TL_inputEmojiStatusCollectible && me != null && me.emoji_status instanceof TLRPC.TL_emojiStatusCollectible
                && ((TLRPC.TL_emojiStatusCollectible) me.emoji_status).collectible_id == ((TLRPC.TL_inputEmojiStatusCollectible) status).collectible_id) {
                gift = me.emoji_status;
            }
            put(account, "statusGift", gift);
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (object instanceof TLMethod_account_updateColor) {
            TLMethod_account_updateColor request = (TLMethod_account_updateColor) object;
            boolean profile = request.for_profile;
            TLRPC.PeerColor color = request.color;
            boolean plain = color == null || color instanceof TLRPC.TL_peerColor;
            if (!profile) {
                TLGen_User me = UserConfig.getInstance(account).getCurrentUser();
                boolean gift = !plain && me != null && me.color instanceof TLRPC.TL_peerColorCollectible && me.color.collectible_id == color.collectible_id;
                put(account, "nameGift", gift ? me.color : null);
            }
            setLook(account, profile ? "profileColor" : "nameColor", color != null && plain && (color.flags & 1) != 0 ? color.color : null,
                profile ? "profileBackgroundEmoji" : "backgroundEmoji", color != null && plain && (color.flags & 2) != 0 ? color.background_emoji_id : null);
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (object instanceof TLMethod_messages_toggleDialogFilterTags) {
            return new TLEnumObject<>(TLGen_Bool.boolTrue); // the folders' screen keeps the switch itself
        }
        if (object instanceof TLMethod_account_updateBusinessWorkHours || object instanceof TLMethod_account_updateBusinessLocation || object instanceof TLMethod_account_updateBusinessIntro
            || object instanceof TLMethod_account_updateBusinessGreetingMessage || object instanceof TLMethod_account_updateBusinessAwayMessage) {
            // The business screens put the value over the account's in the same turn as they ask the server.
            AndroidUtilities.runOnUIThread(() -> keepBusiness(account));
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (object instanceof TLMethod_stories_activateStealthMode) {
            prefs().edit().putInt(self(account) + "_stealth", ConnectionsManager.getInstance(account).getCurrentTime() + (int) MessagesController.getInstance(account).config.stealthModeFuture.getSeconds()).apply();
            return updates(account);
        }
        if (object instanceof TLMethod_stories_readStories && hidesView(account, ((TLMethod_stories_readStories) object).peer)
            || object instanceof TLMethod_stories_incrementStoryViews && hidesView(account, ((TLMethod_stories_incrementStoryViews) object).peer)) {
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        TLObject boosts = AstraLocalBusiness.boosts(account, object);
        if (boosts != null) {
            return boosts;
        }
        TLObject business = AstraLocalBusiness.answer(account, object);
        if (business != null) {
            return business;
        }
        if (object instanceof TLMethod_messages_sendReaction && isSelf(account, ((TLMethod_messages_sendReaction) object).peer)) {
            return keepTags(account, (TLMethod_messages_sendReaction) object);
        }
        if (object instanceof TLMethod_messages_updateSavedReactionTag) {
            return new TLEnumObject<>(TLGen_Bool.boolTrue); // the app keeps the tags' names itself
        }
        if (object instanceof TLMethod_messages_getSavedReactionTags && ((TLMethod_messages_getSavedReactionTags) object).hash != 0) {
            return new TLGen_messages_SavedReactionTags_savedReactionTagsNotModified(); // the server knows less than the app
        }
        if (object instanceof TLMethod_messages_toggleTodoCompleted && AstraLocalContent.toggle(account, (TLMethod_messages_toggleTodoCompleted) object)) {
            return updates(account);
        }
        return null;
    }

    static boolean isStealth(int account) {
        return prefs().getInt(self(account) + "_stealth", 0) > ConnectionsManager.getInstance(account).getCurrentTime();
    }

    /**
     * Whether a view of this author's stories is not reported. A view of a newer story reports the older ones too, so an
     * author whose stories were seen in stealth gets no views for as long as a story can last.
     */
    private static boolean hidesView(int account, TLGen_InputPeer peer) {
        String author = String.valueOf(DialogObject.getPeerDialogId(peer));
        String key = self(account) + "_stealthAuthors";
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        JSONObject authors;
        try {
            authors = new JSONObject(prefs().getString(key, "{}"));
        } catch (Exception e) {
            authors = new JSONObject();
        }
        if (!isStealth(account)) {
            return authors.optInt(author) > now;
        }
        for (java.util.Iterator<String> i = authors.keys(); i.hasNext(); ) {
            if (authors.optInt(i.next()) <= now) {
                i.remove();
            }
        }
        try {
            authors.put(author, now + 2 * 24 * 60 * 60);
        } catch (Exception ignore) {
        }
        prefs().edit().putString(key, authors.toString()).apply();
        return true;
    }

    /** What the stealth mode's message says: a view already reported can not be taken back here. */
    public static CharSequence stealthHint(int account) {
        long minutes = MessagesController.getInstance(account).config.stealthModeFuture.getSeconds() / 60;
        return AstraStrings.t("Авторы историй, которые вы посмотрите в следующие " + minutes + " мин., не увидят вас в списках просмотревших.",
            "The creators of stories you will view in the next " + minutes + " minutes won’t see you in viewers’ lists.");
    }

    /** Whether the request is answered here, sent as another one or changed for the server. */
    static boolean intercept(int account, TLObject object, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        if (!is(account)) {
            return false;
        }
        TLObject answer = answer(account, object);
        if (answer != null) {
            boolean refused = answer instanceof TLRPC.TL_error;
            return AstraGhost.answer(onComplete, onCompleteTimestamp, refused ? null : answer, refused ? (TLRPC.TL_error) answer : null);
        }
        if (object instanceof TLMethod_messages_search && !((TLMethod_messages_search) object).saved_reaction.isEmpty() && isSelf(account, ((TLMethod_messages_search) object).peer)) {
            searchTag(account, (TLMethod_messages_search) object, onComplete, onCompleteTimestamp);
            return true;
        }
        if (object instanceof TLMethod_messages_sendReaction) {
            keepReactions(account, (TLMethod_messages_sendReaction) object);
        }
        return AstraLocalBusiness.intercept(account, object, onComplete, onCompleteTimestamp) || AstraLocalContent.intercept(account, object, onComplete, onCompleteTimestamp);
    }

    /** Changes the server's answer before the app sees it. */
    static void received(int account, TLObject request, TLObject response) {
        if (response == null || !is(account)) {
            return;
        }
        AstraLocalContent.received(account, request, response);
        if (request instanceof TLMethod_users_getFullUser && response instanceof TLGen_users_UserFull && ((TLGen_users_UserFull) response).full_user.id == self(account)) {
            showBusiness(account, ((TLGen_users_UserFull) response).full_user);
        } else {
            AstraLocalBusiness.received(account, request, response);
        }
    }

    /** An answer in place of the server's error; null: the error stays. */
    static TLObject refused(int account, TLObject request, TLRPC.TL_error error) {
        if (!is(account)) {
            return null;
        }
        if (request instanceof TLMethod_messages_getSavedReactionTags) {
            return new TLGen_messages_SavedReactionTags_savedReactionTagsNotModified();
        }
        TLObject kept = AstraLocalBusiness.refused(account, request);
        return kept != null ? kept : AstraLocalContent.refused(account, request, error);
    }

    // Messages.

    /** Puts what the message was sent as over the server's copy, as long as its text is the one sent. */
    public static void restore(int account, TLRPC.Message message) {
        if (message == null || message.id <= 0 || !is(account)) {
            return;
        }
        AstraLocalContent.restore(account, message);
        if (message.reactions != null || AstraLocalStore.contains(reactionsKey(account, message))) {
            message.reactions = withReactions(account, message, message.reactions);
        }
    }

    // Reactions.

    private static String reactionsKey(int account, TLRPC.Message message) {
        return self(account) + "_r" + (message.peer_id == null ? 0 : message.peer_id.channel_id) + "_" + message.id;
    }

    private static String text(TLRPC.Reaction reaction) {
        return reaction instanceof TLRPC.TL_reactionCustomEmoji ? "" + ((TLRPC.TL_reactionCustomEmoji) reaction).document_id : reaction instanceof TLRPC.TL_reactionEmoji ? ((TLRPC.TL_reactionEmoji) reaction).emoticon : "";
    }

    /** The server takes one ordinary reaction: the last. The others stay here. */
    private static void keepReactions(int account, TLMethod_messages_sendReaction request) {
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
            AstraLocalStore.put(key, null);
            return;
        }
        AstraLocalStore.put(key, TextUtils.join(" ", kept));
        request.reaction = new ArrayList<>();
        if (ordinary != null) {
            request.reaction.add(ordinary);
        } else {
            request.flags &= ~1;
        }
    }

    private static TLRPC.Reaction reaction(String text) {
        if (text.matches("-?\\d{5,}")) {
            TLRPC.TL_reactionCustomEmoji custom = new TLRPC.TL_reactionCustomEmoji();
            custom.document_id = Long.parseLong(text);
            return custom;
        }
        TLRPC.TL_reactionEmoji emoji = new TLRPC.TL_reactionEmoji();
        emoji.emoticon = text;
        return emoji;
    }

    // Tags of Saved Messages: the server takes none, so all of a message's tags are kept here.

    private static boolean isSelf(int account, TLGen_InputPeer peer) {
        return peer instanceof TLGen_InputPeer_inputPeerSelf || peer != null && peer.user_id != 0 && peer.user_id == self(account);
    }

    private static TLObject keepTags(int account, TLMethod_messages_sendReaction request) {
        String key = self(account) + "_r0_" + request.msg_id;
        ArrayList<String> tags = new ArrayList<>();
        for (TLRPC.Reaction each : request.reaction) {
            if (!text(each).isEmpty()) {
                tags.add(text(each));
            }
        }
        if (tags.isEmpty()) {
            if (!AstraLocalStore.contains(key)) {
                return null;
            }
            AstraLocalStore.put(key, null);
            // The server may have a tag from when the account had real Premium.
            TLMethod_messages_sendReaction clear = new TLMethod_messages_sendReaction();
            clear.peer = request.peer;
            clear.msg_id = request.msg_id;
            ConnectionsManager.getInstance(account).sendRequest(clear, (response, error) -> {
            });
        } else {
            AstraLocalStore.put(key, TextUtils.join(" ", tags));
        }
        TLGen_Update_updateMessageReactions update = new TLGen_Update_updateMessageReactions();
        update.peer = new TLGen_Peer_peerUser();
        update.peer.user_id = self(account);
        update.msg_id = request.msg_id;
        update.reactions = tags(TextUtils.join(" ", tags), null);
        TLGen_Updates_updates updates = updates(account);
        updates.updates.add(update);
        return updates;
    }

    private static TLGen_MessageReactions tags(String kept, TLGen_MessageReactions shown) {
        TLGen_MessageReactions result = new TLGen_MessageReactions_messageReactions();
        result.reactions_as_tags = true;
        for (String each : kept.split(" ")) {
            if (each.isEmpty()) {
                continue;
            }
            TLRPC.TL_reactionCount count = new TLRPC.TL_reactionCount();
            count.reaction = reaction(each);
            count.chosen = true;
            count.chosen_order = result.results.size();
            count.flags |= 1;
            count.count = 1;
            if (shown != null) {
                for (TLRPC.ReactionCount old : shown.results) {
                    if (ReactionsLayoutInBubble.equalsTLReaction(old.reaction, count.reaction)) {
                        count.lastDrawnPosition = old.lastDrawnPosition;
                    }
                }
            }
            result.results.add(count);
        }
        return result;
    }

    private static void searchTag(int account, TLMethod_messages_search request, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        long topic = request.saved_peer_id == null ? 0 : isSelf(account, request.saved_peer_id) ? self(account) : DialogObject.getPeerDialogId(request.saved_peer_id);
        MessagesStorage.getInstance(account).searchSavedByTag(request.saved_reaction.get(0), topic, request.q, 1000, 0, (messages, users, chats, emoji) -> {
            TLGen_messages_Messages_messagesSlice result = new TLGen_messages_Messages_messagesSlice();
            result.count = messages.size();
            result.users = users;
            result.chats = chats;
            for (MessageObject each : messages) {
                if ((request.offset_id == 0 || each.getId() < request.offset_id) && result.messages.size() < request.limit) {
                    result.messages.add(each.messageOwner);
                }
            }
            AstraGhost.answer(onComplete, onCompleteTimestamp, result, null);
        }, false);
    }

    public static TLGen_MessageReactions withReactions(int account, TLRPC.Message message, TLGen_MessageReactions reactions) {
        String kept = message == null || !is(account) ? null : AstraLocalStore.get(reactionsKey(account, message));
        if (kept == null) {
            return reactions;
        }
        if (MessageObject.getDialogId(message) == self(account)) {
            message.flags |= 1048576;
            return tags(kept, reactions);
        }
        if (reactions == null) {
            reactions = new TLGen_MessageReactions_messageReactions();
            reactions.can_see_list = message.dialog_id > 0;
            message.flags |= 1048576;
        }
        if (reactions.astraServer == null) {
            reactions = AstraOwnReactions.local(reactions);
        }
        for (String each : kept.split(" ")) {
            TLRPC.Reaction reaction = reaction(each);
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
        TLGen_UserFull full = MessagesController.getInstance(account).getUserFull(self(account));
        if (full == null) {
            return;
        }
        put(account, "hours", full.business_work_hours);
        put(account, "location", full.business_location);
        put(account, "intro", full.business_intro);
        put(account, "greeting", full.business_greeting_message);
        put(account, "away", full.business_away_message);
    }

    static TLGen_UserFull business(int account) {
        TLGen_UserFull full = new TLGen_UserFull_userFull();
        showBusiness(account, full);
        return full;
    }

    private static void showBusiness(int account, TLGen_UserFull full) {
        try {
            String hours = get(account, "hours"), location = get(account, "location"), intro = get(account, "intro"), greeting = get(account, "greeting"), away = get(account, "away");
            if (hours == null) {
                return;
            }
            full.flags2 &= ~(1 | 2 | 4 | 8 | 16);
            SerializedData data;
            full.business_work_hours = hours.isEmpty() ? null : TLGen_BusinessWorkHours.TLdeserialize(data = data(hours), data.readInt32(true), true);
            full.business_location = location == null || location.isEmpty() ? null : TLGen_BusinessLocation.TLdeserialize(data = data(location), data.readInt32(true), true);
            full.business_intro = intro == null || intro.isEmpty() ? null : TLGen_BusinessIntro.TLdeserialize(data = data(intro), data.readInt32(true), true);
            full.business_greeting_message = greeting == null || greeting.isEmpty() ? null : TLGen_BusinessGreetingMessage.TLdeserialize(data = data(greeting), data.readInt32(true), true);
            full.business_away_message = away == null || away.isEmpty() ? null : TLGen_BusinessAwayMessage.TLdeserialize(data = data(away), data.readInt32(true), true);
            full.flags2 |= (full.business_work_hours != null ? 1 : 0) | (full.business_location != null ? 2 : 0) | (full.business_greeting_message != null ? 4 : 0) | (full.business_away_message != null ? 8 : 0) | (full.business_intro != null ? 16 : 0);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
