package org.astragram;

import android.content.SharedPreferences;
import android.text.TextUtils;

import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.NativeByteBuffer;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.TLEnumObject;
import org.telegram.tlgen.*;
import org.telegram.ui.NewsSettings;
import org.telegram.ui.NewsTranslator;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;

/**
 * The News tab without the server's feed: the posts of the user's own channels, merged by date on the device. Telegram's
 * own News screen shows them: its requests are answered here, and nothing about the reading is told to the server.
 */
public class AstraNews {
    /** Posts asked from a channel at once, and channels asked at the same time. */
    private static final int PORTION = 20, CHANNELS_AT_ONCE = 6;

    private static class Channel {
        final long id;
        /** The dialog's last message when the posts were loaded. */
        final int top;
        /** Newest first. */
        final ArrayList<TLRPC.Message> posts = new ArrayList<>();
        boolean asked, end;
        int oldestId, oldestDate;

        Channel(long id, int top) {
            this.id = id;
            this.top = top;
        }
    }

    private static final HashMap<Integer, HashMap<Long, Channel>> loaded = new HashMap<>();
    /** Nobody has asked for posts for a while: they leave the memory and are asked for again. */
    private static final Runnable forget = loaded::clear;

    static void onLogout(int account) {
        AndroidUtilities.runOnUIThread(() -> loaded.remove(account));
    }

    /** The tab made of the user's channels. Where the server offers its own News (real Premium), those stay as they are. */
    public static boolean isLocal(int account) {
        return AstraConfig.getBool("newsTabOptIn") && !MessagesController.getInstance(account).newsFeedAllowed();
    }

    public static boolean isShown(int account) {
        return isLocal(account) || MessagesController.getInstance(account).newsFeedAllowed();
    }

    /** Hidden and locked chats keep their posts to themselves. */
    public static boolean skips(int account, long dialogId) {
        return AstraHiddenChats.isHidden(account, dialogId) || AstraLock.isLocked(account, dialogId);
    }

    static boolean intercept(int account, TLObject request, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        boolean events = request instanceof TLMethod_messages_reportFeedEvents;
        if (!events && !AstraGhost.name(request).startsWith("feed.") || !isLocal(account)) {
            return false;
        }
        if (request instanceof TLMethod_feed_getFeed) {
            TLMethod_feed_getFeed get = (TLMethod_feed_getFeed) request;
            AndroidUtilities.runOnUIThread(() -> new Page(account, get, onComplete, onCompleteTimestamp).start());
            return true;
        }
        if (request instanceof TLMethod_feed_getForYou) {
            String query = ((TLMethod_feed_getForYou) request).query;
            if (TextUtils.isEmpty(query)) {
                return AstraGhost.answer(onComplete, onCompleteTimestamp, new TLGen_feed_ForYouFeed(), null);
            }
            AndroidUtilities.runOnUIThread(() -> search(account, query, onComplete, onCompleteTimestamp));
            return true;
        }
        if (request instanceof TLMethod_feed_readFeed) {
            read(account, ((TLMethod_feed_readFeed) request).max_position);
            return AstraGhost.answer(onComplete, onCompleteTimestamp, null, null);
        }
        if (request instanceof TLMethod_feed_getInterestCategories) {
            return AstraGhost.answer(onComplete, onCompleteTimestamp, new TLGen_feed_InterestCategories_interestCategories(), null);
        }
        if (events || request instanceof TLMethod_feed_likePost || request instanceof TLMethod_feed_dislikePost) {
            return AstraGhost.answer(onComplete, onCompleteTimestamp, new TLEnumObject<>(TLGen_Bool.boolTrue), null);
        }
        TLRPC.TL_error error = new TLRPC.TL_error();
        error.code = -2000;
        error.text = "ASTRAGRAM_NEWS";
        return AstraGhost.answer(onComplete, onCompleteTimestamp, null, error);
    }

    private static SharedPreferences prefs(int account) {
        return MessagesController.getMainSettings(account);
    }

    private static void read(int account, TLGen_FeedPosition position) {
        if (position != null && position.peer != null) {
            prefs(account).edit().putString("astra_news_read", position.date + "_" + MessageObject.getPeerId(position.peer) + "_" + position.id).apply();
        }
    }

    private static TLGen_FeedPosition readPosition(int account) {
        String[] saved = prefs(account).getString("astra_news_read", "").split("_");
        return saved.length != 3 ? null : position(Utilities.parseInt(saved[0]), Utilities.parseLong(saved[1]), Utilities.parseInt(saved[2]));
    }

    private static TLGen_FeedPosition position(int date, long dialogId, int id) {
        TLGen_FeedPosition position = new TLGen_FeedPosition();
        position.date = date;
        position.peer = new TLGen_Peer_peerChannel();
        position.peer.channel_id = -dialogId;
        position.id = id;
        return position;
    }

    private static TLGen_FeedSettings settings(int account) {
        TLGen_FeedSettings settings = new TLGen_FeedSettings();
        settings.exclude_archive = !NewsSettings.includesArchive(account);
        settings.open_added = true;
        settings.filter_ids = new ArrayList<>(NewsSettings.getShownFolders(account));
        settings.for_you_translate_to_lang = NewsSettings.isTranslateEnabled(account) ? NewsTranslator.target(account) : null;
        HashSet<String> skipped = NewsSettings.getSkippedLanguages(account);
        settings.for_you_do_not_translate_langs = skipped == null ? null : new ArrayList<>(skipped);
        return settings;
    }

    private static boolean isPost(TLRPC.Message message) {
        return message != null && message.id > 0 && !(message instanceof TLRPC.TL_messageService) && !(message instanceof TLRPC.TL_messageEmpty)
            && !(TextUtils.isEmpty(message.message) && (message.media == null || message.media instanceof TLRPC.TL_messageMediaEmpty) && message.rich_message == null);
    }

    private static boolean follows(int account, long dialogId) {
        TLGen_Chat chat = dialogId >= 0 ? null : MessagesController.getInstance(account).getChat(-dialogId);
        return ChatObject.isChannelAndNotMegaGroup(chat) && !ChatObject.isNotInChat(chat) && !skips(account, dialogId);
    }

    /** One page of the feed, everything on the UI thread. */
    private static class Page {
        final int account;
        final TLMethod_feed_getFeed request;
        final RequestDelegate onComplete;
        final RequestDelegateTimestamp onCompleteTimestamp;
        final HashMap<Long, Channel> channels;
        final int limit;
        final HashSet<Long> failed = new HashSet<>();
        int waiting, answered;

        Page(int account, TLMethod_feed_getFeed request, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
            this.account = account;
            this.request = request;
            this.onComplete = onComplete;
            this.onCompleteTimestamp = onCompleteTimestamp;
            limit = request.limit <= 0 ? 30 : request.limit;
            HashMap<Long, Channel> known = loaded.get(account);
            if (known == null || request.offset_position == null && request.settings == null && known.size() > 200) {
                loaded.put(account, known = new HashMap<>());
            }
            channels = known;
            AndroidUtilities.cancelRunOnUIThread(forget);
            AndroidUtilities.runOnUIThread(forget, 10 * 60000);
        }

        void start() {
            MessagesController controller = MessagesController.getInstance(account);
            if (request.settings != null) { // only the sources are saved; the feed asks for its posts after that
                TLGen_feed_FeedMessages_feedMessages answer = new TLGen_feed_FeedMessages_feedMessages();
                answer.settings = settings(account);
                AstraGhost.answer(onComplete, onCompleteTimestamp, answer, null);
                return;
            }
            if (!controller.isDialogsEndReached(0) && !AstraStudio.isStudio(account)) {
                controller.loadDialogs(0, -1, 100, !controller.isServerDialogsEndReached(0));
            }
            step();
        }

        /** (date, channel, id) of the next post of a channel, or of the place where its loaded posts end. */
        private long[] head(TLGen_Dialog dialog, Channel channel, int[] index) {
            if (channel != null) {
                if (index[0] < channel.posts.size()) {
                    TLRPC.Message post = channel.posts.get(index[0]);
                    return new long[] {post.date, dialog.id, post.id, 1};
                }
                if (channel.end) {
                    return null;
                }
                if (channel.asked) {
                    return new long[] {channel.oldestDate, dialog.id, channel.oldestId, 0};
                }
            }
            return new long[] {dialog.last_message_date, dialog.id, dialog.top_message, 0};
        }

        private int compare(long[] a, long[] b) {
            for (int i = 0; i < 3; i++) {
                if (a[i] != b[i]) {
                    return a[i] > b[i] ? 1 : -1;
                }
            }
            return 0;
        }

        private void step() {
            MessagesController controller = MessagesController.getInstance(account);
            TLGen_FeedPosition from = request.offset_position;
            long[] offset = from == null || from.peer == null ? null : new long[] {from.date, MessageObject.getPeerId(from.peer), from.id};
            ArrayList<TLGen_Dialog> dialogs = new ArrayList<>();
            HashMap<Long, int[]> indexes = new HashMap<>();
            for (int i = 0; i < controller.dialogs_dict.size(); i++) {
                TLGen_Dialog dialog = controller.dialogs_dict.valueAt(i);
                if (dialog == null || dialog.top_message <= 0 || !follows(account, dialog.id) || NewsSettings.isExcludedFromAdded(account, dialog.id)) {
                    continue;
                }
                Channel channel = channels.get(dialog.id);
                if (channel != null && offset == null && channel.top != dialog.top_message && !failed.contains(dialog.id)) {
                    channels.remove(dialog.id); // new posts since then
                    channel = null;
                }
                int[] index = {0};
                while (channel != null && offset != null && index[0] < channel.posts.size() && compare(new long[] {channel.posts.get(index[0]).date, dialog.id, channel.posts.get(index[0]).id}, offset) >= 0) {
                    index[0]++;
                }
                dialogs.add(dialog);
                indexes.put(dialog.id, index);
            }
            ArrayList<TLRPC.Message> posts = new ArrayList<>();
            while (posts.size() < limit) {
                TLGen_Dialog best = null;
                long[] first = null;
                for (TLGen_Dialog dialog : dialogs) {
                    long[] head = failed.contains(dialog.id) ? null : head(dialog, channels.get(dialog.id), indexes.get(dialog.id));
                    if (head != null && (first == null || compare(head, first) > 0)) {
                        best = dialog;
                        first = head;
                    }
                }
                if (best == null) {
                    break;
                }
                if (first[3] == 0) {
                    load(dialogs, indexes);
                    return;
                }
                posts.add(channels.get(best.id).posts.get(indexes.get(best.id)[0]++));
            }
            if (posts.isEmpty() && !failed.isEmpty() && answered == 0) {
                TLRPC.TL_error error = new TLRPC.TL_error();
                error.code = 500;
                error.text = "ASTRAGRAM_NEWS_FAILED";
                AstraGhost.answer(onComplete, onCompleteTimestamp, null, error);
                return;
            }
            TLGen_feed_FeedMessages_feedMessages answer = new TLGen_feed_FeedMessages_feedMessages();
            answer.messages = posts;
            answer.read_max_position = readPosition(account);
            if (!posts.isEmpty()) {
                TLRPC.Message last = posts.get(posts.size() - 1);
                answer.min_position = position(last.date, MessageObject.getDialogId(last), last.id);
            }
            AstraGhost.answer(onComplete, onCompleteTimestamp, answer, null);
        }

        /** Asks the channels whose turn comes first and which have nothing loaded there. */
        private void load(ArrayList<TLGen_Dialog> dialogs, HashMap<Long, int[]> indexes) {
            HashMap<TLGen_Dialog, long[]> heads = new HashMap<>();
            for (TLGen_Dialog dialog : dialogs) {
                long[] head = failed.contains(dialog.id) ? null : head(dialog, channels.get(dialog.id), indexes.get(dialog.id));
                if (head != null && head[3] == 0) {
                    heads.put(dialog, head);
                }
            }
            ArrayList<TLGen_Dialog> next = new ArrayList<>(heads.keySet());
            Collections.sort(next, (a, b) -> compare(heads.get(b), heads.get(a)));
            int count = Math.min(CHANNELS_AT_ONCE, next.size());
            waiting = count;
            for (int i = 0; i < count; i++) {
                TLGen_Dialog dialog = next.get(i);
                Channel channel = channels.get(dialog.id);
                if (channel == null) {
                    // Opened in the middle, its list does not start from the last post: the next refresh begins it anew.
                    boolean middle = request.offset_position != null && dialog.last_message_date > request.offset_position.date;
                    channels.put(dialog.id, channel = new Channel(dialog.id, middle ? -1 : dialog.top_message));
                }
                if (channel.asked) {
                    ask(channel);
                } else {
                    stored(channel);
                }
            }
        }

        private void done(Channel channel, ArrayList<TLRPC.Message> messages, boolean end) {
            channel.asked = true;
            channel.end = end;
            Collections.sort(messages, (a, b) -> Integer.compare(b.id, a.id));
            for (TLRPC.Message message : messages) {
                if (message == null || channel.oldestId != 0 && message.id >= channel.oldestId) {
                    continue;
                }
                channel.oldestId = message.id;
                // A scheduled or edited post never stands below an older one.
                channel.oldestDate = channel.oldestDate == 0 ? message.date : Math.min(channel.oldestDate, message.date);
                if (isPost(message)) {
                    message.dialog_id = channel.id;
                    channel.posts.add(message);
                }
            }
            answered++;
            finished();
        }

        private void failed(Channel channel) {
            failed.add(channel.id);
            if (!channel.asked) {
                channels.remove(channel.id);
            }
            finished();
        }

        private void finished() {
            if (--waiting == 0) {
                step();
            }
        }

        /** The last posts the device already has, if none is missing among them; else the server is asked. */
        private void stored(Channel channel) {
            MessagesStorage storage = MessagesStorage.getInstance(account);
            long self = UserConfig.getInstance(account).getClientUserId();
            storage.getStorageQueue().postRunnable(() -> {
                ArrayList<TLRPC.Message> messages = new ArrayList<>();
                ArrayList<TLGen_User> users = new ArrayList<>();
                ArrayList<TLGen_Chat> chats = new ArrayList<>();
                SQLiteCursor cursor = null;
                boolean whole = false;
                try {
                    ArrayList<Long> usersToLoad = new ArrayList<>(), chatsToLoad = new ArrayList<>();
                    cursor = storage.getDatabase().queryFinalized(String.format(Locale.US, "SELECT data, mid, date FROM messages_v2 WHERE uid = %d AND mid > 0 ORDER BY mid DESC LIMIT %d", channel.id, PORTION));
                    while (cursor.next()) {
                        NativeByteBuffer data = cursor.byteBufferValue(0);
                        if (data != null) {
                            TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(false), false);
                            if (message != null) {
                                message.readAttachPath(data, self);
                                message.id = cursor.intValue(1);
                                message.date = cursor.intValue(2);
                                message.dialog_id = channel.id;
                                messages.add(message);
                                MessagesStorage.addUsersAndChatsFromMessage(message, usersToLoad, chatsToLoad, null);
                            }
                            data.reuse();
                        }
                    }
                    cursor.dispose();
                    cursor = null;
                    if (!messages.isEmpty() && messages.get(0).id == channel.top) {
                        int oldest = messages.get(messages.size() - 1).id;
                        cursor = storage.getDatabase().queryFinalized(String.format(Locale.US, "SELECT start FROM messages_holes WHERE uid = %d AND end > %d LIMIT 1", channel.id, oldest));
                        whole = !cursor.next();
                        cursor.dispose();
                        cursor = null;
                    }
                    if (!chatsToLoad.isEmpty()) {
                        storage.getChatsInternal(TextUtils.join(",", chatsToLoad), chats);
                    }
                    if (!usersToLoad.isEmpty()) {
                        storage.getUsersInternal(usersToLoad, users);
                    }
                } catch (Exception e) {
                    FileLog.e(e);
                } finally {
                    if (cursor != null) {
                        cursor.dispose();
                    }
                }
                boolean studio = AstraStudio.isStudio(account), usable = whole || studio;
                AndroidUtilities.runOnUIThread(() -> {
                    if (!usable) {
                        ask(channel);
                        return;
                    }
                    MessagesController.getInstance(account).putUsers(users, true);
                    MessagesController.getInstance(account).putChats(chats, true);
                    done(channel, messages, studio);
                });
            });
        }

        private void ask(Channel channel) {
            TLMethod_messages_getHistory history = new TLMethod_messages_getHistory();
            history.peer = MessagesController.getInstance(account).getInputPeer(channel.id);
            history.offset_id = channel.oldestId;
            if (channel.oldestId == 0 && request.offset_position != null) {
                history.offset_date = request.offset_position.date + 1;
            }
            history.limit = PORTION;
            ConnectionsManager.getInstance(account).sendRequest(history, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
                if (!(response instanceof TLGen_messages_Messages)) {
                    failed(channel);
                    return;
                }
                TLGen_messages_Messages result = (TLGen_messages_Messages) response;
                keepPeers(account, result);
                done(channel, new ArrayList<>(result.messages), result.messages.isEmpty());
            }), ConnectionsManager.RequestFlagFailOnServerErrors);
        }
    }

    private static void keepPeers(int account, TLGen_messages_Messages result) {
        MessagesController.getInstance(account).putUsers(result.users, false);
        MessagesController.getInstance(account).putChats(result.chats, false);
        MessagesStorage.getInstance(account).putUsersAndChats(result.users, result.chats, true, true);
    }

    /** The search field over the feed looks through the same channels. */
    private static void search(int account, String query, RequestDelegate onComplete, RequestDelegateTimestamp onCompleteTimestamp) {
        TLGen_feed_ForYouFeed found = new TLGen_feed_ForYouFeed();
        if (AstraStudio.isStudio(account)) {
            ArrayList<TLRPC.Message> posts = new ArrayList<>();
            HashMap<Long, Channel> channels = loaded.get(account);
            if (channels != null) {
                for (Channel channel : channels.values()) {
                    for (TLRPC.Message post : channel.posts) {
                        if (post.message != null && post.message.toLowerCase().contains(query.toLowerCase())) {
                            posts.add(post);
                        }
                    }
                }
            }
            add(account, found, posts);
            AstraGhost.answer(onComplete, onCompleteTimestamp, found, null);
            return;
        }
        TLMethod_messages_searchGlobal request = new TLMethod_messages_searchGlobal();
        request.broadcasts_only = true;
        request.q = query;
        request.filter = new TLGen_MessagesFilter_inputMessagesFilterEmpty();
        request.offset_peer = new TLGen_InputPeer_inputPeerEmpty();
        request.limit = 50;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (response instanceof TLGen_messages_Messages) {
                keepPeers(account, (TLGen_messages_Messages) response);
                add(account, found, ((TLGen_messages_Messages) response).messages);
                AstraGhost.answer(onComplete, onCompleteTimestamp, found, null);
            } else {
                AstraGhost.answer(onComplete, onCompleteTimestamp, null, error);
            }
        }));
    }

    private static void add(int account, TLGen_feed_ForYouFeed found, ArrayList<TLRPC.Message> posts) {
        for (TLRPC.Message post : posts) {
            if (isPost(post) && follows(account, MessageObject.getDialogId(post))) {
                TLGen_FeedItem_feedItemMessage item = new TLGen_FeedItem_feedItemMessage();
                item.message = post;
                found.items.add(item);
            }
        }
        Collections.sort(found.items, (a, b) -> Integer.compare(((TLGen_FeedItem_feedItemMessage) b).message.date, ((TLGen_FeedItem_feedItemMessage) a).message.date));
    }
}
