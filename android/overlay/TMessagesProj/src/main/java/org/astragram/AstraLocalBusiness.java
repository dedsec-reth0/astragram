package org.astragram;

import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ContactsController;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.SerializedData;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_account;
import org.telegram.tgnet.TLEnumObject;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.TimeZone;

/**
 * Telegram Business with Local Premium: quick replies, chat links and boosts kept on this device, answered as the server
 * would answer; and the greeting and away messages, which the app sends itself while it runs.
 */
public class AstraLocalBusiness {
    /** Telegram counts an account's quick replies and their messages from 1. */
    private static final int FIRST_ID = 1000000;

    private static class Reply {
        TLGen_QuickReply reply;
        final ArrayList<TLRPC.Message> messages = new ArrayList<>();

        TLGen_QuickReply refresh() {
            reply.count = messages.size();
            reply.top_message = messages.isEmpty() ? 0 : messages.get(messages.size() - 1).id;
            return reply;
        }
    }

    private static ArrayList<Reply> load(int account) {
        ArrayList<Reply> result = new ArrayList<>();
        String saved = AstraLocalPremium.get(account, "replies");
        if (TextUtils.isEmpty(saved)) {
            return result;
        }
        SerializedData data = AstraLocalPremium.data(saved);
        int count = data.readInt32(true);
        for (int i = 0; i < count; i++) {
            Reply each = new Reply();
            each.reply = TLGen_QuickReply.TLdeserialize(data, data.readInt32(true), true);
            int messages = data.readInt32(true);
            for (int j = 0; j < messages; j++) {
                TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(true), true);
                // It is always written, but Telegram reads it back only for messages with files.
                String path = data.readString(false);
                message.attachPath = path == null ? "" : path.trim();
                each.messages.add(message);
            }
            result.add(each);
        }
        return result;
    }

    private static void save(int account, ArrayList<Reply> replies) {
        SerializedData data = new SerializedData();
        data.writeInt32(replies.size());
        for (Reply each : replies) {
            each.refresh().serializeToStream(data);
            data.writeInt32(each.messages.size());
            for (TLRPC.Message message : each.messages) {
                message.serializeToStream(data);
            }
        }
        ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit()
            .putString(AstraLocalPremium.self(account) + "_replies", android.util.Base64.encodeToString(data.toByteArray(), android.util.Base64.NO_WRAP)).apply();
    }

    private static int nextId(ArrayList<Reply> replies) {
        int id = FIRST_ID;
        for (Reply each : replies) {
            id = Math.max(id, each.reply.shortcut_id);
            for (TLRPC.Message message : each.messages) {
                id = Math.max(id, message.id);
            }
        }
        return id + 1;
    }

    private static Reply find(ArrayList<Reply> replies, int id, String name) {
        for (Reply each : replies) {
            if (name == null ? each.reply.shortcut_id == id : name.equals(each.reply.shortcut)) {
                return each;
            }
        }
        return null;
    }

    private static TLGen_Updates_updates updates(int account, TLGen_Update... list) {
        TLGen_Updates_updates updates = new TLGen_Updates_updates();
        updates.date = ConnectionsManager.getInstance(account).getCurrentTime();
        for (TLGen_Update each : list) {
            updates.updates.add(each);
        }
        return updates;
    }

    static TLObject answer(int account, TLObject object) {
        if (object instanceof TLMethod_messages_getQuickReplies) {
            // The server may have some too: `received` puts the ones of this device after them.
            ((TLMethod_messages_getQuickReplies) object).hash = 0;
            int state = ConnectionsManager.getInstance(account).getConnectionState();
            return !AstraStudio.isStudio(account) && (state == ConnectionsManager.ConnectionStateConnected || state == ConnectionsManager.ConnectionStateUpdating) ? null : withReplies(account, new TLGen_messages_QuickReplies_quickReplies());
        }
        if (object instanceof TLMethod_messages_getQuickReplyMessages) {
            if (((TLMethod_messages_getQuickReplyMessages) object).shortcut_id < FIRST_ID) {
                return null;
            }
            TLGen_messages_Messages_messages result = new TLGen_messages_Messages_messages();
            Reply reply = find(load(account), ((TLMethod_messages_getQuickReplyMessages) object).shortcut_id, null);
            ArrayList<Integer> ids = ((TLMethod_messages_getQuickReplyMessages) object).id;
            if (reply != null) {
                for (TLRPC.Message each : reply.messages) {
                    if (ids.isEmpty() || ids.contains(each.id)) {
                        result.messages.add(each);
                    }
                }
            }
            return result;
        }
        if (object instanceof TLMethod_messages_checkQuickReplyShortcut) {
            return find(load(account), 0, ((TLMethod_messages_checkQuickReplyShortcut) object).shortcut) == null ? null : new TLEnumObject<>(TLGen_Bool.boolFalse);
        }
        if (object instanceof TLMethod_messages_reorderQuickReplies) {
            ArrayList<Reply> replies = load(account);
            ArrayList<Integer> order = ((TLMethod_messages_reorderQuickReplies) object).order;
            java.util.Collections.sort(replies, (a, b) -> Integer.compare(order.indexOf(a.reply.shortcut_id), order.indexOf(b.reply.shortcut_id)));
            save(account, replies);
            order.removeIf(id -> id >= FIRST_ID);
            return order.isEmpty() ? new TLEnumObject<>(TLGen_Bool.boolTrue) : null;
        }
        if (object instanceof TLMethod_messages_editQuickReplyShortcut && ((TLMethod_messages_editQuickReplyShortcut) object).shortcut_id >= FIRST_ID) {
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, ((TLMethod_messages_editQuickReplyShortcut) object).shortcut_id, null);
            if (reply != null) {
                reply.reply.shortcut = ((TLMethod_messages_editQuickReplyShortcut) object).shortcut;
                save(account, replies);
            }
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (object instanceof TLMethod_messages_deleteQuickReplyShortcut && ((TLMethod_messages_deleteQuickReplyShortcut) object).shortcut_id >= FIRST_ID) {
            ArrayList<Reply> replies = load(account);
            replies.remove(find(replies, ((TLMethod_messages_deleteQuickReplyShortcut) object).shortcut_id, null));
            save(account, replies);
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (object instanceof TLMethod_messages_deleteQuickReplyMessages && ((TLMethod_messages_deleteQuickReplyMessages) object).shortcut_id >= FIRST_ID) {
            TLMethod_messages_deleteQuickReplyMessages request = (TLMethod_messages_deleteQuickReplyMessages) object;
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, request.shortcut_id, null);
            if (reply != null) {
                reply.messages.removeIf(message -> request.id.contains(message.id));
                if (reply.messages.isEmpty()) {
                    replies.remove(reply);
                }
                save(account, replies);
            }
            TLGen_Update_updateDeleteQuickReplyMessages update = new TLGen_Update_updateDeleteQuickReplyMessages();
            update.shortcut_id = request.shortcut_id;
            update.messages = request.id;
            return updates(account, update);
        }
        if (object instanceof TLRPC.TL_messages_sendMessage && isKept(((TLRPC.TL_messages_sendMessage) object).quick_reply_shortcut)) {
            TLRPC.TL_messages_sendMessage request = (TLRPC.TL_messages_sendMessage) object;
            ArrayList<TLRPC.TL_message> messages = new ArrayList<>();
            messages.add(message(account, request.message, request.entities, null, request.invert_media, request.random_id));
            return add(account, request.quick_reply_shortcut, messages);
        }
        if (object instanceof TLMethod_messages_editMessage && ((TLMethod_messages_editMessage) object).quick_reply_shortcut_id >= FIRST_ID && !isMedia(((TLMethod_messages_editMessage) object).media)) {
            return edit(account, (TLMethod_messages_editMessage) object, null);
        }
        if (object instanceof TLMethod_messages_sendQuickReplyMessages && ((TLMethod_messages_sendQuickReplyMessages) object).shortcut_id >= FIRST_ID) {
            TLMethod_messages_sendQuickReplyMessages request = (TLMethod_messages_sendQuickReplyMessages) object;
            long dialog = request.peer instanceof TLGen_InputPeer_inputPeerSelf ? AstraLocalPremium.self(account) : DialogObject.getPeerDialogId(request.peer);
            AndroidUtilities.runOnUIThread(() -> send(account, dialog, request.shortcut_id));
            return updates(account);
        }
        TLObject bot = bot(account, object);
        return bot != null ? bot : links(account, object);
    }

    private static TLGen_messages_QuickReplies_quickReplies withReplies(int account, TLGen_messages_QuickReplies_quickReplies result) {
        for (Reply each : load(account)) {
            result.quick_replies.add(each.refresh());
            result.messages.addAll(each.messages);
        }
        return result;
    }

    /** A shortcut the server has takes its messages there. */
    private static boolean isKept(TLGen_InputQuickReplyShortcut shortcut) {
        return shortcut instanceof TLGen_InputQuickReplyShortcut_inputQuickReplyShortcut || shortcut instanceof TLGen_InputQuickReplyShortcut_inputQuickReplyShortcutId && ((TLGen_InputQuickReplyShortcut_inputQuickReplyShortcutId) shortcut).shortcut_id >= FIRST_ID;
    }

    private static synchronized TLObject edit(int account, TLMethod_messages_editMessage request, TLRPC.MessageMedia media) {
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, request.quick_reply_shortcut_id, null);
            if (reply != null) {
                for (TLRPC.Message each : reply.messages) {
                    if (each.id == request.id && (request.message != null || media != null)) {
                        if (request.message != null) {
                            each.message = request.message;
                            each.entities = request.entities;
                        }
                        if (media != null) {
                            each.media = media;
                        }
                        each.edit_date = ConnectionsManager.getInstance(account).getCurrentTime();
                        each.flags |= 32768 | 128;
                        save(account, replies);
                        TLGen_Update_updateQuickReplyMessage update = new TLGen_Update_updateQuickReplyMessage();
                        update.message = each;
                        return updates(account, update);
                    }
                }
            }
            return updates(account);
    }

    private static TLRPC.TL_message message(int account, String text, ArrayList<TLRPC.MessageEntity> entities, TLRPC.MessageMedia media, boolean inverted, long random) {
        TLRPC.TL_message message = new TLRPC.TL_message();
        long self = AstraLocalPremium.self(account);
        message.out = true;
        message.message = text == null ? "" : text;
        message.entities = entities == null ? new ArrayList<>() : entities;
        message.date = ConnectionsManager.getInstance(account).getCurrentTime();
        message.from_id = new TLGen_Peer_peerUser();
        message.from_id.user_id = self;
        message.peer_id = new TLGen_Peer_peerUser();
        message.peer_id.user_id = self;
        message.dialog_id = self;
        message.media = media == null ? new TLRPC.TL_messageMediaEmpty() : media;
        message.invert_media = inverted;
        message.random_id = random;
        message.flags = 2 | 128 | 256 | 512 | 1073741824;
        return message;
    }

    private static synchronized TLObject add(int account, TLGen_InputQuickReplyShortcut shortcut, ArrayList<TLRPC.TL_message> messages) {
        ArrayList<Reply> replies = load(account);
        String name = shortcut instanceof TLGen_InputQuickReplyShortcut_inputQuickReplyShortcut ? ((TLGen_InputQuickReplyShortcut_inputQuickReplyShortcut) shortcut).shortcut : null;
        Reply reply = find(replies, name != null ? 0 : ((TLGen_InputQuickReplyShortcut_inputQuickReplyShortcutId) shortcut).shortcut_id, name);
        boolean isNew = reply == null;
        int id = nextId(replies);
        if (isNew) {
            reply = new Reply();
            reply.reply = new TLGen_QuickReply();
            reply.reply.shortcut = name == null ? "reply" : name;
            reply.reply.shortcut_id = id++;
            replies.add(reply);
        }
        TLGen_Updates_updates result = updates(account);
        ArrayList<TLGen_Update> added = new ArrayList<>();
        long group = messages.size() > 1 ? Utilities.random.nextLong() : 0;
        for (TLRPC.TL_message message : messages) {
            message.id = id++;
            message.quick_reply_shortcut_id = reply.reply.shortcut_id;
            if (group != 0) {
                message.grouped_id = group;
                message.flags |= 131072;
            }
            reply.messages.add(message);
            TLGen_Update_updateMessageID number = new TLGen_Update_updateMessageID();
            number.id = message.id;
            number.random_id = message.random_id;
            result.updates.add(number);
            TLGen_Update_updateQuickReplyMessage update = new TLGen_Update_updateQuickReplyMessage();
            update.message = message;
            added.add(update);
        }
        save(account, replies);
        if (isNew) {
            TLGen_Update_updateNewQuickReply fresh = new TLGen_Update_updateNewQuickReply();
            fresh.quick_reply = reply.refresh();
            result.updates.add(fresh);
        }
        result.updates.addAll(added);
        return result;
    }

    // Quick replies with files: the server keeps the file, this device the message.

    private static boolean isMedia(TLRPC.InputMedia media) {
        return media instanceof TLRPC.TL_inputMediaUploadedPhoto || media instanceof TLRPC.TL_inputMediaUploadedDocument || media instanceof TLRPC.TL_inputMediaPhoto || media instanceof TLRPC.TL_inputMediaDocument
            || media instanceof TLRPC.TL_inputMediaWebPage || media instanceof TLRPC.TL_inputMediaGeoPoint || media instanceof TLRPC.TL_inputMediaVenue || media instanceof TLRPC.TL_inputMediaContact;
    }

    /** Takes messages with files sent to a quick reply of this device; its answer comes when the files are uploaded. */
    static boolean intercept(int account, TLObject object, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        ArrayList<TLRPC.InputMedia> media = new ArrayList<>();
        if (object instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
            if (!isKept(request.quick_reply_shortcut) || !isMedia(request.media)) {
                return false;
            }
            media.add(request.media);
        } else if (object instanceof TLMethod_messages_sendMultiMedia) {
            TLMethod_messages_sendMultiMedia request = (TLMethod_messages_sendMultiMedia) object;
            if (!isKept(request.quick_reply_shortcut)) {
                return false;
            }
            for (TLGen_InputSingleMedia each : request.multi_media) {
                if (!isMedia(each.media)) {
                    return false;
                }
                media.add(each.media);
            }
        } else if (object instanceof TLMethod_messages_editMessage) {
            TLMethod_messages_editMessage request = (TLMethod_messages_editMessage) object;
            if (request.quick_reply_shortcut_id < FIRST_ID || !isMedia(request.media)) {
                return false;
            }
            media.add(request.media);
        } else {
            return false;
        }
        upload(account, media, new ArrayList<>(), (files, error) -> {
            TLObject answer = null;
            TLRPC.TL_error failure = error;
            try {
                if (error == null) {
                    answer = keep(account, object, files);
                }
            } catch (Throwable e) {
                FileLog.e(e);
                failure = new TLRPC.TL_error();
                failure.code = 500;
                failure.text = "INTERNAL";
            }
            AstraGhost.answer(onComplete, onCompleteTimestamp, answer, failure);
        });
        return true;
    }

    private static TLObject keep(int account, TLObject object, ArrayList<TLRPC.MessageMedia> files) {
        if (object instanceof TLMethod_messages_editMessage) {
            return edit(account, (TLMethod_messages_editMessage) object, files.get(0));
        }
        ArrayList<TLRPC.TL_message> messages = new ArrayList<>();
        if (object instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
            messages.add(message(account, request.message, request.entities, files.get(0), request.invert_media, request.random_id));
            return add(account, request.quick_reply_shortcut, messages);
        }
        TLMethod_messages_sendMultiMedia request = (TLMethod_messages_sendMultiMedia) object;
        for (int i = 0; i < files.size(); i++) {
            TLGen_InputSingleMedia each = request.multi_media.get(i);
            messages.add(message(account, each.message, each.entities, files.get(i), request.invert_media, each.random_id));
        }
        return add(account, request.quick_reply_shortcut, messages);
    }

    private interface Uploaded {
        void run(ArrayList<TLRPC.MessageMedia> files, TLRPC.TL_error error);
    }

    /** What the server makes of the files, one after another. */
    private static void upload(int account, ArrayList<TLRPC.InputMedia> media, ArrayList<TLRPC.MessageMedia> files, Uploaded done) {
        if (files.size() == media.size()) {
            done.run(files, null);
            return;
        }
        TLRPC.InputMedia next = media.get(files.size());
        if (next instanceof TLRPC.TL_inputMediaWebPage) {
            files.add(new TLRPC.TL_messageMediaEmpty()); // the link is in the text
            upload(account, media, files, done);
            return;
        }
        TLRPC.MessageMedia place = null;
        if (next instanceof TLRPC.TL_inputMediaGeoPoint) {
            place = new TLRPC.TL_messageMediaGeo();
        } else if (next instanceof TLRPC.TL_inputMediaVenue) {
            place = new TLRPC.TL_messageMediaVenue();
            place.title = next.title == null ? "" : next.title;
            place.address = next.address == null ? "" : next.address;
            place.provider = next.provider == null ? "" : next.provider;
            place.venue_id = next.venue_id == null ? "" : next.venue_id;
            place.venue_type = next.venue_type == null ? "" : next.venue_type;
        } else if (next instanceof TLRPC.TL_inputMediaContact) {
            TLRPC.TL_messageMediaContact contact = new TLRPC.TL_messageMediaContact();
            contact.phone_number = next.phone_number == null ? "" : next.phone_number;
            contact.first_name = next.first_name == null ? "" : next.first_name;
            contact.last_name = next.last_name == null ? "" : next.last_name;
            contact.vcard = next.vcard == null ? "" : next.vcard;
            files.add(contact);
            upload(account, media, files, done);
            return;
        }
        if (place != null) {
            place.geo = new TLGen_GeoPoint_geoPoint();
            place.geo.lat = next.geo_point.lat;
            place.geo._long = next.geo_point._long;
            files.add(place);
            upload(account, media, files, done);
            return;
        }
        TLMethod_messages_uploadMedia request = new TLMethod_messages_uploadMedia();
        request.peer = new TLGen_InputPeer_inputPeerSelf();
        request.media = next;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            boolean isFile = response instanceof TLRPC.TL_messageMediaPhoto || response instanceof TLRPC.TL_messageMediaDocument;
            if (!isFile) {
                TLRPC.TL_error failure = error;
                if (failure == null) {
                    failure = new TLRPC.TL_error();
                    failure.code = 400;
                    failure.text = "MEDIA_INVALID";
                }
                done.run(null, failure);
                return;
            }
            files.add((TLRPC.MessageMedia) response);
            upload(account, media, files, done);
        });
    }

    /** The messages of a quick reply as new ones: the server cannot send what it does not have. */
    static boolean send(int account, long dialog, int shortcut) {
        Reply reply = find(load(account), shortcut, null);
        if (reply == null || reply.messages.isEmpty()) {
            return false;
        }
        for (TLRPC.Message each : reply.messages) {
            if (each.media != null && !(each.media instanceof TLRPC.TL_messageMediaEmpty) && !(each.media instanceof TLRPC.TL_messageMediaWebPage)) {
                ArrayList<MessageObject> messages = new ArrayList<>();
                for (TLRPC.Message message : reply.messages) {
                    messages.add(new MessageObject(account, message, false, true));
                }
                AstraCopy.send(account, messages, dialog);
                return true;
            }
        }
        for (TLRPC.Message each : reply.messages) {
            SendMessagesHelper.getInstance(account).sendMessage(SendMessagesHelper.SendMessageParams.of(each.message, dialog, null, null, null, true, new ArrayList<>(each.entities), null, null, true, 0, 0, null, false));
        }
        return true;
    }

    // The chat bot: kept as it was set, the server connects it only for real Premium.

    private static TLGen_ConnectedBot keptBot(int account) {
        String saved = AstraLocalPremium.get(account, "bot");
        if (TextUtils.isEmpty(saved)) {
            return null;
        }
        SerializedData data = AstraLocalPremium.data(saved);
        return TLGen_ConnectedBot.TLdeserialize(data, data.readInt32(false), false);
    }

    private static ArrayList<Long> ids(int account, ArrayList<TLGen_InputUser> users) {
        ArrayList<Long> result = new ArrayList<>();
        for (TLGen_InputUser each : users) {
            result.add(each instanceof TLGen_InputUser_inputUserSelf ? AstraLocalPremium.self(account) : each.user_id);
        }
        return result;
    }

    private static TLObject bot(int account, TLObject object) {
        if (object instanceof TLMethod_account_getConnectedBots) {
            if (AstraLocalPremium.get(account, "bot") == null) {
                return null;
            }
            TLGen_account_ConnectedBots result = new TLGen_account_ConnectedBots();
            TLGen_ConnectedBot bot = keptBot(account);
            if (bot != null) {
                result.connected_bots.add(bot);
                TLGen_User user = MessagesController.getInstance(account).getUser(bot.bot_id);
                if (user == null) {
                    user = MessagesStorage.getInstance(account).getUserSync(bot.bot_id);
                }
                if (user != null) {
                    result.users.add(user);
                }
            }
            return result;
        }
        if (!(object instanceof TLMethod_account_updateConnectedBot)) {
            return null;
        }
        TLMethod_account_updateConnectedBot request = (TLMethod_account_updateConnectedBot) object;
        TLGen_ConnectedBot current = keptBot(account);
        if (request.bot == null) {
            return null;
        }
        if (request.deleted) {
            if (current == null && AstraLocalPremium.get(account, "bot") == null) {
                return null; // connected on the server, with real Premium at the time
            }
            if (current == null || current.bot_id == request.bot.user_id) {
                AstraLocalPremium.put(account, "bot", null);
            }
            return updates(account);
        }
        TLGen_ConnectedBot bot = new TLGen_ConnectedBot();
        bot.bot_id = request.bot.user_id;
        bot.rights = request.rights != null ? request.rights : current != null && current.bot_id == bot.bot_id ? current.rights : new TL_account.TL_businessBotRights();
        bot.recipients = new TLGen_BusinessBotRecipients();
        TLGen_InputBusinessBotRecipients chosen = request.recipients;
        if (chosen != null) {
            bot.recipients.existing_chats = chosen.existing_chats;
            bot.recipients.new_chats = chosen.new_chats;
            bot.recipients.contacts = chosen.contacts;
            bot.recipients.non_contacts = chosen.non_contacts;
            bot.recipients.exclude_selected = chosen.exclude_selected;
            bot.recipients.users = ids(account, chosen.users);
            bot.recipients.exclude_users = ids(account, chosen.exclude_users);
            bot.recipients.flags = (chosen.users.isEmpty() ? 0 : 16) | (chosen.exclude_users.isEmpty() ? 0 : 64);
        }
        AstraLocalPremium.put(account, "bot", bot);
        return updates(account);
    }

    // Chat links: a username's link with a text does the same as Telegram's own and works for everyone.

    private static final String MARK = "&astra=";

    private static ArrayList<TLGen_BusinessChatLink> loadLinks(int account) {
        String saved = AstraLocalPremium.get(account, "links");
        ArrayList<TLGen_BusinessChatLink> result = new ArrayList<>();
        if (!TextUtils.isEmpty(saved)) {
            for (String each : saved.split(" ")) {
                SerializedData data = AstraLocalPremium.data(each);
                result.add(TLGen_BusinessChatLink.TLdeserialize(data, data.readInt32(true), true));
            }
        }
        return result;
    }

    private static void saveLinks(int account, ArrayList<TLGen_BusinessChatLink> links) {
        ArrayList<String> parts = new ArrayList<>();
        for (TLGen_BusinessChatLink each : links) {
            parts.add(AstraLocalPremium.bytes(each));
        }
        ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit().putString(AstraLocalPremium.self(account) + "_links", TextUtils.join(" ", parts)).apply();
    }

    private static boolean isSame(TLGen_BusinessChatLink link, String slug) {
        return slug != null && slug.contains(MARK) && link.link.endsWith(slug.substring(slug.indexOf(MARK)));
    }

    private static boolean isKept(int account, String slug) {
        for (TLGen_BusinessChatLink each : loadLinks(account)) {
            if (isSame(each, slug)) {
                return true;
            }
        }
        return false;
    }

    private static TLObject links(int account, TLObject object) {
        boolean creates = object instanceof TLMethod_account_createBusinessChatLink;
        if (creates || object instanceof TLMethod_account_editBusinessChatLink) {
            if (!creates && !isKept(account, ((TLMethod_account_editBusinessChatLink) object).slug)) {
                return null;
            }
            TLGen_InputBusinessChatLink input = creates ? ((TLMethod_account_createBusinessChatLink) object).link : ((TLMethod_account_editBusinessChatLink) object).link;
            String username = UserObject.getPublicUsername(UserConfig.getInstance(account).getCurrentUser());
            if (username == null) {
                AndroidUtilities.runOnUIThread(() -> {
                    org.telegram.ui.ActionBar.BaseFragment last = org.telegram.ui.LaunchActivity.getSafeLastFragment();
                    if (last != null) {
                        AstraUI.message(last.getContext(), null, AstraStrings.t("Чтобы создать ссылку, выберите имя пользователя в настройках.", "Choose a username in Settings to create a link."));
                    }
                });
                TLRPC.TL_error error = new TLRPC.TL_error();
                error.code = 400;
                error.text = "USERNAME_REQUIRED";
                return error;
            }
            ArrayList<TLGen_BusinessChatLink> links = loadLinks(account);
            TLGen_BusinessChatLink link = null;
            String id = "" + System.currentTimeMillis();
            if (!creates) {
                String slug = ((TLMethod_account_editBusinessChatLink) object).slug;
                for (TLGen_BusinessChatLink each : links) {
                    if (isSame(each, slug)) {
                        link = each;
                        id = each.link.substring(each.link.indexOf(MARK) + MARK.length());
                    }
                }
            }
            if (link == null) {
                link = new TLGen_BusinessChatLink();
                links.add(link);
            }
            link.message = input.message;
            link.entities = input.entities;
            link.title = input.title;
            link.flags = (input.entities.isEmpty() ? 0 : 1) | (TextUtils.isEmpty(input.title) ? 0 : 2);
            link.link = "https://t.me/" + username + "?text=" + android.net.Uri.encode(input.message == null ? "" : input.message) + MARK + id;
            saveLinks(account, links);
            return link;
        }
        if (object instanceof TLMethod_account_deleteBusinessChatLink) {
            String slug = ((TLMethod_account_deleteBusinessChatLink) object).slug;
            if (!isKept(account, slug)) {
                return null;
            }
            ArrayList<TLGen_BusinessChatLink> links = loadLinks(account);
            links.removeIf(each -> isSame(each, slug));
            saveLinks(account, links);
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        return null;
    }

    // Boosts: the four that come with Premium.

    private static class Boosts {
        final long[] dialogs = new long[4];
        final int[] dates = new int[4];

        Boosts(int account) {
            String saved = AstraLocalPremium.get(account, "boosts");
            if (!TextUtils.isEmpty(saved)) {
                String[] parts = saved.split(" ");
                for (int i = 0; i < 4 && i < parts.length; i++) {
                    String[] pair = parts[i].split(":");
                    dialogs[i] = Long.parseLong(pair[0]);
                    dates[i] = pair.length > 1 ? Integer.parseInt(pair[1]) : 0;
                }
            }
        }

        void save(int account) {
            ArrayList<String> parts = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                parts.add(dialogs[i] + ":" + dates[i]);
            }
            ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit().putString(AstraLocalPremium.self(account) + "_boosts", TextUtils.join(" ", parts)).apply();
        }
    }

    /** The server's own slots with the ones of this device after them. */
    private static TLGen_premium_MyBoosts withBoosts(int account, TLGen_premium_MyBoosts result) {
        Boosts boosts = new Boosts(account);
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        for (int i = 0; i < 4; i++) {
            TLGen_MyBoost boost = new TLGen_MyBoost();
            boost.slot = FIRST_ID + i;
            boost.date = boosts.dates[i] != 0 ? boosts.dates[i] : now;
            boost.expires = now + 30 * 86400;
            if (boosts.dialogs[i] != 0) {
                boost.peer = MessagesController.getInstance(account).getPeer(boosts.dialogs[i]);
                boost.flags |= 1;
                if (boosts.dates[i] + 86400 > now) {
                    boost.cooldown_until_date = boosts.dates[i] + 86400;
                    boost.flags |= 2;
                }
                TLGen_Chat chat = MessagesController.getInstance(account).getChat(-boosts.dialogs[i]);
                if (chat != null && !result.chats.contains(chat)) {
                    result.chats.add(chat);
                }
            }
            result.my_boosts.add(boost);
        }
        return result;
    }

    static TLObject boosts(int account, TLObject object) {
        if (!(object instanceof TLMethod_premium_applyBoost)) {
            return null;
        }
        TLMethod_premium_applyBoost request = (TLMethod_premium_applyBoost) object;
        Boosts boosts = new Boosts(account);
        ArrayList<Integer> own = new ArrayList<>();
        for (int slot : request.slots) {
            if (slot >= FIRST_ID && slot < FIRST_ID + 4) {
                own.add(slot - FIRST_ID);
            }
        }
        if (request.slots.isEmpty()) {
            for (int i = 0; i < 4 && own.isEmpty(); i++) {
                if (boosts.dialogs[i] == 0) {
                    own.add(i);
                }
            }
        } else if (own.isEmpty()) {
            return null;
        }
        for (int i : own) {
            boosts.dialogs[i] = DialogObject.getPeerDialogId(request.peer);
            boosts.dates[i] = ConnectionsManager.getInstance(account).getCurrentTime();
        }
        boosts.save(account);
        request.slots.removeIf(slot -> slot >= FIRST_ID);
        return request.slots.isEmpty() ? withBoosts(account, new TLGen_premium_MyBoosts()) : null;
    }

    static void received(int account, TLObject request, TLObject response) {
        if (response instanceof TLGen_premium_MyBoosts) {
            withBoosts(account, (TLGen_premium_MyBoosts) response);
        } else if (request instanceof TLMethod_messages_getQuickReplies && response instanceof TLGen_messages_QuickReplies_quickReplies) {
            withReplies(account, (TLGen_messages_QuickReplies_quickReplies) response);
        } else if (request instanceof TLMethod_account_getBusinessChatLinks && response instanceof TLGen_account_BusinessChatLinks) {
            ((TLGen_account_BusinessChatLinks) response).links.addAll(loadLinks(account));
        }
        if (!(request instanceof TLMethod_premium_getBoostsStatus) || !(response instanceof TLGen_premium_BoostsStatus)) {
            return;
        }
        TLGen_premium_BoostsStatus status = (TLGen_premium_BoostsStatus) response;
        long dialog = DialogObject.getPeerDialogId(((TLMethod_premium_getBoostsStatus) request).peer);
        Boosts boosts = new Boosts(account);
        for (int i = 0; i < 4; i++) {
            if (boosts.dialogs[i] != 0 && boosts.dialogs[i] == dialog) {
                status.boosts++;
                status.my_boost = true;
                status.my_boost_slots.add(FIRST_ID + i);
            }
        }
        // How far the level after the next one is only the server knows: taken to be as far as the next one.
        while (status.my_boost && status.next_level_boosts > 0 && status.boosts >= status.next_level_boosts) {
            int step = Math.max(1, status.next_level_boosts - status.current_level_boosts);
            status.level++;
            status.current_level_boosts = status.next_level_boosts;
            status.next_level_boosts += step;
        }
    }

    /** What this device has, where the server refuses to say what it has. */
    static TLObject refused(int account, TLObject request) {
        if (request instanceof TLMethod_messages_getQuickReplies) {
            return withReplies(account, new TLGen_messages_QuickReplies_quickReplies());
        }
        if (request instanceof TLMethod_messages_checkQuickReplyShortcut) {
            return new TLEnumObject<>(TLGen_Bool.boolTrue);
        }
        if (request instanceof TLMethod_account_getBusinessChatLinks) {
            TLGen_account_BusinessChatLinks result = new TLGen_account_BusinessChatLinks();
            result.links = loadLinks(account);
            return result;
        }
        if (request instanceof TLMethod_premium_getMyBoosts) {
            return withBoosts(account, new TLGen_premium_MyBoosts());
        }
        return null;
    }

    // The greeting and away messages.

    private static final int AWAY_PAUSE = 12 * 3600;

    static void start() {
        for (int i = 0; i < UserConfig.MAX_ACCOUNT_COUNT; i++) {
            int account = i;
            NotificationCenter.getInstance(account).addObserver((id, which, args) -> {
                if (AstraLocalPremium.is(account) && args.length > 2 && args[1] instanceof ArrayList && !(Boolean) args[2]) {
                    @SuppressWarnings("unchecked") ArrayList<MessageObject> messages = (ArrayList<MessageObject>) args[1];
                    if (!messages.isEmpty() && (Long) args[0] > 0) {
                        answer(account, (Long) args[0], messages.get(0));
                    }
                }
            }, NotificationCenter.didReceiveNewMessages);
        }
    }

    private static boolean includes(TLGen_BusinessRecipients recipients, long user, boolean contact, boolean fresh) {
        if (recipients == null) {
            return false;
        }
        boolean listed = recipients.users.contains(user) || (contact ? recipients.contacts : recipients.non_contacts) || (fresh ? recipients.new_chats : recipients.existing_chats);
        return recipients.exclude_selected != listed;
    }

    private static boolean isOpen(TLGen_BusinessWorkHours hours, int time) {
        TimeZone zone = TimeZone.getTimeZone(hours.timezone_id);
        Calendar calendar = Calendar.getInstance(zone);
        calendar.setTimeInMillis(time * 1000L);
        int minute = (calendar.get(Calendar.DAY_OF_WEEK) + 5) % 7 * 1440 + calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE);
        for (TLGen_BusinessWeeklyOpen each : hours.weekly_open) {
            // Sunday's night hours run on past the end of the week.
            if (minute >= each.start_minute && minute < each.end_minute || minute + 10080 >= each.start_minute && minute + 10080 < each.end_minute) {
                return true;
            }
        }
        return false;
    }

    private static boolean isAway(TLGen_BusinessAwayMessageSchedule schedule, TLGen_BusinessWorkHours hours, int time) {
        if (schedule instanceof TLGen_BusinessAwayMessageSchedule_businessAwayMessageScheduleOutsideWorkHours) {
            return hours != null && !isOpen(hours, time);
        }
        if (schedule instanceof TLGen_BusinessAwayMessageSchedule_businessAwayMessageScheduleCustom) {
            TLGen_BusinessAwayMessageSchedule_businessAwayMessageScheduleCustom custom = (TLGen_BusinessAwayMessageSchedule_businessAwayMessageScheduleCustom) schedule;
            return time >= custom.start_date && time < custom.end_date;
        }
        return schedule instanceof TLGen_BusinessAwayMessageSchedule_businessAwayMessageScheduleAlways;
    }

    private static String sentKey(int account, String kind, long user) {
        return AstraLocalPremium.self(account) + "_sent_" + kind + "_" + user;
    }

    private static int lastSent(int account, String kind, long user) {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).getInt(sentKey(account, kind, user), 0);
    }

    /** These are real messages to real people, so everything unsure means "do not send". */
    private static void answer(int account, long user, MessageObject message) {
        MessagesController controller = MessagesController.getInstance(account);
        TLGen_User person = controller.getUser(user);
        if (message.isOut() || message.messageOwner.action != null && !(message.messageOwner.action instanceof TLGen_MessageAction_messageActionEmpty) || message.getId() <= 0 || person == null || person.bot || person.support || person.deleted || user == 777000
            || user == AstraLocalPremium.self(account) || controller.blockePeers.indexOfKey(user) >= 0) {
            return;
        }
        TLGen_UserFull business = AstraLocalPremium.business(account);
        TLGen_BusinessGreetingMessage greeting = business.business_greeting_message;
        TLGen_BusinessAwayMessage away = business.business_away_message;
        if (greeting == null && away == null) {
            return;
        }
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        int date = message.messageOwner.date;
        // The server knows what was in the chat before; without its answer nothing is sent.
        TLMethod_messages_getHistory request = new TLMethod_messages_getHistory();
        request.peer = controller.getInputPeer(user);
        request.offset_id = 0;
        request.limit = 10;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (!(response instanceof TLGen_messages_Messages) || !AstraLocalPremium.is(account)) {
                return;
            }
            int previous = 0;
            for (TLRPC.Message each : ((TLGen_messages_Messages) response).messages) {
                if (each.id > message.getId() && each.out) {
                    return;
                }
                if (each.id < message.getId() && each.date < date - 2 && !(each.action instanceof TLGen_MessageAction_messageActionContactSignUp)) {
                    previous = Math.max(previous, each.date);
                }
            }
            boolean contact = ContactsController.getInstance(account).isContact(user);
            boolean fresh = previous == 0;
            if (greeting != null && greeting.shortcut_id >= FIRST_ID && now - date <= 86400 && includes(greeting.recipients, user, contact, fresh)) {
                int quiet = date - greeting.no_activity_days * 86400;
                if (previous < quiet && lastSent(account, "greeting", user) < quiet) {
                    sendAuto(account, "greeting", user, greeting.shortcut_id, now);
                }
            }
            if (away != null && away.shortcut_id >= FIRST_ID && now - date <= 600 && includes(away.recipients, user, contact, fresh) && !(away.offline_only && !ApplicationLoader.mainInterfacePaused)
                && now - lastSent(account, "away", user) >= AWAY_PAUSE && isAway(away.schedule, business.business_work_hours, now)) {
                sendAuto(account, "away", user, away.shortcut_id, now);
            }
        }));
    }

    private static void sendAuto(int account, String kind, long user, int shortcut, int now) {
        ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit().putInt(sentKey(account, kind, user), now).apply();
        send(account, user, shortcut);
    }
}
