package org.astragram;

import org.telegram.messenger.MessageObject;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ChatActivity;

import java.util.ArrayList;
import java.util.Collections;

/** A double tap on a message does what Settings → AstraGram → Chats chose instead of the quick reaction. */
public class AstraDoubleTap {
    private static final int REPLY = 1;
    private static final int COPY = 2;
    private static final int FORWARD = 3;
    private static final int SAVE = 4;
    private static final int EDIT = 5;

    public static boolean available(MessageObject message) {
        return message != null && message.messageOwner != null && !message.isDateObject && !message.isSending() && !message.isSponsored() && message.getId() > 0;
    }

    public static void run(ChatActivity chat, MessageObject message) {
        if (!available(message)) {
            return;
        }
        int action = AstraConfig.doubleTapAction;
        MessageObject.GroupedMessages group = chat.astraGroup(message);
        MessageObject withText = group != null && group.captionMessage != null ? group.captionMessage : message;
        boolean deleted = AstraDeleted.isDeleted(message);
        boolean forwards = message.canForwardMessage() && !chat.isPeerNoForwards() && !chat.isSecretChat() && !chat.isInScheduleMode();
        switch (action) {
            case REPLY:
            case EDIT:
                // A message kept as deleted is not on the server: it can be neither answered nor edited.
                if (deleted) {
                    return;
                }
                if (action == EDIT && withText.canEditMessage(chat.getCurrentChat()) && message.type != MessageObject.TYPE_POLL) {
                    chat.astraOption(withText, ChatActivity.OPTION_EDIT);
                } else if (!chat.isInScheduleMode()) {
                    chat.astraOption(message, ChatActivity.OPTION_REPLY);
                }
                break;
            case COPY:
                String text = withText.messageOwner.message;
                if (text != null && !text.isEmpty() && !AstraCopy.blocked(message.messageOwner) && !chat.isPeerNoForwards()) {
                    AstraUI.copy(chat, text);
                }
                break;
            case FORWARD:
                if (forwards) {
                    chat.astraOption(message, ChatActivity.OPTION_FORWARD);
                }
                break;
            case SAVE:
                if (forwards) {
                    int account = message.currentAccount;
                    ArrayList<MessageObject> messages = group != null ? new ArrayList<>(group.messages) : new ArrayList<>(Collections.singletonList(message));
                    SendMessagesHelper.getInstance(account).sendMessage(messages, UserConfig.getInstance(account).getClientUserId(), false, false, true, 0, 0);
                    AstraUI.done(chat, AstraStrings.savedToSavedMessages());
                }
                break;
        }
    }
}
