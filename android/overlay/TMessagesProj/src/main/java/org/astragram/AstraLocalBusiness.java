package org.astragram;

import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ContactsController;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.ConnectionsManager;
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
                message.readAttachPath(data, UserConfig.getInstance(account).getClientUserId());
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
            TLRPC.TL_messages_quickReplies result = new TLRPC.TL_messages_quickReplies();
            for (Reply each : load(account)) {
                result.quick_replies.add(each.refresh());
                result.messages.addAll(each.messages);
            }
            return result;
        }
        if (object instanceof TLRPC.TL_messages_getQuickReplyMessages) {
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
            return find(load(account), 0, ((TLRPC.TL_messages_checkQuickReplyShortcut) object).shortcut) == null ? new TLRPC.TL_boolTrue() : new TLRPC.TL_boolFalse();
        }
        if (object instanceof TLRPC.TL_messages_reorderQuickReplies) {
            ArrayList<Reply> replies = load(account);
            ArrayList<Integer> order = ((TLRPC.TL_messages_reorderQuickReplies) object).order;
            java.util.Collections.sort(replies, (a, b) -> Integer.compare(order.indexOf(a.reply.shortcut_id), order.indexOf(b.reply.shortcut_id)));
            save(account, replies);
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TLRPC.TL_messages_editQuickReplyShortcut) {
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, ((TLRPC.TL_messages_editQuickReplyShortcut) object).shortcut_id, null);
            if (reply != null) {
                reply.reply.shortcut = ((TLRPC.TL_messages_editQuickReplyShortcut) object).shortcut;
                save(account, replies);
            }
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TLRPC.TL_messages_deleteQuickReplyShortcut) {
            ArrayList<Reply> replies = load(account);
            replies.remove(find(replies, ((TLRPC.TL_messages_deleteQuickReplyShortcut) object).shortcut_id, null));
            save(account, replies);
            return new TLRPC.TL_boolTrue();
        }
        if (object instanceof TLRPC.TL_messages_deleteQuickReplyMessages) {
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
        if (object instanceof TLRPC.TL_messages_sendMessage && ((TLRPC.TL_messages_sendMessage) object).quick_reply_shortcut != null) {
            return add(account, (TLRPC.TL_messages_sendMessage) object);
        }
        if (object instanceof TLRPC.TL_messages_editMessage && ((TLRPC.TL_messages_editMessage) object).quick_reply_shortcut_id >= FIRST_ID) {
            TLRPC.TL_messages_editMessage request = (TLRPC.TL_messages_editMessage) object;
            ArrayList<Reply> replies = load(account);
            Reply reply = find(replies, request.quick_reply_shortcut_id, null);
            if (reply != null) {
                for (TLRPC.Message each : reply.messages) {
                    if (each.id == request.id && request.message != null) {
                        each.message = request.message;
                        each.entities = request.entities;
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
        if (object instanceof TLRPC.TL_messages_sendQuickReplyMessages && ((TLRPC.TL_messages_sendQuickReplyMessages) object).shortcut_id >= FIRST_ID) {
            TLRPC.TL_messages_sendQuickReplyMessages request = (TLRPC.TL_messages_sendQuickReplyMessages) object;
            AndroidUtilities.runOnUIThread(() -> send(account, DialogObject.getPeerDialogId(request.peer), request.shortcut_id));
            return updates(account);
        }
        return links(account, object);
    }

    private static TLObject add(int account, TLRPC.TL_messages_sendMessage request) {
        ArrayList<Reply> replies = load(account);
        boolean byName = request.quick_reply_shortcut instanceof TLRPC.TL_inputQuickReplyShortcut;
        String name = byName ? ((TLRPC.TL_inputQuickReplyShortcut) request.quick_reply_shortcut).shortcut : null;
        Reply reply = find(replies, byName ? 0 : ((TLRPC.TL_inputQuickReplyShortcutId) request.quick_reply_shortcut).shortcut_id, name);
        boolean isNew = reply == null;
        int id = nextId(replies);
        if (isNew) {
            reply = new Reply();
            reply.reply = new TLRPC.TL_quickReply();
            reply.reply.shortcut = name == null ? "reply" : name;
            reply.reply.shortcut_id = id++;
            replies.add(reply);
        }
        TLRPC.TL_message message = new TLRPC.TL_message();
        long self = AstraLocalPremium.self(account);
        message.id = id;
        message.out = true;
        message.message = request.message;
        message.entities = request.entities;
        message.date = ConnectionsManager.getInstance(account).getCurrentTime();
        message.from_id = new TLRPC.TL_peerUser();
        message.from_id.user_id = self;
        message.peer_id = new TLRPC.TL_peerUser();
        message.peer_id.user_id = self;
        message.dialog_id = self;
        message.media = new TLRPC.TL_messageMediaEmpty();
        message.quick_reply_shortcut_id = reply.reply.shortcut_id;
        message.flags = 2 | 128 | 256 | 512 | 1073741824;
        reply.messages.add(message);
        save(account, replies);

        TL_update.TL_updateMessageID number = new TL_update.TL_updateMessageID();
        number.id = message.id;
        number.random_id = request.random_id;
        TL_update.TL_updateQuickReplyMessage added = new TL_update.TL_updateQuickReplyMessage();
        added.message = message;
        if (!isNew) {
            return updates(account, number, added);
        }
        TL_update.TL_updateNewQuickReply fresh = new TL_update.TL_updateNewQuickReply();
        fresh.quick_reply = reply.refresh();
        return updates(account, number, fresh, added);
    }

    /** The messages of a quick reply as new ones: the server cannot send what it does not have. */
    static boolean send(int account, long dialog, int shortcut) {
        Reply reply = find(load(account), shortcut, null);
        if (reply == null || reply.messages.isEmpty()) {
            return false;
        }
        for (TLRPC.Message each : reply.messages) {
            SendMessagesHelper.getInstance(account).sendMessage(SendMessagesHelper.SendMessageParams.of(each.message, dialog, null, null, null, true, new ArrayList<>(each.entities), null, null, true, 0, 0, null, false));
        }
        return true;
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

    private static TLObject links(int account, TLObject object) {
        if (object instanceof TL_account.getBusinessChatLinks) {
            TL_account.businessChatLinks result = new TL_account.businessChatLinks();
            result.links = loadLinks(account);
            return result;
        }
        boolean creates = object instanceof TL_account.createBusinessChatLink;
        if (creates || object instanceof TL_account.editBusinessChatLink) {
            TL_account.TL_inputBusinessChatLink input = creates ? ((TL_account.createBusinessChatLink) object).link : ((TL_account.editBusinessChatLink) object).link;
            String username = UserObject.getPublicUsername(UserConfig.getInstance(account).getCurrentUser());
            if (username == null) {
                AndroidUtilities.runOnUIThread(() -> {
                    org.telegram.ui.ActionBar.BaseFragment last = org.telegram.ui.LaunchActivity.getSafeLastFragment();
                    if (last != null) {
                        AstraUI.toast(last, AstraStrings.t("Для ссылки на чат нужен юзернейм: его задают в настройках профиля", "A chat link needs a username: set one in the profile settings"));
                    }
                });
                return new TL_account.TL_businessChatLink();
            }
            ArrayList<TL_account.TL_businessChatLink> links = loadLinks(account);
            TL_account.TL_businessChatLink link = null;
            String id = "" + System.currentTimeMillis();
            if (!creates) {
                String slug = ((TL_account.editBusinessChatLink) object).slug;
                for (TL_account.TL_businessChatLink each : links) {
                    if (each.link.endsWith(slug) || slug.contains(MARK) && each.link.endsWith(slug.substring(slug.indexOf(MARK)))) {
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
            ArrayList<TL_account.TL_businessChatLink> links = loadLinks(account);
            links.removeIf(each -> each.link.endsWith(slug));
            saveLinks(account, links);
            return new TLRPC.TL_boolTrue();
        }
        return null;
    }

    // Boosts: the four that come with Premium.

    private static long[] boosted(int account) {
        String saved = AstraLocalPremium.get(account, "boosts");
        long[] result = new long[4];
        if (!TextUtils.isEmpty(saved)) {
            String[] parts = saved.split(" ");
            for (int i = 0; i < 4 && i < parts.length; i++) {
                result[i] = Long.parseLong(parts[i]);
            }
        }
        return result;
    }

    private static TL_stories.TL_premium_myBoosts mine(int account) {
        TL_stories.TL_premium_myBoosts result = new TL_stories.TL_premium_myBoosts();
        long[] boosted = boosted(account);
        for (int i = 0; i < boosted.length; i++) {
            TL_stories.TL_myBoost boost = new TL_stories.TL_myBoost();
            boost.slot = FIRST_ID + i;
            boost.date = ConnectionsManager.getInstance(account).getCurrentTime();
            boost.expires = boost.date + 30 * 86400;
            if (boosted[i] != 0) {
                boost.peer = MessagesController.getInstance(account).getPeer(boosted[i]);
                boost.flags |= 1;
                TLRPC.Chat chat = MessagesController.getInstance(account).getChat(-boosted[i]);
                if (chat != null && !result.chats.contains(chat)) {
                    result.chats.add(chat);
                }
            }
            result.my_boosts.add(boost);
        }
        return result;
    }

    static TLObject boosts(int account, TLObject object) {
        if (object instanceof TL_stories.TL_premium_getMyBoosts) {
            return mine(account);
        }
        if (object instanceof TL_stories.TL_premium_applyBoost) {
            TL_stories.TL_premium_applyBoost request = (TL_stories.TL_premium_applyBoost) object;
            long[] boosted = boosted(account);
            ArrayList<Integer> slots = request.slots;
            if (slots.isEmpty()) {
                for (int i = 0; i < boosted.length; i++) {
                    if (boosted[i] == 0) {
                        slots.add(FIRST_ID + i);
                        break;
                    }
                }
            }
            for (int slot : slots) {
                if (slot >= FIRST_ID && slot < FIRST_ID + boosted.length) {
                    boosted[slot - FIRST_ID] = DialogObject.getPeerDialogId(request.peer);
                }
            }
            ApplicationLoader.applicationContext.getSharedPreferences("astragram_premium", 0).edit()
                .putString(AstraLocalPremium.self(account) + "_boosts", boosted[0] + " " + boosted[1] + " " + boosted[2] + " " + boosted[3]).apply();
            return mine(account);
        }
        return null;
    }

    static void received(int account, TLObject request, TLObject response) {
        if (!(request instanceof TL_stories.TL_premium_getBoostsStatus) || !(response instanceof TL_stories.TL_premium_boostsStatus)) {
            return;
        }
        TL_stories.TL_premium_boostsStatus status = (TL_stories.TL_premium_boostsStatus) response;
        long dialog = DialogObject.getPeerDialogId(((TL_stories.TL_premium_getBoostsStatus) request).peer);
        long[] boosted = boosted(account);
        for (int i = 0; i < boosted.length; i++) {
            if (boosted[i] != dialog) {
                continue;
            }
            status.boosts++;
            status.my_boost = true;
            status.my_boost_slots.add(FIRST_ID + i);
            if (status.next_level_boosts > 0 && status.boosts >= status.next_level_boosts) {
                int step = status.next_level_boosts - status.current_level_boosts;
                status.level++;
                status.current_level_boosts = status.next_level_boosts;
                status.next_level_boosts += step;
            }
        }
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
