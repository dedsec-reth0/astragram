package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.util.ArrayList;

/** What changed the pinned chats of each account, and a way to bring back the ones that went without the user. */
public class AstraPins {
    public static final String USER = "user";
    public static final String UPDATE = "update";
    static final String RESTORE = "restore";
    static final String PAGE = "page";
    private static final int KEPT = 100;

    private static final String[] source = new String[UserConfig.MAX_ACCOUNT_COUNT];
    private static final long[] sourceTime = new long[UserConfig.MAX_ACCOUNT_COUNT];
    private static final Runnable[] checks = new Runnable[UserConfig.MAX_ACCOUNT_COUNT];

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_pins", Context.MODE_PRIVATE);
    }

    static void start() {
        for (int i = 0; i < UserConfig.MAX_ACCOUNT_COUNT; i++) {
            int account = i;
            checks[i] = () -> check(account);
            NotificationCenter.getInstance(i).addObserver((id, current, args) -> {
                AndroidUtilities.cancelRunOnUIThread(checks[account]);
                AndroidUtilities.runOnUIThread(checks[account], 1500);
            }, NotificationCenter.dialogsNeedReload);
        }
    }

    /** Told by Telegram's code just before it changes the pins, from any thread. */
    public static void changing(int account, String by) {
        source[account] = by;
        sourceTime[account] = System.currentTimeMillis();
    }

    private static String key(int account, int folder, String what) {
        return UserConfig.getInstance(account).getClientUserId() + "_" + folder + "_" + what;
    }

    private static ArrayList<Long> pinned(int account, int folder) {
        ArrayList<Long> result = new ArrayList<>();
        // Of all chats, hidden ones too: hiding a pinned chat does not unpin it.
        ArrayList<TLGen_Dialog> pinned = new ArrayList<>();
        for (TLGen_Dialog dialog : MessagesController.getInstance(account).getAllDialogs()) {
            if (dialog.pinned && dialog.folder_id == folder && !(dialog instanceof TLGen_Dialog_dialogFolder) && !DialogObject.isFolderDialogId(dialog.id)) {
                pinned.add(dialog);
            }
        }
        java.util.Collections.sort(pinned, (one, two) -> Integer.compare(two.pinnedNum, one.pinnedNum));
        for (TLGen_Dialog dialog : pinned) {
            result.add(dialog.id);
        }
        return result;
    }

    private static ArrayList<Long> ids(String saved) {
        ArrayList<Long> result = new ArrayList<>();
        for (String id : saved.split(",")) {
            if (!id.isEmpty()) {
                result.add(Long.parseLong(id));
            }
        }
        return result;
    }

    private static String join(ArrayList<Long> ids) {
        return android.text.TextUtils.join(",", ids);
    }

    private static void check(int account) {
        if (!UserConfig.getInstance(account).isClientActivated()) {
            return;
        }
        for (int folder = 0; folder < 2; folder++) {
            if (!UserConfig.getInstance(account).isPinnedDialogsLoaded(folder) || MessagesController.getInstance(account).getAllDialogs().isEmpty()) {
                continue;
            }
            ArrayList<Long> after = pinned(account, folder);
            String known = prefs().getString(key(account, folder, "now"), null);
            if (known == null) {
                prefs().edit().putString(key(account, folder, "now"), join(after)).apply();
                continue;
            }
            ArrayList<Long> before = ids(known);
            if (before.equals(after)) {
                continue;
            }
            String by = System.currentTimeMillis() - sourceTime[account] < 15000 && source[account] != null ? source[account] : PAGE;
            JSONObject entry = AstraBot.json("t", System.currentTimeMillis() / 1000, "source", by, "before", before.size(), "after", after.size(), "folder", folder);
            SharedPreferences.Editor editor = prefs().edit().putString(key(account, folder, "now"), join(after));
            append(editor, key(account, 0, "log"), entry);
            if (!USER.equals(by) && !RESTORE.equals(by) && !after.containsAll(before)) {
                JSONObject lost = AstraBot.json("t", System.currentTimeMillis() / 1000, "source", by, "before", before.size(), "after", after.size(), "folder", folder, "ids", known);
                append(editor, key(account, 0, "lost"), lost);
            }
            editor.apply();
        }
    }

    // Local Premium: the pins the server has no room for stay on this device.

    private static ArrayList<Long> extra(int account) {
        return ids(prefs().getString(key(account, 0, "extra"), ""));
    }

    public static boolean isExtra(int account, long dialog) {
        return AstraLocalPremium.is(account) && extra(account).contains(dialog);
    }

    public static void answered(int account, long dialog, boolean pin, TLRPC.TL_error error) {
        ArrayList<Long> extra = extra(account);
        boolean isRefused = pin && error != null && error.text != null && error.text.contains("TOO_MUCH") && AstraLocalPremium.is(account);
        if (isRefused == extra.contains(dialog)) {
            return;
        }
        if (isRefused) {
            extra.add(dialog);
        } else {
            extra.remove(dialog);
        }
        prefs().edit().putString(key(account, 0, "extra"), join(extra)).apply();
    }

    /** Whether the server's new list is to be completed with this pinned chat. */
    public static boolean keepsExtra(int account, long dialog, ArrayList<TLGen_Dialog> server) {
        if (!isExtra(account, dialog)) {
            return false;
        }
        for (TLGen_Dialog other : server) {
            if (other.id == dialog) {
                answered(account, dialog, true, null);
                return false;
            }
        }
        return true;
    }

    private static void append(SharedPreferences.Editor editor, String key, JSONObject entry) {
        ArrayList<JSONObject> entries = entries(key);
        JSONArray result = new JSONArray();
        result.put(entry);
        for (int i = 0; i < Math.min(KEPT - 1, entries.size()); i++) {
            result.put(entries.get(i));
        }
        editor.putString(key, result.toString());
    }

    /** The newest first. */
    private static ArrayList<JSONObject> entries(String key) {
        ArrayList<JSONObject> result = new ArrayList<>();
        try {
            JSONArray array = new JSONArray(prefs().getString(key, "[]"));
            for (int i = 0; i < array.length(); i++) {
                result.add(array.getJSONObject(i));
            }
        } catch (Exception ignore) {
        }
        return result;
    }

    static ArrayList<JSONObject> lost(int account) {
        return entries(key(account, 0, "lost"));
    }

    private static String reason(JSONObject entry) {
        switch (entry.optString("source")) {
            case USER: return AstraStrings.t("Вы изменили закрепы", "You changed the pins");
            case RESTORE: return AstraStrings.t("Вы вернули закрепы", "You restored the pins");
            case UPDATE: return AstraStrings.t("Обновление от Telegram", "Update from Telegram");
            default: return AstraStrings.t("Загрузка списка чатов", "Chat list loaded");
        }
    }

    static class Page extends AstraPage {
        @Override
        protected CharSequence getTitle() {
            return AstraStrings.pinHistory();
        }

        private void row(JSONObject entry, Runnable tap) {
            String counts = (entry.optInt("folder") == 1 ? AstraStrings.pinHistoryArchive() + " · " : "") + entry.optInt("before") + " → " + entry.optInt("after");
            button(reason(entry) + "\n" + LocaleController.formatDateTime(entry.optLong("t"), true), counts, tap);
        }

        @Override
        protected void rows() {
            ArrayList<JSONObject> lost = lost(currentAccount);
            header(AstraStrings.pinHistoryLost());
            for (JSONObject entry : lost) {
                row(entry, () -> restore(entry));
            }
            if (lost.isEmpty()) {
                button(AstraStrings.pinHistoryLostEmpty(), null).setEnabled(false);
            }
            footer(lost.isEmpty() ? null : AstraStrings.t("Нажмите на запись, чтобы вернуть закрепы.", "Tap an entry to restore its pins."));
            button(AstraStrings.pinHistoryCopy(), this::copy);
            footer(AstraStrings.pinHistoryFooter());
            ArrayList<JSONObject> log = entries(key(currentAccount, 0, "log"));
            header(AstraStrings.pinHistoryLog());
            for (JSONObject entry : log) {
                row(entry, null);
            }
            if (log.isEmpty()) {
                button(AstraStrings.pinHistoryLogEmpty(), null).setEnabled(false);
            }
        }

        private void copy() {
            StringBuilder text = new StringBuilder("AstraGram pin history\n");
            for (String what : new String[]{"lost", "log"}) {
                text.append("\n").append(what).append(":\n");
                for (JSONObject entry : entries(key(currentAccount, 0, what))) {
                    text.append(entry.optLong("t")).append("  ").append(entry.optInt("folder") == 1 ? "archive" : "main").append("  ")
                        .append(entry.optString("source")).append("  ").append(entry.optInt("before")).append(" -> ").append(entry.optInt("after"));
                    for (long id : ids(entry.optString("ids"))) {
                        text.append(isClosed(id) ? " locked" : " " + id);
                    }
                    text.append("\n");
                }
            }
            AstraUI.copy(this, text.toString());
        }

        private boolean isClosed(long id) {
            return AstraHiddenChats.isHidden(currentAccount, id) || AstraConfig.lockedChats.contains(id);
        }

        private void restore(JSONObject entry) {
            MessagesController controller = getMessagesController();
            int folder = entry.optInt("folder");
            ArrayList<Long> wanted = ids(entry.optString("ids"));
            ArrayList<Long> now = pinned(currentAccount, folder);
            int limit = folder == 1 ? (getUserConfig().isPremium() ? controller.maxFolderPinnedDialogsCountPremium : controller.maxFolderPinnedDialogsCountDefault)
                : (getUserConfig().isPremium() ? controller.config.maxPinnedDialogsCountPremium.get() : controller.config.maxPinnedDialogsCountDefault.get());
            ArrayList<Long> back = new ArrayList<>();
            StringBuilder names = new StringBuilder();
            int already = 0, missing = 0, over = 0, closed = 0;
            for (long id : wanted) {
                TLGen_Dialog dialog = controller.dialogs_dict.get(id);
                if (now.contains(id)) {
                    already++;
                } else if (dialog == null || dialog.folder_id != folder) {
                    missing++;
                } else if (now.size() + back.size() >= limit) {
                    over++;
                } else {
                    back.add(id);
                    if (isClosed(id)) {
                        closed++;
                    } else {
                        names.append(DialogObject.getName(currentAccount, id)).append("\n");
                    }
                }
            }
            String text = back.isEmpty() ? AstraStrings.pinHistoryRestoreFailed() + "\n" : AstraStrings.t("Будут закреплены:\n", "These will be pinned:\n") + names;
            text += count(closed, "Скрытые или под замком: ", "Hidden or locked: ") + count(already, "Уже закреплены: ", "Already pinned: ")
                + count(missing, "Больше нет в этом списке: ", "No longer in this list: ") + count(over, "Не поместятся в лимит: ", "Over the limit: ");
            if (back.isEmpty()) {
                AstraUI.message(getParentActivity(), AstraStrings.pinHistoryRestore(), text.trim());
                return;
            }
            AstraUI.confirm(getParentActivity(), AstraStrings.pinHistoryRestore(), text.trim(), AstraStrings.pinHistoryRestore(), false, () -> {
                // A pin goes to the top, so the last one is pinned first and the old order comes back.
                for (int i = back.size() - 1; i >= 0; i--) {
                    controller.pinDialog(back.get(i), true, null, 0);
                }
                changing(currentAccount, RESTORE);
                AstraUI.done(this, AstraStrings.t("Закреплено: ", "Pinned: ") + back.size());
            });
        }

        private static String count(int number, String russian, String english) {
            return number == 0 ? "" : AstraStrings.t(russian, english) + number + "\n";
        }
    }
}
