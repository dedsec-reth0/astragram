package org.astragram;

import android.graphics.Rect;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_keyboard;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Cells.ChatActionCell;
import org.telegram.ui.Cells.ChatMessageCell;
import org.telegram.ui.Cells.DialogCell;
import org.telegram.ui.Cells.GroupCreateUserCell;
import org.telegram.ui.Cells.HintDialogCell;
import org.telegram.ui.Cells.ProfileSearchCell;
import org.telegram.ui.Cells.ShareDialogCell;
import org.telegram.ui.Cells.UserCell;
import org.telegram.ui.LaunchActivity;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;

/** What AstraStudio does for the checks of chats, protection and saved messages; only AstraStudio calls it. */
class AstraStudioChats {
    static boolean run(BaseFragment last, int account, String what) {
        String[] parts = what.split(":", 4);
        try {
            switch (parts[0]) {
                case "rows": // the rows on the screen, whose texts are drawn, go to the log
                    rows(account);
                    return true;
                case "watch": // watch:SECONDS, the same again and again while the screen is moved
                    watch(account, Integer.parseInt(parts[1]) * 5);
                    return true;
                case "late": // late:COMMAND, when the app may be in the background already
                    AndroidUtilities.runOnUIThread(() -> run(last, account, what.substring(5)), 5000);
                    return true;
                case "do": // do:COMMAND|COMMAND, only those of this class
                    for (String each : what.substring(3).split("\\|")) {
                        run(last, account, each);
                    }
                    return true;
                case "market": // the gift market on its own
                    last.presentFragment(org.telegram.ui.Gifts.ResaleGiftsFragment.createMarket(account));
                    return true;
                case "call": // call:true, as if a call were going on
                    AstraStudio.call = parts[1].equals("true");
                    org.telegram.messenger.NotificationCenter.getGlobalInstance().postNotificationName(AstraStudio.call ? org.telegram.messenger.NotificationCenter.didStartedCall : org.telegram.messenger.NotificationCenter.didEndCall);
                    return true;
                case "style": // style:1, messages without bubbles
                    SharedConfig.setMessageStyle(Integer.parseInt(parts[1]));
                    return true;
                case "relock": // the next start asks for the passcode
                    SharedConfig.appLocked = true;
                    SharedConfig.saveConfig();
                    return true;
                case "json": { // json:KEY=VALUE, a list or a text of the settings
                    String[] pair = what.substring(5).split("=", 2);
                    Object value = new JSONArray("[" + pair[1] + "]").get(0);
                    if (value instanceof JSONArray) {
                        ArrayList<Object> list = new ArrayList<>();
                        for (int i = 0; i < ((JSONArray) value).length(); i++) {
                            Object item = ((JSONArray) value).get(i);
                            list.add(item instanceof Number ? (Object) ((Number) item).longValue() : item);
                        }
                        value = list;
                    }
                    AstraConfig.set(pair[0], value);
                    return true;
                }
                case "hidden": // hidden:PERSON,PERSON or nobody
                    AstraHiddenChats.set(account, ids(parts[1]));
                    return true;
                case "passcode": // passcode:CODE:SECOND:PERSON,PERSON, passcode: takes all of it away
                    passcode(account, parts);
                    return true;
                case "new": { // new:PERSON:MESSAGE:TEXT, comes from that person
                    long person = Long.parseLong(parts[1]);
                    receive(account, AstraStudio.message(Integer.parseInt(parts[2]), person, person, parts[3], now()));
                    return true;
                }
                case "voice": // voice:PERSON:MESSAGE:SECONDS, a voice message nobody has listened to
                    voice(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]), Integer.parseInt(parts[3]));
                    return true;
                case "premium": // premium:true, as if the account had Telegram Premium, until the app starts again
                    UserConfig.getInstance(account).getCurrentUser().premium = parts[1].equals("true");
                    return true;
                case "transcribe": // transcribe:MESSAGE, a tap on the button beside a voice message on the screen
                    for (View window : AndroidUtilities.allGlobalViews()) {
                        if (window.isShown() && transcribe(window, Integer.parseInt(parts[1]))) {
                            break;
                        }
                    }
                    return true;
                case "many": // many:PERSON:COUNT unread messages with numbers from 4000
                    many(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]));
                    return true;
                case "album": // album, kinds and protected are followed by PERSON:MESSAGE, the first number of theirs
                    album(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]));
                    return true;
                case "kinds":
                    kinds(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]));
                    return true;
                case "protected":
                    closed(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]));
                    return true;
                case "whole": { // whole:PERSON, nothing of the chat is left on the server
                    long person = Long.parseLong(parts[1]);
                    MessagesStorage storage = MessagesStorage.getInstance(account);
                    storage.getStorageQueue().postRunnable(() -> {
                        try {
                            storage.getDatabase().executeFast("DELETE FROM messages_holes WHERE uid = " + person).stepThis().dispose();
                            storage.getDatabase().executeFast("REPLACE INTO messages_holes VALUES(" + person + ", 1, 1)").stepThis().dispose();
                        } catch (Exception e) {
                            FileLog.e(e);
                        }
                    });
                    return true;
                }
                case "fragment": // fragment:CLASS, a screen made without arguments
                    last.presentFragment((BaseFragment) Class.forName(parts[1]).getDeclaredConstructor().newInstance());
                    return true;
                case "appearance":
                    last.presentFragment(new org.telegram.ui.ThemeActivity(org.telegram.ui.ThemeActivity.THEME_TYPE_BASIC));
                    return true;
                case "nousername": {
                    TLGen_User self = UserConfig.getInstance(account).getCurrentUser();
                    self.username = null;
                    self.flags &= ~8;
                    UserConfig.getInstance(account).saveConfig(true);
                    MessagesController.getInstance(account).putUser(self, false, true);
                    return true;
                }
            }
        } catch (Exception e) {
            Log.e("AstraGram", "studio\t" + what, e);
            return true;
        }
        return false;
    }

    private static int now() {
        return (int) (System.currentTimeMillis() / 1000);
    }

    private static ArrayList<Long> ids(String list) {
        ArrayList<Long> ids = new ArrayList<>();
        for (String id : list.split(",")) {
            if (!id.isEmpty()) {
                ids.add(Long.parseLong(id));
            }
        }
        return ids;
    }

    private static void receive(int account, TLRPC.Message message) {
        TLGen_Update_updateNewMessage update = new TLGen_Update_updateNewMessage();
        update.message = message;
        AstraStudio.update(account, update);
    }

    private static void watch(int account, int times) {
        rows(account);
        if (times > 0) {
            AndroidUtilities.runOnUIThread(() -> watch(account, times - 1), 200);
        }
    }

    private static void rows(int account) {
        StringBuilder found = new StringBuilder();
        for (View view : AndroidUtilities.allGlobalViews()) {
            if (view.isShown()) {
                collect(account, view, found);
            }
        }
        for (String row : found.toString().split("\n")) {
            Log.i("AstraGram", "row\t" + row);
        }
        BaseFragment top = LaunchActivity.getLastFragment();
        Log.i("AstraGram", "rows end\t" + (top == null ? "" : top.getClass().getSimpleName()));
    }

    private static void collect(int account, View view, StringBuilder found) {
        Rect visible = new Rect();
        if (view.getVisibility() != View.VISIBLE || view.getAlpha() == 0 || !view.getGlobalVisibleRect(visible)) {
            return;
        }
        MessageObject message = view instanceof ChatMessageCell ? ((ChatMessageCell) view).getMessageObject() : view instanceof ChatActionCell ? ((ChatActionCell) view).getMessageObject() : null;
        if (message != null && message.messageOwner != null) {
            TLRPC.MessageMedia media = message.messageOwner.media;
            found.append("message\t").append(message.getId()).append('\t').append(visible.centerX()).append('\t').append(visible.centerY()).append('\t')
                .append(AstraDeleted.isDeleted(message) ? "deleted" : "-").append('\t').append(media == null ? "-" : media.getClass().getSimpleName()).append('\t')
                .append(String.valueOf(message.messageText).replace('\n', ' ')).append('\n');
            return;
        }
        long dialog = view instanceof DialogCell ? ((DialogCell) view).getDialogId() : view instanceof ProfileSearchCell ? ((ProfileSearchCell) view).getDialogId() : view instanceof UserCell ? ((UserCell) view).getDialogId()
            : view instanceof HintDialogCell ? ((HintDialogCell) view).getDialogId() : view instanceof ShareDialogCell ? ((ShareDialogCell) view).getCurrentDialog() : 0;
        if (view instanceof GroupCreateUserCell) {
            Object object = ((GroupCreateUserCell) view).getObject();
            dialog = object instanceof TLGen_User ? ((TLGen_User) object).id : object instanceof TLGen_Chat ? -((TLGen_Chat) object).id : 0;
        }
        if (dialog != 0) {
            found.append("chat\t").append(dialog).append('\t').append(visible.centerX()).append('\t').append(visible.centerY()).append('\t').append(view instanceof DialogCell ? unread((DialogCell) view) : 0).append('\t').append(view.getClass().getSimpleName()).append('\t').append(DialogObject.getName(account, dialog)).append('\n');
            if (view instanceof DialogCell) { // what is drawn under the chat's name
                found.append("preview\t").append(dialog).append('\t').append(visible.centerX()).append('\t').append(visible.centerY()).append("\t-\tDialogCell\t").append(preview((DialogCell) view)).append('\n');
            }
        } else if (view instanceof ViewGroup) {
            for (int i = 0; i < ((ViewGroup) view).getChildCount(); i++) {
                collect(account, ((ViewGroup) view).getChildAt(i), found);
            }
        }
    }

    private static String preview(DialogCell cell) {
        try {
            java.lang.reflect.Field field = DialogCell.class.getDeclaredField("messageLayout");
            field.setAccessible(true);
            android.text.Layout layout = (android.text.Layout) field.get(cell);
            return layout == null ? "" : layout.getText().toString().replace('\n', ' ');
        } catch (Exception e) {
            return String.valueOf(e);
        }
    }

    private static int unread(DialogCell cell) {
        try {
            java.lang.reflect.Field field = DialogCell.class.getDeclaredField("unreadCount");
            field.setAccessible(true);
            return field.getInt(cell);
        } catch (Exception e) {
            return -1;
        }
    }

    private static void passcode(int account, String[] parts) throws Exception {
        AstraHiddenChats.removeSecondPasscode();
        SharedConfig.passcodeRetryInMs = 0;
        SharedConfig.badPasscodeTries = 0;
        SharedConfig.passcodeType = SharedConfig.PASSCODE_TYPE_PIN;
        if (parts[1].isEmpty()) {
            SharedConfig.passcodeHash = "";
            SharedConfig.appLocked = false;
        } else {
            byte[] salt = new byte[16], code = parts[1].getBytes(StandardCharsets.UTF_8), bytes = new byte[32 + code.length];
            Utilities.random.nextBytes(salt);
            System.arraycopy(salt, 0, bytes, 0, 16);
            System.arraycopy(code, 0, bytes, 16, code.length);
            System.arraycopy(salt, 0, bytes, 16 + code.length, 16);
            SharedConfig.passcodeSalt = salt;
            SharedConfig.passcodeHash = Utilities.bytesToHex(Utilities.computeSHA256(bytes, 0, bytes.length));
            SharedConfig.allowScreenCapture = true;
            SharedConfig.appLocked = parts.length > 2; // the next start asks for it
            if (parts.length > 3) {
                AstraHiddenChats.setSecondPasscode(parts[2]);
                AstraHiddenChats.setSecondChats(account, ids(parts[3]));
            }
        }
        SharedConfig.saveConfig();
    }

    private static void many(int account, long person, int count) {
        ArrayList<TLRPC.Message> messages = new ArrayList<>();
        for (int i = 0; i < count; i++) {
            messages.add(AstraStudio.message(4000 + i, person, person, "Сообщение " + (i + 1), now() - count + i));
        }
        MessagesStorage.getInstance(account).putMessages(messages, false, true, false, 0, 0, 0);
    }

    /** Three photos that came together. */
    private static void album(int account, long person, int id) {
        for (int i = 0; i < 3; i++) {
            TLRPC.TL_message message = AstraStudio.message(id + i, person, person, i == 0 ? "Фото с прогулки" : "", now());
            TLRPC.TL_messageMediaPhoto photo = new TLRPC.TL_messageMediaPhoto();
            photo.photo = AstraStudio.photo(id + i, now());
            photo.flags = 1;
            message.media = photo;
            message.grouped_id = id;
            message.flags |= 1 << 17;
            receive(account, message);
        }
    }

    /** A message with a button that carries data and a service message. */
    private static boolean transcribe(View view, int id) {
        if (view.getVisibility() != View.VISIBLE) {
            return false;
        }
        if (view instanceof ChatMessageCell) {
            ChatMessageCell cell = (ChatMessageCell) view;
            if (cell.getMessageObject() == null || cell.getMessageObject().getId() != id) {
                return false;
            }
            Log.i("AstraGram", "tapped transcribe " + id + " " + (cell.transcribeButton != null));
            if (cell.transcribeButton != null) {
                cell.transcribeButton.onTap();
            }
            return true;
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                if (transcribe(group.getChildAt(i), id)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static void voice(int account, long person, int id, int seconds) {
        TLRPC.TL_documentAttributeAudio sound = new TLRPC.TL_documentAttributeAudio();
        sound.voice = true;
        sound.duration = seconds;
        sound.waveform = new byte[63];
        java.util.Arrays.fill(sound.waveform, (byte) 0x5A);
        sound.flags = 4;
        TLRPC.TL_document file = new TLRPC.TL_document();
        file.id = id;
        file.file_reference = new byte[0];
        file.mime_type = "audio/ogg";
        file.size = 1000;
        file.date = now();
        file.attributes.add(sound);
        TLRPC.TL_messageMediaDocument media = new TLRPC.TL_messageMediaDocument();
        media.flags = 1;
        media.document = file;
        TLRPC.TL_message message = AstraStudio.message(id, person, person, "", now());
        message.media = media;
        message.media_unread = true;
        receive(account, message);
    }

    private static void kinds(int account, long person, int id) {
        TLRPC.TL_message message = AstraStudio.message(id, person, person, "Выберите билет", now());
        TL_keyboard.TL_inlineButtonTypeCallback callback = new TL_keyboard.TL_inlineButtonTypeCallback();
        callback.data = "ticket_42".getBytes(StandardCharsets.UTF_8);
        TL_keyboard.TL_keyboardInlineButton button = new TL_keyboard.TL_keyboardInlineButton();
        button.text = "Билет 42";
        button.type = callback;
        TL_keyboard.TL_keyboardInlineButtonRow row = new TL_keyboard.TL_keyboardInlineButtonRow();
        row.buttons.add(button);
        TLRPC.TL_replyInlineMarkup markup = new TLRPC.TL_replyInlineMarkup();
        markup.rows.add(row);
        message.reply_markup = markup;
        message.flags |= 64;
        receive(account, message);

        TLRPC.TL_messageService service = new TLRPC.TL_messageService();
        service.id = id + 1;
        service.date = now();
        service.dialog_id = person;
        service.from_id = new TLGen_Peer_peerUser();
        service.from_id.user_id = person;
        service.peer_id = new TLGen_Peer_peerUser();
        service.peer_id.user_id = person;
        service.flags = 256;
        service.action = new TLGen_MessageAction_messageActionContactSignUp();
        receive(account, service);
    }

    /** Protected ones and an ordinary one between them: a single emoji, a link with a preview, ordinary, a text. */
    private static void closed(int account, long person, int id) {
        String[] texts = {"👍", "Афиша: https://example.com/afisha", "Обычное сообщение", "Последнее закрытое"};
        for (int i = 0; i < texts.length; i++) {
            TLRPC.TL_message message = AstraStudio.message(id + i, person, person, texts[i], now());
            if (i != 2) {
                message.noforwards = true;
                message.flags |= 1 << 26;
            }
            if (i == 1) {
                TLRPC.TL_messageEntityUrl url = new TLRPC.TL_messageEntityUrl();
                url.offset = 7;
                url.length = texts[i].length() - 7;
                message.entities.add(url);
                message.flags |= 128;
                TLGen_WebPage_webPage page = new TLGen_WebPage_webPage();
                page.id = id;
                page.url = "https://example.com/afisha";
                page.display_url = "example.com/afisha";
                page.type = "photo";
                page.site_name = "Афиша";
                page.title = "Концерт в парке";
                page.description = "Суббота, 19:00";
                TLRPC.TL_document film = new TLRPC.TL_document();
                film.id = id;
                film.file_reference = new byte[0];
                film.mime_type = "video/mp4";
                film.size = 1000;
                film.date = now();
                TLRPC.TL_documentAttributeVideo video = new TLRPC.TL_documentAttributeVideo();
                video.w = 480;
                video.h = 320;
                film.attributes.add(video);
                film.attributes.add(new TLRPC.TL_documentAttributeAnimated());
                page.document = film;
                page.flags = 1 | 2 | 4 | 8 | 512;
                TLRPC.TL_messageMediaWebPage media = new TLRPC.TL_messageMediaWebPage();
                media.webpage = page;
                message.media = media;
            }
            receive(account, message);
        }
    }
}
