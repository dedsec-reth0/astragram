package org.astragram;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.util.ArrayList;

/** The channel a person put on their own profile, for Telegram's card of a personal channel. */
public class AstraOwnChannel {
    private final int account;
    private final Runnable changed;
    private long asked, resolved;
    private boolean isLoaded;
    public final ArrayList<MessageObject> messages = new ArrayList<>();

    public AstraOwnChannel(int account, Runnable changed) {
        this.account = account;
        this.changed = changed;
    }

    /** Null without one, before it is known, and for a hidden or locked chat. */
    public TLGen_Chat get() {
        JSONObject values = AstraOwn.values(account);
        long id = values.optLong("channelId");
        if (id <= 0 || AstraLock.isLocked(account, -id)) {
            return null;
        }
        TLGen_Chat chat = MessagesController.getInstance(account).getChat(id);
        if (chat == null) {
            if (resolved != id) {
                resolved = id;
                MessagesController.getInstance(account).getUserNameResolver().resolve(values.optString("channelName").replace("@", ""), result -> AndroidUtilities.runOnUIThread(() -> {
                    if (result != null && result == -id) {
                        changed.run();
                    }
                }));
            }
            return null;
        }
        if (asked != id) {
            asked = id;
            isLoaded = false;
            messages.clear();
            load(id);
        }
        return isLoaded && messages.isEmpty() ? null : chat;
    }

    private void load(long id) {
        TLMethod_messages_getHistory request = new TLMethod_messages_getHistory();
        request.peer = MessagesController.getInstance(account).getInputPeer(-id);
        request.limit = 10;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (asked != id) {
                return;
            }
            isLoaded = true;
            if (response instanceof TLGen_messages_Messages) {
                TLGen_messages_Messages result = (TLGen_messages_Messages) response;
                MessagesController.getInstance(account).putUsers(result.users, false);
                MessagesController.getInstance(account).putChats(result.chats, false);
                TLRPC.Message last = null;
                for (TLRPC.Message message : result.messages) {
                    if (message instanceof TLRPC.TL_messageEmpty) {
                        continue;
                    }
                    if (last == null) {
                        last = message;
                    } else if (last.grouped_id == 0 || last.grouped_id != message.grouped_id) {
                        break;
                    }
                    message.dialog_id = -id;
                    messages.add(0, new MessageObject(account, message, false, true));
                }
            }
            changed.run();
        }));
    }
}
