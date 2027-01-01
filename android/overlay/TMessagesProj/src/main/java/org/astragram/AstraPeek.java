package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.BotGuardHelper;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.MessagesController;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tlgen.*;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.AlertsCreator;
import org.telegram.ui.Components.JoinGroupAlert;

/** A private chat looked at through its invite link is joined through the link: the server refuses its id. */
public class AstraPeek {
    public static void join(ChatActivity chat, String hash, Runnable done) {
        int account = chat.getCurrentAccount();
        MessagesController controller = MessagesController.getInstance(account);
        TLMethod_messages_importChatInvite request = new TLMethod_messages_importChatInvite();
        request.hash = hash;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> {
            if (response instanceof TLGen_messages_ChatInviteJoinResult_chatInviteJoinResultOk) {
                controller.processUpdates(((TLGen_messages_ChatInviteJoinResult_chatInviteJoinResultOk) response).updates, false);
            }
            AndroidUtilities.runOnUIThread(() -> {
                if (response instanceof TLGen_messages_ChatInviteJoinResult_chatInviteJoinResultWebView) {
                    TLGen_messages_ChatInviteJoinResult_chatInviteJoinResultWebView page = (TLGen_messages_ChatInviteJoinResult_chatInviteJoinResultWebView) response;
                    controller.putUsers(page.users, false);
                    BotGuardHelper.getInstance(account).openGuardBotWebApp(chat.getDialogId(), page.bot_id, page.query_id);
                } else if (error != null && chat.getParentActivity() != null) {
                    TLGen_Chat current = chat.getCurrentChat();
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
