package org.astragram;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.net.Uri;
import android.text.TextUtils;
import android.view.View;

import androidx.core.content.FileProvider;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;

import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;

/** AstraGram's part of the message menu. */
public class AstraMessageMenu {
    private static final int EDIT_HISTORY = 9001;
    private static final int MORE = 9002;
    private static final int AI = 9003;
    private static final int SECOND_BOTTOM = 9004;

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

    public static void fill(ChatActivity chat, MessageObject message, boolean isProtected, ArrayList<Integer> icons, ArrayList<CharSequence> items, ArrayList<Integer> options) {
        if (message == null || message.isSponsored() || message.scheduled || chat.getParentActivity() == null || chat.getChatMode() != 0 && chat.getChatMode() != ChatActivity.MODE_PINNED && chat.getChatMode() != ChatActivity.MODE_SAVED) {
            return;
        }
        if (AstraDoubleBottom.secret(message.messageOwner.message) != null) {
            items.add(0, AstraStrings.doubleBottomRead());
            icons.add(0, R.drawable.msg_views);
            options.add(0, SECOND_BOTTOM);
        }
        if (message.getId() <= 0 || message.messageOwner.action != null && !(message.messageOwner.action instanceof TLRPC.TL_messageActionEmpty)) {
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
            case SECOND_BOTTOM:
                AstraDoubleBottom.show(chat, message);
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
        return message.messageOwner.noforwards && !AstraConfig.removeCopyRestrictions || chat.getMessagesController().isPeerNoForwards(message.getDialogId());
    }

    private static ArrayList<Row> more(ChatActivity chat, MessageObject message, MessageObject withText, ArrayList<MessageObject> messages) {
        ArrayList<Row> rows = new ArrayList<>();
        final int account = message.currentAccount;
        final long dialogId = message.getDialogId();
        final String text = withText.messageOwner.message;
        final boolean isProtected = isProtected(chat, message);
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
        if (!TextUtils.isEmpty(text) && !AstraMedia.has(message)) {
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
        if (!DialogObject.isUserDialog(dialogId) && message.getFromChatId() != 0) {
            rows.add(new Row(AstraStrings.allMessagesFromUser(), R.drawable.msg_search, () -> chat.astraSearchFrom(message)));
        }
        if (!message.isOut() && !deleted) {
            rows.add(new Row(AstraStrings.readUntil(), R.drawable.msg_markread, () -> AstraGhost.pushRead(account, dialogId, message.getId(), () -> AstraUI.done(chat, AstraStrings.readUntilDone()))));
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
                AstraHistory.recent(account, dialogId, chat.astraThreadId(), 3000, list -> callback.run(AstraHistory.statistics(list) + "\n\n────────\n\n" + AstraHistory.transcript(list), null)))));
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
                rows.add(new Row((String) action[1], (Integer) action[2], () -> AstraTextActivity.load(chat, (String) action[1], callback -> AstraAI.complete(((AstraAI.Action) action[0]).prompt(), text, callback))));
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
                AstraHistory.recent(message.currentAccount, message.getDialogId(), chat.astraThreadId(), 100, list -> AstraAI.complete(((AstraAI.Action) action[0]).prompt(), AstraHistory.transcript(list), callback)))));
        }
        return rows;
    }

    static void send(ChatActivity chat, String text) {
        SendMessagesHelper.getInstance(chat.getCurrentAccount()).sendMessage(SendMessagesHelper.SendMessageParams.of(text, chat.getDialogId(), chat.getThreadMessage(), chat.getThreadMessage(), null, true, null, null, null, true, 0, 0, null, false));
    }

    private static Uri uri(File file) {
        return FileProvider.getUriForFile(ApplicationLoader.applicationContext, ApplicationLoader.getApplicationId() + ".provider", file);
    }

    private static void copyPhoto(ChatActivity chat, File file) {
        if (file == null) {
            return;
        }
        try {
            ClipboardManager clipboard = (ClipboardManager) ApplicationLoader.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE);
            clipboard.setPrimaryClip(ClipData.newUri(ApplicationLoader.applicationContext.getContentResolver(), "photo", uri(file)));
            AstraUI.done(chat, AstraStrings.copied());
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    static void saveMedia(org.telegram.ui.ActionBar.BaseFragment chat, MessageObject message) {
        AstraMedia.file(message, file -> {
            Activity activity = chat.getParentActivity();
            if (file == null || activity == null) {
                AstraUI.toast(chat, AstraStrings.t("Файл больше недоступен", "The file is no longer available"));
                return;
            }
            boolean video = message.isVideo() || message.isRoundVideo();
            MediaController.saveFile(file.getPath(), activity, message.isPhoto() ? 0 : video ? 1 : 2, message.isPhoto() || video ? null : message.isVoice() ? "voice.ogg" : file.getName(), message.getMimeType(), saved -> AstraUI.done(chat, AstraStrings.t("Сохранено", "Saved")));
        });
    }

    private static void shot(ChatActivity chat, MessageObject message) {
        View cell = chat.astraCell(message.getId());
        Activity activity = chat.getParentActivity();
        if (cell == null || activity == null || cell.getHeight() == 0) {
            return;
        }
        try {
            Bitmap bitmap = Bitmap.createBitmap(cell.getWidth(), cell.getHeight(), Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(bitmap);
            canvas.drawColor(Theme.getColor(Theme.key_windowBackgroundWhite, chat.getResourceProvider()) | 0xff000000);
            cell.draw(canvas);
            File directory = new File(ApplicationLoader.applicationContext.getCacheDir(), "sharing");
            directory.mkdirs();
            File file = new File(directory, "message.png");
            try (FileOutputStream output = new FileOutputStream(file)) {
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, output);
            }
            activity.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri(file)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), AstraStrings.messageShot()));
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static void showEdits(ChatActivity chat, MessageObject message) {
        AstraDeleted.loadEdits(message.currentAccount, message.getDialogId(), message.getId(), entries -> {
            if (entries.isEmpty()) {
                AstraUI.message(chat.getParentActivity(), AstraStrings.editHistory(), AstraStrings.noEditHistory());
                return;
            }
            StringBuilder text = new StringBuilder();
            for (int i = 0; i < entries.size(); i++) {
                AstraDeleted.Entry entry = entries.get(i);
                text.append(i == 0 ? AstraStrings.originalVersion() : AstraStrings.detailsEdited()).append(" · ").append(LocaleController.formatDateTime(entry.date, true)).append("\n").append(entry.text).append("\n\n");
            }
            text.append(AstraStrings.currentVersion()).append(" · ").append(LocaleController.formatDateTime(message.messageOwner.edit_date, true)).append("\n").append(message.messageOwner.message);
            chat.presentFragment(new AstraTextActivity(AstraStrings.editHistory(), text));
        });
    }
}
