package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.BotGuardHelper;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.MessagesController;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.AlertsCreator;
import org.telegram.ui.Components.JoinGroupAlert;

/** A private chat looked at through its invite link is joined through the link: the server refuses its id. */
public class AstraPeek {
    public static void join(ChatActivity chat, String hash, Runnable done) {
        int account = chat.getCurrentAccount();
        MessagesController controller = MessagesController.getInstance(account);
        TLRPC.TL_messages_importChatInvite request = new TLRPC.TL_messages_importChatInvite();
        request.hash = hash;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof TLRPC.TL_chatInviteJoinResultOk) {
                controller.processUpdates(((TLRPC.TL_chatInviteJoinResultOk) response).updates, false);
            }
            AndroidUtilities.runOnUIThread(() -> {
                if (response instanceof TLRPC.TL_chatInviteJoinResultWebView) {
                    TLRPC.TL_chatInviteJoinResultWebView page = (TLRPC.TL_chatInviteJoinResultWebView) response;
                    controller.putUsers(page.users, false);
                    BotGuardHelper.getInstance(account).openGuardBotWebApp(chat.getDialogId(), page.bot_id, page.query_id);
                } else if (error != null && chat.getParentActivity() != null) {
                    TLRPC.Chat current = chat.getCurrentChat();
                    if ("INVITE_REQUEST_SENT".equals(error.text)) {
                        JoinGroupAlert.showBulletin(chat.getParentActivity(), chat, ChatObject.isChannel(current) && !current.megagroup);
                    } else {
                        AlertsCreator.processError(account, error, chat, request);
                    }
                }
                done.run();
            });
        }, ConnectionsManager.RequestFlagFailOnServerErrors);
    }
}
