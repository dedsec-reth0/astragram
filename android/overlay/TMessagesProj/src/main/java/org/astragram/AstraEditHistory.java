package org.astragram;

import android.content.Context;
import android.text.SpannableStringBuilder;
import android.text.TextUtils;
import android.util.TypedValue;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.Emoji;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.time.FastDateFormat;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ActionBar.ThemeBind;
import org.telegram.ui.Cells.TextDetailSettingsCell;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Locale;

/** Every version of a message, the original first. A tap copies one, with its formatting. */
class AstraEditHistory extends AstraPage implements NotificationCenter.NotificationCenterDelegate {
    private final int account;
    private final long dialogId;
    private final int mid;
    private TLRPC.Message current;
    private ArrayList<AstraDeleted.Entry> versions;
    private final ArrayList<TextDetailSettingsCell> cells = new ArrayList<>();

    AstraEditHistory(MessageObject message) {
        account = message.currentAccount;
        dialogId = message.getDialogId();
        mid = message.getId();
        current = message.messageOwner;
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.editHistory();
    }

    @Override
    public boolean onFragmentCreate() {
        NotificationCenter.getInstance(account).addObserver(this, NotificationCenter.astraMessagesChanged);
        NotificationCenter.getInstance(account).addObserver(this, NotificationCenter.replaceMessagesObjects);
        load();
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        NotificationCenter.getInstance(account).removeObserver(this, NotificationCenter.astraMessagesChanged);
        NotificationCenter.getInstance(account).removeObserver(this, NotificationCenter.replaceMessagesObjects);
        super.onFragmentDestroy();
    }

    @Override
    public void didReceivedNotification(int id, int account, Object... args) {
        if ((Long) args[0] != dialogId) {
            return;
        }
        if (id == NotificationCenter.astraMessagesChanged) {
            if (args[1] == null || ((Collection<?>) args[1]).contains(mid)) {
                load();
            }
        } else if (id == NotificationCenter.replaceMessagesObjects) {
            for (Object object : (Collection<?>) args[1]) {
                if (object instanceof MessageObject && ((MessageObject) object).getId() == mid && ((MessageObject) object).messageOwner != null) {
                    current = ((MessageObject) object).messageOwner;
                    load();
                    break;
                }
            }
        }
    }

    private void load() {
        AstraDeleted.loadEdits(account, dialogId, mid, entries -> {
            versions = entries;
            cells.clear();
            update();
        });
    }

    private static String date(int seconds) {
        FastDateFormat time = FastDateFormat.getInstance(LocaleController.is24HourFormat ? "HH:mm:ss" : "h:mm:ss a", Locale.US);
        return LocaleController.getInstance().getFormatterYear().format(seconds * 1000L) + ", " + time.format(seconds * 1000L);
    }

    /** The version, when a later edit replaced its photo, video or file. */
    private MessageObject replaced(TLRPC.Message version) {
        if (version == null || version == current || AstraCopy.blocked(current) || AstraDeleted.mediaId(version) == 0 || AstraDeleted.mediaId(version) == AstraDeleted.mediaId(current)) {
            return null;
        }
        MessageObject object = new MessageObject(account, version, false, false);
        return AstraMedia.has(object) ? object : null;
    }

    private TextDetailSettingsCell cell(Context context, String title, int date, TLRPC.Message message, String plain, boolean divider) {
        String body = message != null && message.message != null ? message.message : plain == null ? "" : plain;
        ArrayList<TLRPC.MessageEntity> entities = message == null ? new ArrayList<>() : message.entities;
        TextDetailSettingsCell cell = new TextDetailSettingsCell(context);
        cell.setMultilineDetail(true);
        TextView value = cell.getValueTextView();
        value.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15);
        value.setLinkTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteLinkText));
        ThemeBind.textColor(value, Theme.key_windowBackgroundWhiteBlackText);
        SpannableStringBuilder shown = new SpannableStringBuilder(body);
        MessageObject.addEntitiesToText(shown, entities, false, false, false, false);
        String kind = AstraDeletedActivity.kind(account, message);
        if (kind != null) {
            shown.insert(0, body.isEmpty() ? kind : kind + " · ");
        }
        cell.setTextAndValue(title + " · " + date(date), Emoji.replaceEmoji(shown, value.getPaint().getFontMetricsInt(), false), divider);
        Runnable copyText = TextUtils.isEmpty(body) ? null : () -> {
            SpannableStringBuilder copy = new SpannableStringBuilder(body);
            MessageObject.addEntitiesToText(copy, entities, false, false, false, false);
            if (AndroidUtilities.addToClipboard(entities.isEmpty() ? body : MessageObject.replaceAnimatedEmoji(copy, entities, value.getPaint().getFontMetricsInt()))) {
                AstraUI.toast(this, AstraStrings.copied(), R.raw.copy);
            }
        };
        MessageObject replaced = replaced(message);
        if (copyText != null || replaced != null) {
            cell.setBackground(Theme.createSelectorDrawable(Theme.getColor(Theme.key_listSelector), Theme.RIPPLE_MASK_ALL));
            cell.setOnClickListener(v -> {
                if (replaced == null) {
                    copyText.run();
                    return;
                }
                CharSequence save = AstraStrings.saveMedia();
                showDialog(new AlertDialog.Builder(getParentActivity()).setItems(copyText == null ? new CharSequence[]{save} : new CharSequence[]{save, AstraStrings.copyText()}, (dialog, which) -> {
                    if (which == 0) {
                        AstraKeptMedia.restore(account, message, () -> AstraMessageMenu.saveMedia(this, replaced));
                    } else {
                        copyText.run();
                    }
                }).create());
            });
        }
        return cell;
    }

    @Override
    protected void rows() {
        if (versions == null || current == null || getContext() == null) {
            return;
        }
        if (cells.isEmpty()) {
            for (int i = 0; i < versions.size(); i++) {
                AstraDeleted.Entry entry = versions.get(i);
                cells.add(cell(getContext(), i == 0 ? AstraStrings.originalVersion() : AstraStrings.t("Версия ", "Version ") + (i + 1), entry.date, entry.message(account), entry.text, true));
            }
            cells.add(cell(getContext(), AstraStrings.currentVersion(), current.edit_date != 0 ? current.edit_date : current.date, current, null, false));
        }
        boolean hasReplaced = false;
        for (AstraDeleted.Entry entry : versions) {
            hasReplaced |= replaced(entry.message(account)) != null;
        }
        for (int i = 0; i < cells.size(); i++) {
            items.add(UItem.asCustom(1 + i, cells.get(i)));
        }
        footer(versions.isEmpty() ? AstraStrings.noEditHistory() : hasReplaced ? AstraStrings.t("Нажмите на версию, чтобы скопировать текст или сохранить заменённый файл.", "Tap a version to copy its text or save the replaced file.") : AstraStrings.t("Нажмите на версию, чтобы скопировать её.", "Tap a version to copy it."));
    }
}
