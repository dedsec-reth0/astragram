package org.astragram;

import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.RequestDelegate;
import org.telegram.tgnet.RequestDelegateTimestamp;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.Vector;
import org.telegram.tgnet.tl.TL_account;
import org.telegram.tgnet.tl.TL_stories;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.Locale;
import java.util.Set;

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
        if (inner.startsWith("TL_")) {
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
            if (object instanceof TL_account.updateStatus) {
                // "Offline" sent while the account is offline already would move "last seen" to now, so Telegram's own
                // timer does not send either of the two: AstraGram sends "offline" when something showed the account.
                return AstraConfig.hideOnlineStatus && answer(onComplete, onCompleteTimestamp, new TLRPC.TL_boolTrue(), null);
            }
            if (AstraNews.intercept(account, object, onComplete, onCompleteTimestamp)) {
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
        try {
            AstraLocalPremium.received(account, request, response);
        } catch (Throwable e) {
            FileLog.e(e);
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

    private static boolean isHidden(TLObject object) {
        if (AstraConfig.hideTyping) {
            if (object instanceof TLRPC.TL_messages_setTyping) {
                TLRPC.TL_messages_setTyping request = (TLRPC.TL_messages_setTyping) object;
                // Taps on an animated emoji and speaking in a call are not input.
                if (request.action instanceof TLRPC.TL_sendMessageEmojiInteraction || request.action instanceof TLRPC.TL_speakingInGroupCallAction) {
                    return false;
                }
                return !isException(DialogObject.getPeerDialogId(request.peer));
            }
            if (object instanceof TLRPC.TL_messages_setEncryptedTyping) {
                return !isException(DialogObject.makeEncryptedDialogId(((TLRPC.TL_messages_setEncryptedTyping) object).peer.chat_id));
            }
        }
        if (AstraConfig.hideReadReceipts) {
            if (object instanceof TLRPC.TL_messages_readHistory) {
                return hidesRead(DialogObject.getPeerDialogId(((TLRPC.TL_messages_readHistory) object).peer));
            }
            if (object instanceof TLRPC.TL_channels_readHistory) {
                return hidesRead(-((TLRPC.TL_channels_readHistory) object).channel.channel_id);
            }
            if (object instanceof TLRPC.TL_messages_readDiscussion) {
                return hidesRead(DialogObject.getPeerDialogId(((TLRPC.TL_messages_readDiscussion) object).peer));
            }
            if (object instanceof TLRPC.TL_messages_readSavedHistory) {
                return hidesRead(DialogObject.getPeerDialogId(((TLRPC.TL_messages_readSavedHistory) object).parent_peer));
            }
            if (object instanceof TLRPC.TL_messages_readEncryptedHistory) {
                return hidesRead(DialogObject.makeEncryptedDialogId(((TLRPC.TL_messages_readEncryptedHistory) object).peer.chat_id));
            }
        }
        if (AstraConfig.hideMessageContentsRead) {
            if (object instanceof TLRPC.TL_messages_readMessageContents || object instanceof TLRPC.TL_channels_readMessageContents
                || object instanceof TLRPC.TL_messages_readMentions || object instanceof TLRPC.TL_messages_readReactions
                || object instanceof TLRPC.TL_messages_readPollVotes) {
                return true;
            }
        }
        if (AstraConfig.hideStoryViews) {
            return object instanceof TL_stories.TL_stories_readStories || object instanceof TL_stories.TL_stories_incrementStoryViews;
        }
        return false;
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
            } else if (object instanceof TLRPC.TL_messages_sendMultiMedia) {
                TLRPC.TL_messages_sendMultiMedia request = (TLRPC.TL_messages_sendMultiMedia) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLRPC.TL_messages_sendInlineBotResult) {
                TLRPC.TL_messages_sendInlineBotResult request = (TLRPC.TL_messages_sendInlineBotResult) object;
                peer = DialogObject.getPeerDialogId(request.peer);
                topic = topic(account, peer, request.reply_to, 0);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLRPC.TL_messages_forwardMessages) {
                TLRPC.TL_messages_forwardMessages request = (TLRPC.TL_messages_forwardMessages) object;
                peer = DialogObject.getPeerDialogId(request.to_peer);
                topic = topic(account, peer, request.reply_to, request.top_msg_id);
                scheduled = request.schedule_date != 0;
            } else if (object instanceof TLRPC.TL_messages_sendReaction) {
                peer = DialogObject.getPeerDialogId(((TLRPC.TL_messages_sendReaction) object).peer);
                interaction = true;
            } else if (object instanceof TLRPC.TL_messages_sendVote) {
                peer = DialogObject.getPeerDialogId(((TLRPC.TL_messages_sendVote) object).peer);
                interaction = true;
            }
            final long finalPeer = peer;
            final int finalTopic = topic;
            // Reading a chat shows the account online, which is what sending through the schedule avoids.
            final boolean read = peer != 0 && AstraConfig.hideReadReceipts && !isException(peer)
                && (interaction ? AstraConfig.markReadAfterReaction : AstraConfig.markReadAfterSend)
                && !(scheduled && AstraConfig.hideOnlineStatus);
            final boolean certain = ONLINE.contains(name) && !scheduled;
            return () -> {
                if (read) {
                    pushRead(account, finalPeer, finalTopic);
                }
                if (AstraConfig.hideOnlineStatus) {
                    if (certain) {
                        sendOffline(account);
                    } else {
                        checkOwnStatus(account);
                    }
                }
            };
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    private static int topic(int account, long peer, TLRPC.InputReplyTo replyTo, int topMessage) {
        if (topMessage != 0) {
            return topMessage;
        }
        if (peer >= 0) {
            return 0;
        }
        if (replyTo != null && replyTo.top_msg_id != 0) {
            return replyTo.top_msg_id;
        }
        TLRPC.Chat chat = MessagesController.getInstance(account).getChat(-peer);
        if (chat == null || !chat.forum) {
            return 0;
        }
        return replyTo != null && replyTo.reply_to_msg_id != 0 ? replyTo.reply_to_msg_id : 1;
    }

    /** Tells the server how far the chat (or its topic) has been read on this device, once, in spite of ghost mode. */
    public static void pushRead(int account, long dialogId, int topicId) {
        MessagesController controller = MessagesController.getInstance(account);
        if (topicId != 0) {
            TLRPC.TL_forumTopic topic = controller.getTopicsController().findTopic(-dialogId, topicId);
            if (topic != null && topic.read_inbox_max_id > 0) {
                TLRPC.TL_messages_readDiscussion request = new TLRPC.TL_messages_readDiscussion();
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

    /** "Read until here": a receipt up to {@code maxId} only. */
    public static void pushRead(int account, long dialogId, int maxId, Runnable done) {
        MessagesController controller = MessagesController.getInstance(account);
        TLObject request;
        TLRPC.InputPeer peer = controller.getInputPeer(dialogId);
        if (peer instanceof TLRPC.TL_inputPeerChannel) {
            TLRPC.TL_channels_readHistory channel = new TLRPC.TL_channels_readHistory();
            channel.channel = controller.getInputChannel(-dialogId);
            channel.max_id = maxId;
            request = channel;
        } else {
            TLRPC.TL_messages_readHistory history = new TLRPC.TL_messages_readHistory();
            history.peer = peer;
            history.max_id = maxId;
            request = history;
        }
        allowed.add(request);
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof TLRPC.TL_messages_affectedMessages) {
                TLRPC.TL_messages_affectedMessages affected = (TLRPC.TL_messages_affectedMessages) response;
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
            TLRPC.TL_channels_readMessageContents request = new TLRPC.TL_channels_readMessageContents();
            request.channel = controller.getInputChannel(-dialogId);
            request.id.add(mid);
            send(account, request);
        } else {
            TLRPC.TL_messages_readMessageContents request = new TLRPC.TL_messages_readMessageContents();
            request.id.add(mid);
            allowed.add(request);
            ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
                if (response instanceof TLRPC.TL_messages_affectedMessages) {
                    TLRPC.TL_messages_affectedMessages affected = (TLRPC.TL_messages_affectedMessages) response;
                    controller.processNewDifferenceParams(-1, affected.pts, -1, affected.pts_count);
                }
            });
        }
    }

    private static void send(int account, TLObject request) {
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
        TL_account.updateStatus request = new TL_account.updateStatus();
        request.offline = true;
        send(account, request);
    }

    /** Asks the server how it shows the account, and answers "offline" when it is online. */
    private static void checkOwnStatus(int account) {
        TLRPC.TL_users_getUsers request = new TLRPC.TL_users_getUsers();
        request.id.add(new TLRPC.TL_inputUserSelf());
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof Vector && !((Vector) response).objects.isEmpty()) {
                Object user = ((Vector) response).objects.get(0);
                if (user instanceof TLRPC.User && ((TLRPC.User) user).status instanceof TLRPC.TL_userStatusOnline
                    && ((TLRPC.User) user).status.expires > ConnectionsManager.getInstance(account).getCurrentTime() + 2) {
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
