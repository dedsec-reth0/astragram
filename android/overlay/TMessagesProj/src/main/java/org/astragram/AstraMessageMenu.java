package org.astragram;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.RectF;
import android.net.Uri;
import android.text.TextUtils;
import android.view.View;
import android.widget.FrameLayout;

import androidx.core.content.FileProvider;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.BulletinFactory;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Locale;

/** AstraGram's part of the message menu. */
public class AstraMessageMenu {
    private static final int EDIT_HISTORY = 9001;
    private static final int MORE = 9002;
    private static final int AI = 9003;
    private static final int SECOND_BOTTOM = 9004;
    private static final int TAKE_BACK = 9005;

    private static class Row {
        final CharSequence title;
        final int icon;
        final Runnable action;

        Row(CharSequence title, int icon, Runnable action) {
            this.title = title;
            this.icon = icon;
            this.action = action;
        }
    }

    private static final java.util.List<Integer> IMPOSSIBLE = java.util.Arrays.asList(ChatActivity.OPTION_REPLY, ChatActivity.OPTION_PIN, ChatActivity.OPTION_UNPIN,
        ChatActivity.OPTION_EDIT, ChatActivity.OPTION_EDIT_TODO, ChatActivity.OPTION_ADD_TO_TODO, ChatActivity.OPTION_EDIT_PRICE, ChatActivity.OPTION_REPORT_CHAT);

    public static void fill(ChatActivity chat, MessageObject message, boolean isProtected, ArrayList<Integer> icons, ArrayList<CharSequence> items, ArrayList<Integer> options) {
        if (message == null || message.isSponsored() || message.scheduled || chat.getParentActivity() == null || chat.getChatMode() != 0 && chat.getChatMode() != ChatActivity.MODE_PINNED && chat.getChatMode() != ChatActivity.MODE_SAVED) {
            return;
        }
        if (AstraDeleted.isDeleted(message) || AstraMarks.hasDeleted(chat.astraGroup(message))) {
            // It is on this device only: there is nothing to answer, pin, change or report on the server.
            for (int i = options.size() - 1; i >= 0; i--) {
                if (IMPOSSIBLE.contains(options.get(i))) {
                    options.remove(i);
                    items.remove(i);
                    icons.remove(i);
                }
            }
        }
        if (AstraDoubleBottom.secret(message.messageOwner.message) != null) {
            items.add(0, AstraStrings.doubleBottomRead());
            icons.add(0, R.drawable.msg_views);
            options.add(0, SECOND_BOTTOM);
        }
        if (message.getId() <= 0) {
            return;
        }
        if (isService(message)) {
            if (givenGift(message) != null) {
                items.add(AstraStrings.t("Забрать подарок", "Take the Gift Back"));
                icons.add(R.drawable.msg_delete);
                options.add(TAKE_BACK);
            }
            if (!DialogObject.isEncryptedDialog(message.getDialogId())) {
                items.add(AstraStrings.messageMenu());
                icons.add(R.drawable.msg_customize);
                options.add(MORE);
            }
            return;
        }
        if (message.messageOwner.edit_date != 0 && !message.messageOwner.edit_hide) {
            items.add(AstraStrings.editHistory());
            icons.add(R.drawable.msg_edit);
            options.add(EDIT_HISTORY);
        }
        if (DialogObject.isEncryptedDialog(message.getDialogId())) {
            return;
        }
        items.add(AstraStrings.messageMenu());
        icons.add(R.drawable.msg_customize);
        options.add(MORE);
        if (!isProtected) {
            items.add(AstraStrings.aiMenu());
            icons.add(R.drawable.msg_translate);
            options.add(AI);
        }
    }

    private static AstraGifts.Entry givenGift(MessageObject message) {
        return !message.isOut() || !AstraGiftMessages.isGiftCard(message.messageOwner) || message.getDialogId() == UserConfig.getInstance(message.currentAccount).getClientUserId() ? null
            : AstraGifts.given(message.currentAccount, message.getDialogId(), ((TLGen_MessageAction_messageActionStarGift) message.messageOwner.action).gift.id, message.messageOwner.date);
    }

    private static boolean isService(MessageObject message) {
        return message.messageOwner.action != null && !(message.messageOwner.action instanceof TLGen_MessageAction_messageActionEmpty);
    }

    public static boolean run(ChatActivity chat, int option, MessageObject message) {
        MessageObject.GroupedMessages group = chat.astraGroup(message);
        ArrayList<MessageObject> messages = new ArrayList<>();
        if (group != null && !group.messages.isEmpty()) {
            messages.addAll(group.messages);
        } else {
            messages.add(message);
        }
        MessageObject withText = message;
        for (MessageObject object : messages) {
            if (!TextUtils.isEmpty(object.messageOwner.message)) {
                withText = object;
                break;
            }
        }
        switch (option) {
            case EDIT_HISTORY:
                showEdits(chat, withText);
                return true;
            case MORE:
                show(chat, AstraStrings.messageMenu(), more(chat, message, withText, messages));
                return true;
            case AI:
                show(chat, AstraStrings.aiMenu(), ai(chat, message, withText));
                return true;
            case TAKE_BACK:
                AstraGifts.Entry given = givenGift(message);
                if (given != null) {
                    AstraGiftSheet.takeBack(chat, message.getDialogId(), given);
                }
                return true;
            case SECOND_BOTTOM:
                AstraDoubleBottom.show(chat, message, !isProtected(chat, message));
                return true;
        }
        return false;
    }

    private static void show(ChatActivity chat, CharSequence title, ArrayList<Row> rows) {
        CharSequence[] titles = new CharSequence[rows.size()];
        int[] icons = new int[rows.size()];
        for (int i = 0; i < titles.length; i++) {
            titles[i] = rows.get(i).title;
            icons[i] = rows.get(i).icon;
        }
        chat.showDialog(new AlertDialog.Builder(chat.getParentActivity(), chat.getResourceProvider())
            .setTitle(title)
            .setItems(titles, icons, (dialog, which) -> rows.get(which).action.run())
            .create());
    }

    private static boolean isProtected(ChatActivity chat, MessageObject message) {
        return AstraCopy.blocked(message.messageOwner) || chat.getMessagesController().isPeerNoForwards(message.getDialogId());
    }

    private static ArrayList<Row> more(ChatActivity chat, MessageObject message, MessageObject withText, ArrayList<MessageObject> messages) {
        ArrayList<Row> rows = new ArrayList<>();
        final int account = message.currentAccount;
        final long dialogId = message.getDialogId();
        final String text = withText.messageOwner.message;
        final boolean isProtected = isProtected(chat, message) || isService(message);
        final boolean secretMedia = message.messageOwner.media != null && message.messageOwner.media.ttl_seconds != 0;
        final boolean deleted = AstraDeleted.isDeleted(message);
        rows.add(new Row(AstraStrings.messageDetails(), R.drawable.msg_info, () -> {
            String details = AstraMessageDetails.text(message);
            chat.showDialog(new AlertDialog.Builder(chat.getParentActivity(), chat.getResourceProvider())
                .setTitle(AstraStrings.messageDetails())
                .setMessage(details)
                .setPositiveButton(LocaleController.getString(R.string.OK), null)
                .setNegativeButton(LocaleController.getString(R.string.Copy), (dialog, which) -> AstraUI.copy(chat, details))
                .create());
        }));
        if (!TextUtils.isEmpty(text) && !AstraMedia.isFile(message)) {
            rows.add(new Row(AstraStrings.repeatMessage(), R.drawable.msg_retry, () -> send(chat, text)));
        }
        if (!TextUtils.isEmpty(text) && !isProtected) {
            rows.add(new Row(AstraStrings.copyPlain(), R.drawable.msg_copy, () -> AstraUI.copy(chat, text)));
        }
        if (dialogId != UserConfig.getInstance(account).getClientUserId() && !isProtected && !deleted && !secretMedia) {
            rows.add(new Row(AstraStrings.saveToSavedMessages(), R.drawable.msg_saved, () -> {
                SendMessagesHelper.getInstance(account).sendMessage(messages, UserConfig.getInstance(account).getClientUserId(), false, false, true, 0, 0);
                AstraUI.done(chat, AstraStrings.savedToSavedMessages());
            }));
        }
        if (message.isPhoto() && !isProtected) {
            rows.add(new Row(AstraStrings.copyPhoto(), R.drawable.msg_gallery, () -> AstraMedia.file(message, file -> copyPhoto(chat, file))));
        }
        if (AstraConfig.soundpadInCalls && !isProtected && !secretMedia && (message.isVoice() || message.isRoundVideo() || message.isMusic())) {
            rows.add(new Row(AstraStrings.soundpadAdd(), R.drawable.msg_tone_add, () -> AstraSoundpad.askAndAdd(chat, message)));
        }
        if (!DialogObject.isUserDialog(dialogId) && message.getFromChatId() != 0 && !isService(message)) {
            rows.add(new Row(AstraStrings.allMessagesFromUser(), R.drawable.msg_search, () -> chat.astraSearchFrom(message)));
        }
        if (!message.isOut() && !deleted) {
            rows.add(new Row(AstraStrings.readUntil(), R.drawable.msg_markread, () -> AstraGhost.readUntil(account, dialogId, chat.astraThreadId(), message.getId(), () -> AstraUI.done(chat, AstraStrings.readUntilDone()))));
        }
        if (AstraMedia.has(message) && !message.isOut() && secretMedia) {
            rows.add(new Row(AstraStrings.saveMedia(), R.drawable.msg_download, () -> saveMedia(chat, message)));
            if (AstraConfig.keepSelfDestructingMedia) {
                rows.add(new Row(AstraStrings.burnNow(), R.drawable.msg_autodelete, () -> {
                    AstraKeptMedia.burn(account, message);
                    AstraUI.done(chat, AstraStrings.burnDone());
                }));
            }
        }
        if (!isProtected) {
            rows.add(new Row(AstraStrings.messageShot(), R.drawable.msg_photos, () -> shot(chat, message)));
            if (message.isPhoto()) {
                rows.add(new Row(AstraStrings.ocr(), R.drawable.msg_text_outlined, () -> AstraTextActivity.load(chat, AstraStrings.ocr(), callback -> AstraMedia.file(message, file -> AstraOCR.recognize(file, callback)))));
            }
            rows.add(new Row(AstraStrings.exportChat(), R.drawable.msg_stats, () -> AstraTextActivity.load(chat, AstraStrings.exportChatTitle(), callback ->
                AstraHistory.recent(account, dialogId, chat.astraThreadId(), 3000, (list, error) -> {
                    if (list.isEmpty()) {
                        callback.run(error == null ? "" : null, error);
                    } else {
                        callback.run((error == null ? "" : error + "\n\n") + AstraHistory.statistics(list) + "\n\n────────\n\n" + AstraHistory.transcript(list), null);
                    }
                }))));
        }
        rows.add(new Row(AstraStrings.hideMessage(), R.drawable.msg_archive_hide, () -> {
            ArrayList<Integer> ids = new ArrayList<>();
            for (MessageObject object : messages) {
                ids.add(object.getId());
            }
            AstraMessageFilter.hide(account, dialogId, ids);
            AstraUI.done(chat, AstraStrings.hiddenDone());
        }));
        return rows;
    }

    private static ArrayList<Row> ai(ChatActivity chat, MessageObject message, MessageObject withText) {
        ArrayList<Row> rows = new ArrayList<>();
        String text = withText.messageOwner.message;
        if (!TextUtils.isEmpty(text)) {
            Object[][] actions = {
                {AstraAI.Action.TRANSLATE, AstraStrings.aiTranslate(), R.drawable.msg_translate},
                {AstraAI.Action.SUMMARIZE, AstraStrings.aiSummarize(), R.drawable.msg_list},
                {AstraAI.Action.EXPLAIN, AstraStrings.aiExplain(), R.drawable.msg_help},
                {AstraAI.Action.REPLY, AstraStrings.aiReply(), R.drawable.menu_reply},
                {AstraAI.Action.IMPROVE, AstraStrings.aiImprove(), R.drawable.msg_edit},
                {AstraAI.Action.FORMAL, AstraStrings.aiFormal(), R.drawable.msg_work},
                {AstraAI.Action.FRIENDLY, AstraStrings.aiFriendly(), R.drawable.msg_emoji_smiles}
            };
            for (Object[] action : actions) {
                rows.add(new Row((String) action[1], (Integer) action[2], () -> AstraTextActivity.load(chat, (String) action[1], callback -> rewrite(message.currentAccount, (AstraAI.Action) action[0], withText, callback))));
            }
        }
        if (message.isVoice() || message.isRoundVideo()) {
            rows.add(new Row(AstraStrings.aiTranscribe(), R.drawable.msg_voiceshare, () -> AstraTextActivity.load(chat, AstraStrings.aiTranscribe(), callback -> AstraMedia.file(message, file -> {
                if (file == null) {
                    callback.run(null, AstraStrings.t("Не удалось загрузить файл", "The file could not be downloaded"));
                } else {
                    AstraAI.transcribe(file, message.isRoundVideo(), callback);
                }
            }))));
        }
        Object[][] actions = {{AstraAI.Action.CHAT_SUMMARY, AstraStrings.aiChatSummary(), R.drawable.msg_msgbubble3}, {AstraAI.Action.ACTION_POINTS, AstraStrings.aiActionPoints(), R.drawable.msg_select}};
        for (Object[] action : actions) {
            rows.add(new Row((String) action[1], (Integer) action[2], () -> AstraTextActivity.load(chat, (String) action[1], callback ->
                AstraHistory.recent(message.currentAccount, message.getDialogId(), chat.astraThreadId(), 100, (list, error) -> {
                    if (list.isEmpty()) {
                        callback.run(error == null ? "" : null, error);
                        return;
                    }
                    if (error != null) {
                        AstraUI.toast(error);
                    }
                    AstraAI.complete(((AstraAI.Action) action[0]).prompt(), AstraHistory.transcript(list), callback);
                }))));
        }
        return rows;
    }

    /** Telegram's own AI does what it can; an error of it, its limit too, leaves the text to AstraGram's. */
    private static void rewrite(int account, AstraAI.Action action, MessageObject message, AstraAI.Callback callback) {
        String text = message.messageOwner.message;
        Runnable own = () -> AstraAI.complete(action.prompt(), text, callback);
        if (action != AstraAI.Action.IMPROVE && action != AstraAI.Action.FORMAL && action != AstraAI.Action.FRIENDLY) {
            own.run();
            return;
        }
        TLMethod_messages_composeMessageWithAI request = new TLMethod_messages_composeMessageWithAI();
        request.text = new TLRPC.TL_textWithEntities();
        request.text.text = text;
        if (action == AstraAI.Action.IMPROVE) {
            request.proofread = true;
        } else {
            TLGen_InputAiComposeTone_inputAiComposeToneSingleUse tone = new TLGen_InputAiComposeTone_inputAiComposeToneSingleUse();
            tone.custom_prompt = action == AstraAI.Action.FORMAL ? "Rewrite the text in a polite, formal tone, keeping its meaning and language." : "Rewrite the text in a warm, friendly, casual tone, keeping its meaning and language.";
            request.tone = tone;
        }
        ConnectionsManager.getInstance(account).sendRequestTyped(request, AndroidUtilities::runOnUIThread, (response, error) -> {
            if (response != null && response.result_text != null && !TextUtils.isEmpty(response.result_text.text)) {
                callback.run(response.result_text.text, null);
            } else {
                own.run();
            }
        });
    }

    static void send(ChatActivity chat, String text) {
        SendMessagesHelper.getInstance(chat.getCurrentAccount()).sendMessage(SendMessagesHelper.SendMessageParams.of(text, chat.getDialogId(), chat.getThreadMessage(), chat.getThreadMessage(), null, true, null, null, null, true, 0, 0, null, false));
    }

    static Uri uri(File file) {
        return FileProvider.getUriForFile(ApplicationLoader.applicationContext, ApplicationLoader.getApplicationId() + ".provider", file);
    }

    private static void copyPhoto(ChatActivity chat, File file) {
        if (file == null) {
            return;
        }
        try {
            ClipboardManager clipboard = (ClipboardManager) ApplicationLoader.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE);
            AstraClipboard.set(clipboard, ClipData.newUri(ApplicationLoader.applicationContext.getContentResolver(), "photo", uri(file)));
            AstraUI.done(chat, AstraStrings.copied());
        } catch (Throwable e) {
            FileLog.e(e);
            AstraUI.toast(chat, AstraStrings.t("Не получилось скопировать", "Could not copy"));
        }
    }

    static void saveMedia(org.telegram.ui.ActionBar.BaseFragment chat, MessageObject message) {
        saveMedia(chat.getParentActivity(), message, saved -> {
            if (saved) {
                AstraUI.done(chat, AstraStrings.t("Сохранено", "Saved"));
            } else {
                AstraUI.toast(chat, AstraStrings.t("Файл больше недоступен", "The file is no longer available"));
            }
        });
    }

    /** Whether the viewer of disappearing media offers to save it. */
    public static boolean canSaveFromViewer(MessageObject message) {
        return message != null && !message.isOut() && !DialogObject.isEncryptedDialog(message.getDialogId()) && AstraMedia.has(message);
    }

    /** Its notes are drawn in the viewer, which is a window above the chat's. */
    public static void saveFromViewer(Activity activity, FrameLayout viewer, View button, MessageObject message) {
        if (!canSaveFromViewer(message)) {
            return;
        }
        button.setEnabled(false);
        saveMedia(activity, message, saved -> {
            button.setEnabled(true);
            BulletinFactory.of(viewer, null).createSimpleBulletin(saved ? R.raw.contact_check : R.raw.info, saved ? AstraStrings.t("Сохранено", "Saved") : AstraStrings.t("Файл больше недоступен", "The file is no longer available")).show();
        });
    }

    /** The data a bot gets when its inline button is pressed: copied and shown. */
    public static void buttonData(ChatActivity chat, byte[] data) {
        if (data == null || data.length == 0 || chat.getParentActivity() == null) {
            return;
        }
        String text;
        try {
            text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data)).toString();
        } catch (CharacterCodingException e) {
            text = Utilities.bytesToHex(data).toLowerCase(Locale.US);
        }
        AstraClipboard.copy(text);
        chat.showDialog(new AlertDialog.Builder(chat.getParentActivity(), chat.getResourceProvider())
            .setTitle(AstraStrings.t("Данные кнопки", "Button Data"))
            .setMessage(text)
            .setPositiveButton(LocaleController.getString(R.string.OK), null)
            .create());
    }

    private static void saveMedia(Activity activity, MessageObject message, Utilities.Callback<Boolean> done) {
        AstraMedia.file(message, file -> {
            if (file == null || activity == null) {
                done.run(false);
                return;
            }
            boolean video = message.isVideo() || message.isRoundVideo();
            MediaController.saveFile(file.getPath(), activity, message.isPhoto() ? 0 : video ? 1 : 2, message.isPhoto() || video ? null : message.isVoice() ? "voice.ogg" : file.getName(), message.getMimeType(), saved -> done.run(true));
        });
    }

    private static void shot(ChatActivity chat, MessageObject message) {
        ArrayList<MessageObject> messages = new ArrayList<>();
        MessageObject.GroupedMessages group = chat.astraGroup(message);
        if (group != null) {
            messages.addAll(group.messages);
        } else {
            messages.add(message);
        }
        RectF bounds = new RectF();
        for (MessageObject object : messages) {
            View cell = chat.astraCell(object.getId());
            if (cell != null && cell.getHeight() != 0) {
                bounds.union(new RectF(cell.getX(), cell.getY(), cell.getX() + cell.getWidth(), cell.getY() + cell.getHeight()));
            }
        }
        Activity activity = chat.getParentActivity();
        if (bounds.isEmpty() || activity == null) {
            return;
        }
        try {
            Bitmap bitmap = Bitmap.createBitmap((int) Math.ceil(bounds.width()), (int) Math.ceil(bounds.height()), Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(bitmap);
            canvas.drawColor(Theme.getColor(Theme.key_windowBackgroundWhite, chat.getResourceProvider()) | 0xff000000);
            canvas.translate(-bounds.left, -bounds.top);
            chat.astraDraw(canvas, bounds);
            File directory = new File(ApplicationLoader.applicationContext.getCacheDir(), "sharing");
            directory.mkdirs();
            File file = new File(directory, "message.png");
            try (FileOutputStream output = new FileOutputStream(file)) {
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, output);
            }
            activity.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri(file)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), AstraStrings.messageShot()));
        } catch (Throwable e) {
            FileLog.e(e);
            AstraUI.toast(chat, AstraStrings.t("Не получилось сделать снимок сообщения", "Could not take a picture of the message"));
        }
    }

    private static void showEdits(ChatActivity chat, MessageObject message) {
        chat.presentFragment(new AstraEditHistory(message));
    }
}
