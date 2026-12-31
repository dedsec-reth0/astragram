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
import org.telegram.tgnet.tl.TL_stories;
import org.telegram.tgnet.tl.TL_update;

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
        TLRPC.TL_quickReply reply;
        final ArrayList<TLRPC.Message> messages = new ArrayList<>();

        TLRPC.TL_quickReply refresh() {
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
            each.reply = TLRPC.TL_quickReply.TLdeserialize(data, data.readInt32(true), true);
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

    private static TLRPC.TL_updates updates(int account, TLRPC.Update... list) {
        TLRPC.TL_updates updates = new TLRPC.TL_updates();
        updates.date = ConnectionsManager.getInstance(account).getCurrentTime();
        for (TLRPC.Update each : list) {
            updates.updates.add(each);
        }
        return updates;
    }

    static TLObject answer(int account, TLObject object) {
        if (object instanceof TLRPC.TL_messages_getQuickReplies) {
            // The server may have some too: `received` puts the ones of this device after them.
            ((TLRPC.TL_messages_getQuickReplies) object).hash = 0;
            int state = ConnectionsManager.getInstance(account).getConnectionState();
            return !AstraStudio.isStudio(account) && (state == ConnectionsManager.ConnectionStateConnected || state == ConnectionsManager.ConnectionStateUpdating) ? null : withReplies(account, new TLRPC.TL_messages_quickReplies());
        }
        if (object instanceof TLRPC.TL_messages_getQuickReplyMessages) {
            if (((TLRPC.TL_messages_getQuickReplyMessages) object).shortcut_id < FIRST_ID) {
                return null;
            }
            TLRPC.TL_messages_messages result = new TLRPC.TL_messages_messages();
            Reply reply = find(load(account), ((TLRPC.TL_messages_getQuickReplyMessages) object).shortcut_id, null);
            ArrayList<Integer> ids = ((TLRPC.TL_messages_getQuickReplyMessages) object).id;
            if (reply != null) {
                for (TLRPC.Message each : reply.messages) {
                    if (ids.isEmpty() || ids.contains(each.id)) {
                        result.messages.add(each);
                    }
                }
            }
            return result;
        }
        if (object instanceof TLRPC.TL_messages_checkQuickReplyShortcut) {
            return find(load(account), 0, ((TLRPC.TL_messages_checkQuickReplyShortcut) object).shortcut) == null ? null : new TLRPC.TL_boolFalse();
        }
        if (object instanceof TLRPC.TL_messages_reorderQuickReplies) {
            ArrayList<Reply> replies = load(account);
            ArrayList<Integer> order = ((TLRPC.TL_messages_reorderQuickReplies) object).order;
            java.util.Collections.sort(replies, (a, b) -> Integer.compare(order.indexOf(a.reply.shortcut_id), order.indexOf(b.reply.shortcut_id)));
            save(account, replies);
            order.removeIf(id -> id >= FIRST_ID);
            return order.isEmpty() ? new TLRPC.TL_boolTrue() : null;
        }
        if (object instanceof TLRPC.TL_messages_editQuickReplyShortcut && ((TLRPC.TL_messages_editQuickReplyShortcut) object).shortcut_id >= FIRST_ID) {
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, ((TLRPC.TL_messages_editQuickReplyShortcut) object).shortcut_id, null);
            if (reply != null) {
                reply.reply.shortcut = ((TLRPC.TL_messages_editQuickReplyShortcut) object).shortcut;
                save(account, replies);
            }
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TLRPC.TL_messages_deleteQuickReplyShortcut && ((TLRPC.TL_messages_deleteQuickReplyShortcut) object).shortcut_id >= FIRST_ID) {
            ArrayList<Reply> replies = load(account);
            replies.remove(find(replies, ((TLRPC.TL_messages_deleteQuickReplyShortcut) object).shortcut_id, null));
            save(account, replies);
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TLRPC.TL_messages_deleteQuickReplyMessages && ((TLRPC.TL_messages_deleteQuickReplyMessages) object).shortcut_id >= FIRST_ID) {
            TLRPC.TL_messages_deleteQuickReplyMessages request = (TLRPC.TL_messages_deleteQuickReplyMessages) object;
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, request.shortcut_id, null);
            if (reply != null) {
                reply.messages.removeIf(message -> request.id.contains(message.id));
                if (reply.messages.isEmpty()) {
                    replies.remove(reply);
                }
                save(account, replies);
            }
            TL_update.TL_updateDeleteQuickReplyMessages update = new TL_update.TL_updateDeleteQuickReplyMessages();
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
        if (object instanceof TLRPC.TL_messages_editMessage && ((TLRPC.TL_messages_editMessage) object).quick_reply_shortcut_id >= FIRST_ID && !isMedia(((TLRPC.TL_messages_editMessage) object).media)) {
            return edit(account, (TLRPC.TL_messages_editMessage) object, null);
        }
        if (object instanceof TLRPC.TL_messages_sendQuickReplyMessages && ((TLRPC.TL_messages_sendQuickReplyMessages) object).shortcut_id >= FIRST_ID) {
            TLRPC.TL_messages_sendQuickReplyMessages request = (TLRPC.TL_messages_sendQuickReplyMessages) object;
            long dialog = request.peer instanceof TLRPC.TL_inputPeerSelf ? AstraLocalPremium.self(account) : DialogObject.getPeerDialogId(request.peer);
            AndroidUtilities.runOnUIThread(() -> send(account, dialog, request.shortcut_id));
            return updates(account);
        }
        TLObject bot = bot(account, object);
        return bot != null ? bot : links(account, object);
    }

    private static TLRPC.TL_messages_quickReplies withReplies(int account, TLRPC.TL_messages_quickReplies result) {
        for (Reply each : load(account)) {
            result.quick_replies.add(each.refresh());
            result.messages.addAll(each.messages);
        }
        return result;
    }

    /** A shortcut the server has takes its messages there. */
    private static boolean isKept(TLRPC.InputQuickReplyShortcut shortcut) {
        return shortcut instanceof TLRPC.TL_inputQuickReplyShortcut || shortcut instanceof TLRPC.TL_inputQuickReplyShortcutId && ((TLRPC.TL_inputQuickReplyShortcutId) shortcut).shortcut_id >= FIRST_ID;
    }

    private static synchronized TLObject edit(int account, TLRPC.TL_messages_editMessage request, TLRPC.MessageMedia media) {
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
                        TL_update.TL_updateQuickReplyMessage update = new TL_update.TL_updateQuickReplyMessage();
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
        message.from_id = new TLRPC.TL_peerUser();
        message.from_id.user_id = self;
        message.peer_id = new TLRPC.TL_peerUser();
        message.peer_id.user_id = self;
        message.dialog_id = self;
        message.media = media == null ? new TLRPC.TL_messageMediaEmpty() : media;
        message.invert_media = inverted;
        message.random_id = random;
        message.flags = 2 | 128 | 256 | 512 | 1073741824;
        return message;
    }

    private static synchronized TLObject add(int account, TLRPC.InputQuickReplyShortcut shortcut, ArrayList<TLRPC.TL_message> messages) {
        ArrayList<Reply> replies = load(account);
        String name = shortcut instanceof TLRPC.TL_inputQuickReplyShortcut ? ((TLRPC.TL_inputQuickReplyShortcut) shortcut).shortcut : null;
        Reply reply = find(replies, name != null ? 0 : ((TLRPC.TL_inputQuickReplyShortcutId) shortcut).shortcut_id, name);
        boolean isNew = reply == null;
        int id = nextId(replies);
        if (isNew) {
            reply = new Reply();
            reply.reply = new TLRPC.TL_quickReply();
            reply.reply.shortcut = name == null ? "reply" : name;
            reply.reply.shortcut_id = id++;
            replies.add(reply);
        }
        TLRPC.TL_updates result = updates(account);
        ArrayList<TLRPC.Update> added = new ArrayList<>();
        long group = messages.size() > 1 ? Utilities.random.nextLong() : 0;
        for (TLRPC.TL_message message : messages) {
            message.id = id++;
            message.quick_reply_shortcut_id = reply.reply.shortcut_id;
            if (group != 0) {
                message.grouped_id = group;
                message.flags |= 131072;
            }
            reply.messages.add(message);
            TL_update.TL_updateMessageID number = new TL_update.TL_updateMessageID();
            number.id = message.id;
            number.random_id = message.random_id;
            result.updates.add(number);
            TL_update.TL_updateQuickReplyMessage update = new TL_update.TL_updateQuickReplyMessage();
            update.message = message;
            added.add(update);
        }
        save(account, replies);
        if (isNew) {
            TL_update.TL_updateNewQuickReply fresh = new TL_update.TL_updateNewQuickReply();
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
        } else if (object instanceof TLRPC.TL_messages_sendMultiMedia) {
            TLRPC.TL_messages_sendMultiMedia request = (TLRPC.TL_messages_sendMultiMedia) object;
            if (!isKept(request.quick_reply_shortcut)) {
                return false;
            }
            for (TLRPC.TL_inputSingleMedia each : request.multi_media) {
                if (!isMedia(each.media)) {
                    return false;
                }
                media.add(each.media);
            }
        } else if (object instanceof TLRPC.TL_messages_editMessage) {
            TLRPC.TL_messages_editMessage request = (TLRPC.TL_messages_editMessage) object;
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
        if (object instanceof TLRPC.TL_messages_editMessage) {
            return edit(account, (TLRPC.TL_messages_editMessage) object, files.get(0));
        }
        ArrayList<TLRPC.TL_message> messages = new ArrayList<>();
        if (object instanceof TLRPC.TL_messages_sendMedia) {
            TLRPC.TL_messages_sendMedia request = (TLRPC.TL_messages_sendMedia) object;
            messages.add(message(account, request.message, request.entities, files.get(0), request.invert_media, request.random_id));
            return add(account, request.quick_reply_shortcut, messages);
        }
        TLRPC.TL_messages_sendMultiMedia request = (TLRPC.TL_messages_sendMultiMedia) object;
        for (int i = 0; i < files.size(); i++) {
            TLRPC.TL_inputSingleMedia each = request.multi_media.get(i);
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
            place.geo = new TLRPC.TL_geoPoint();
            place.geo.lat = next.geo_point.lat;
            place.geo._long = next.geo_point._long;
            files.add(place);
            upload(account, media, files, done);
            return;
        }
        TLRPC.TL_messages_uploadMedia request = new TLRPC.TL_messages_uploadMedia();
        request.peer = new TLRPC.TL_inputPeerSelf();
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

    private static TL_account.TL_connectedBot keptBot(int account) {
        String saved = AstraLocalPremium.get(account, "bot");
        if (TextUtils.isEmpty(saved)) {
            return null;
        }
        SerializedData data = AstraLocalPremium.data(saved);
        return TL_account.TL_connectedBot.TLdeserialize(data, data.readInt32(false), false);
    }

    private static ArrayList<Long> ids(int account, ArrayList<TLRPC.InputUser> users) {
        ArrayList<Long> result = new ArrayList<>();
        for (TLRPC.InputUser each : users) {
            result.add(each instanceof TLRPC.TL_inputUserSelf ? AstraLocalPremium.self(account) : each.user_id);
        }
        return result;
    }

    private static TLObject bot(int account, TLObject object) {
        if (object instanceof TL_account.getConnectedBots) {
            if (AstraLocalPremium.get(account, "bot") == null) {
                return null;
            }
            TL_account.connectedBots result = new TL_account.connectedBots();
            TL_account.TL_connectedBot bot = keptBot(account);
            if (bot != null) {
                result.connected_bots.add(bot);
                TLRPC.User user = MessagesController.getInstance(account).getUser(bot.bot_id);
                if (user == null) {
                    user = MessagesStorage.getInstance(account).getUserSync(bot.bot_id);
                }
                if (user != null) {
                    result.users.add(user);
                }
            }
            return result;
        }
        if (!(object instanceof TL_account.updateConnectedBot)) {
            return null;
        }
        TL_account.updateConnectedBot request = (TL_account.updateConnectedBot) object;
        TL_account.TL_connectedBot current = keptBot(account);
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
        TL_account.TL_connectedBot bot = new TL_account.TL_connectedBot();
        bot.bot_id = request.bot.user_id;
        bot.rights = request.rights != null ? request.rights : current != null && current.bot_id == bot.bot_id ? current.rights : new TL_account.TL_businessBotRights();
        bot.recipients = new TL_account.TL_businessBotRecipients();
        TL_account.TL_inputBusinessBotRecipients chosen = request.recipients;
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

    private static ArrayList<TL_account.TL_businessChatLink> loadLinks(int account) {
        String saved = AstraLocalPremium.get(account, "links");
        ArrayList<TL_account.TL_businessChatLink> result = new ArrayList<>();
        if (!TextUtils.isEmpty(saved)) {
            for (String each : saved.split(" ")) {
                SerializedData data = AstraLocalPremium.data(each);
                result.add(TL_account.TL_businessChatLink.TLdeserialize(data, data.readInt32(true), true));
            }
        }
        return result;
    }

    private static void saveLinks(int account, ArrayList<TL_account.TL_businessChatLink> links) {
        ArrayList<String> parts = new ArrayList<>();
        for (TL_account.TL_businessChatLink each : links) {
            parts.add(AstraLocalPremium.bytes(each));
        }
        ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit().putString(AstraLocalPremium.self(account) + "_links", TextUtils.join(" ", parts)).apply();
    }

    private static boolean isSame(TL_account.TL_businessChatLink link, String slug) {
        return slug != null && slug.contains(MARK) && link.link.endsWith(slug.substring(slug.indexOf(MARK)));
    }

    private static boolean isKept(int account, String slug) {
        for (TL_account.TL_businessChatLink each : loadLinks(account)) {
            if (isSame(each, slug)) {
                return true;
            }
        }
        return false;
    }

    private static TLObject links(int account, TLObject object) {
        boolean creates = object instanceof TL_account.createBusinessChatLink;
        if (creates || object instanceof TL_account.editBusinessChatLink) {
            if (!creates && !isKept(account, ((TL_account.editBusinessChatLink) object).slug)) {
                return null;
            }
            TL_account.TL_inputBusinessChatLink input = creates ? ((TL_account.createBusinessChatLink) object).link : ((TL_account.editBusinessChatLink) object).link;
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
            ArrayList<TL_account.TL_businessChatLink> links = loadLinks(account);
            TL_account.TL_businessChatLink link = null;
            String id = "" + System.currentTimeMillis();
            if (!creates) {
                String slug = ((TL_account.editBusinessChatLink) object).slug;
                for (TL_account.TL_businessChatLink each : links) {
                    if (isSame(each, slug)) {
                        link = each;
                        id = each.link.substring(each.link.indexOf(MARK) + MARK.length());
                    }
                }
            }
            if (link == null) {
                link = new TL_account.TL_businessChatLink();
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
        if (object instanceof TL_account.deleteBusinessChatLink) {
            String slug = ((TL_account.deleteBusinessChatLink) object).slug;
            if (!isKept(account, slug)) {
                return null;
            }
            ArrayList<TL_account.TL_businessChatLink> links = loadLinks(account);
            links.removeIf(each -> isSame(each, slug));
            saveLinks(account, links);
            return new TLRPC.TL_boolTrue();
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
    private static TL_stories.TL_premium_myBoosts withBoosts(int account, TL_stories.TL_premium_myBoosts result) {
        Boosts boosts = new Boosts(account);
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        for (int i = 0; i < 4; i++) {
            TL_stories.TL_myBoost boost = new TL_stories.TL_myBoost();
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
                TLRPC.Chat chat = MessagesController.getInstance(account).getChat(-boosts.dialogs[i]);
                if (chat != null && !result.chats.contains(chat)) {
                    result.chats.add(chat);
                }
            }
            result.my_boosts.add(boost);
        }
        return result;
    }

    static TLObject boosts(int account, TLObject object) {
        if (!(object instanceof TL_stories.TL_premium_applyBoost)) {
            return null;
        }
        TL_stories.TL_premium_applyBoost request = (TL_stories.TL_premium_applyBoost) object;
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
        return request.slots.isEmpty() ? withBoosts(account, new TL_stories.TL_premium_myBoosts()) : null;
    }

    static void received(int account, TLObject request, TLObject response) {
        if (response instanceof TL_stories.TL_premium_myBoosts) {
            withBoosts(account, (TL_stories.TL_premium_myBoosts) response);
        } else if (request instanceof TLRPC.TL_messages_getQuickReplies && response instanceof TLRPC.TL_messages_quickReplies) {
            withReplies(account, (TLRPC.TL_messages_quickReplies) response);
        } else if (request instanceof TL_account.getBusinessChatLinks && response instanceof TL_account.businessChatLinks) {
            ((TL_account.businessChatLinks) response).links.addAll(loadLinks(account));
        }
        if (!(request instanceof TL_stories.TL_premium_getBoostsStatus) || !(response instanceof TL_stories.TL_premium_boostsStatus)) {
            return;
        }
        TL_stories.TL_premium_boostsStatus status = (TL_stories.TL_premium_boostsStatus) response;
        long dialog = DialogObject.getPeerDialogId(((TL_stories.TL_premium_getBoostsStatus) request).peer);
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
        if (request instanceof TLRPC.TL_messages_getQuickReplies) {
            return withReplies(account, new TLRPC.TL_messages_quickReplies());
        }
        if (request instanceof TLRPC.TL_messages_checkQuickReplyShortcut) {
            return new TLRPC.TL_boolTrue();
        }
        if (request instanceof TL_account.getBusinessChatLinks) {
            TL_account.businessChatLinks result = new TL_account.businessChatLinks();
            result.links = loadLinks(account);
            return result;
        }
        if (request instanceof TL_stories.TL_premium_getMyBoosts) {
            return withBoosts(account, new TL_stories.TL_premium_myBoosts());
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

    private static boolean includes(TL_account.TL_businessRecipients recipients, long user, boolean contact, boolean fresh) {
        if (recipients == null) {
            return false;
        }
        boolean listed = recipients.users.contains(user) || (contact ? recipients.contacts : recipients.non_contacts) || (fresh ? recipients.new_chats : recipients.existing_chats);
        return recipients.exclude_selected != listed;
    }

    private static boolean isOpen(TL_account.TL_businessWorkHours hours, int time) {
        TimeZone zone = TimeZone.getTimeZone(hours.timezone_id);
        Calendar calendar = Calendar.getInstance(zone);
        calendar.setTimeInMillis(time * 1000L);
        int minute = (calendar.get(Calendar.DAY_OF_WEEK) + 5) % 7 * 1440 + calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE);
        for (TL_account.TL_businessWeeklyOpen each : hours.weekly_open) {
            // Sunday's night hours run on past the end of the week.
            if (minute >= each.start_minute && minute < each.end_minute || minute + 10080 >= each.start_minute && minute + 10080 < each.end_minute) {
                return true;
            }
        }
        return false;
    }

    private static boolean isAway(TL_account.BusinessAwayMessageSchedule schedule, TL_account.TL_businessWorkHours hours, int time) {
        if (schedule instanceof TL_account.TL_businessAwayMessageScheduleOutsideWorkHours) {
            return hours != null && !isOpen(hours, time);
        }
        if (schedule instanceof TL_account.TL_businessAwayMessageScheduleCustom) {
            TL_account.TL_businessAwayMessageScheduleCustom custom = (TL_account.TL_businessAwayMessageScheduleCustom) schedule;
            return time >= custom.start_date && time < custom.end_date;
        }
        return schedule instanceof TL_account.TL_businessAwayMessageScheduleAlways;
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
        TLRPC.User person = controller.getUser(user);
        if (message.isOut() || message.messageOwner.action != null && !(message.messageOwner.action instanceof TLRPC.TL_messageActionEmpty) || message.getId() <= 0 || person == null || person.bot || person.support || person.deleted || user == 777000
            || user == AstraLocalPremium.self(account) || controller.blockePeers.indexOfKey(user) >= 0) {
            return;
        }
        TLRPC.UserFull business = AstraLocalPremium.business(account);
        TL_account.TL_businessGreetingMessage greeting = business.business_greeting_message;
        TL_account.TL_businessAwayMessage away = business.business_away_message;
        if (greeting == null && away == null) {
            return;
        }
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        int date = message.messageOwner.date;
        // The server knows what was in the chat before; without its answer nothing is sent.
        TLRPC.TL_messages_getHistory request = new TLRPC.TL_messages_getHistory();
        request.peer = controller.getInputPeer(user);
        request.offset_id = 0;
        request.limit = 10;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (!(response instanceof TLRPC.messages_Messages) || !AstraLocalPremium.is(account)) {
                return;
            }
            int previous = 0;
            for (TLRPC.Message each : ((TLRPC.messages_Messages) response).messages) {
                if (each.id > message.getId() && each.out) {
                    return;
                }
                if (each.id < message.getId() && each.date < date - 2 && !(each.action instanceof TLRPC.TL_messageActionContactSignUp)) {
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
