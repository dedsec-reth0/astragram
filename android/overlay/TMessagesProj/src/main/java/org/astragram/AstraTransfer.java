package org.astragram;

import android.app.Activity;
import android.content.SharedPreferences;
import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AccountInstance;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.LaunchActivity;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;

/**
 * The settings and the own values of one device on another of the same person. They never go to AstraGram's server: the
 * person sends them as a file to their Saved Messages, and AstraGram on the other device (an iPhone too) offers to take it.
 */
public class AstraTransfer {
    private static final String NAME = "AstraGram-transfer.json";
    private static final int MAX_SIZE = 4 * 1024 * 1024;
    private static final String[] AMOUNTS = {"stars", "nanograms", "withdrawnNanograms", "rating", "wallet", "ratingPoints", "ratingNext", "channelId", "phonePrice"};
    private static final HashMap<Long, Long> asked = new HashMap<>();
    private static boolean busy;

    private static SharedPreferences prefs() {
        return AstraOwn.prefs();
    }

    private static String device() {
        String id = prefs().getString("transferDevice", null);
        if (id == null) {
            byte[] bytes = new byte[12];
            Utilities.random.nextBytes(bytes);
            id = Utilities.bytesToHex(bytes).toLowerCase();
            prefs().edit().putString("transferDevice", id).apply();
        }
        return id;
    }

    // The file.

    static JSONObject export(int account) throws Exception {
        long user = AstraOwn.user(account);
        JSONObject result = AstraBackup.export(account);
        result.put("transfer", AstraBot.json("device", device(), "platform", "android", "date", AstraOwn.now()));
        JSONObject own = new JSONObject(AstraOwn.values(account).toString());
        if (own.optJSONArray("usernames") == null || own.optJSONArray("usernames").length() == 0) {
            own.remove("usernames");
        }
        if (AstraHiddenChats.isHiddenByAny(account, -own.optLong("channelId"))) {
            own.remove("channelId");
            own.remove("channelName");
        }
        JSONArray stars = new JSONArray();
        JSONArray list = AstraOwn.operations(account, "starsHistory");
        for (int i = 0; i < list.length(); i++) {
            JSONObject from = list.getJSONObject(i);
            String kind = from.optString("kind");
            JSONObject to = operation(account, from, kind.equals("converted") ? "returned" : kind.equals("reaction") ? "reduced" : kind);
            if (kind.equals("converted")) {
                to.put("isExchange", true);
            } else if (kind.equals("reaction")) {
                to.put("isReaction", true);
            }
            if (!from.optString("gift").isEmpty()) {
                to.put("gift", from.optString("gift"));
            }
            stars.put(to);
        }
        JSONArray operations = new JSONArray();
        list = AstraOwn.operations(account, "gram");
        for (int i = 0; i < list.length(); i++) {
            JSONObject from = list.getJSONObject(i);
            // One that did not go through was given back: it is no part of the other device's history.
            if (from.optString("state").equals("failed") || from.optString("state").equals("pending")) {
                continue;
            }
            boolean dice = from.optBoolean("dice");
            JSONObject to = operation(account, from, dice && from.optString("kind").equals("received") ? "topUp" : from.optString("kind"));
            if (dice) {
                to.put("isDice", true);
            }
            if (from.optBoolean("withdrawal")) {
                to.put("isWithdrawal", true);
            }
            if (!from.optString("comment").isEmpty()) {
                to.put("comment", from.optString("comment"));
            }
            operations.put(to);
        }
        JSONObject values = AstraBot.json("id", "" + user, "own", own, "stars", stars,
            "gram", AstraBot.json("operations", operations, "lastIncomingId", prefs().getLong("gramLast" + user, 0)), "lookKept", AstraLocalPremium.is(account));
        Object look = AstraLocalPremium.shared(account);
        if (look instanceof JSONObject) {
            values.put("look", look);
        }
        result.put("account", values);
        return result;
    }

    private static JSONObject operation(int withoutHiddenOf, JSONObject from, String kind) throws Exception {
        JSONObject to = new JSONObject();
        to.put("kind", kind).put("amount", AstraBot.big(from, "amount")).put("date", from.optInt("date"));
        if (AstraBot.big(from, "user") > 0 && (withoutHiddenOf < 0 || !AstraHiddenChats.isHiddenByAny(withoutHiddenOf, AstraBot.big(from, "user")))) {
            to.put("user", AstraBot.big(from, "user"));
        }
        if (!from.optString("id").isEmpty()) {
            to.put("id", from.optString("id"));
        }
        return to;
    }

    /** False when it is no file of AstraGram's. */
    static boolean apply(int account, JSONObject file) throws Exception {
        if (!AstraBackup.importFrom(file)) {
            return false;
        }
        JSONObject data = file.optJSONObject("account");
        if (data != null && data.optString("id").equals("" + AstraOwn.user(account))) {
            AstraOwn.replace(account, own(data.optJSONObject("own")), stars(data.optJSONArray("stars")), data.optJSONObject("gram") == null ? new JSONArray() : grams(data.optJSONObject("gram").optJSONArray("operations")),
                data.optJSONObject("gram") == null ? 0 : AstraBot.big(data.optJSONObject("gram"), "lastIncomingId"));
            AstraLocalPremium.replaceLook(account, data.optJSONObject("look"), data.optBoolean("lookKept"));
            AstraGifts.sendProfile(account);
        }
        AstraScreens.settingsReplaced();
        return true;
    }

    private static boolean between(long value, long min, long max) {
        return value >= min && value <= max;
    }

    /** Only what could have been typed here. */
    private static JSONObject own(JSONObject from) throws Exception {
        JSONObject to = new JSONObject();
        if (from == null) {
            return to;
        }
        final long maxGram = AstraOwn.MAX_GRAMS * AstraOwn.NANO + AstraOwn.NANO - 1;
        for (String key : AMOUNTS) {
            if (!from.has(key) || from.isNull(key)) {
                continue;
            }
            long value = AstraBot.big(from, key);
            boolean fits;
            switch (key) {
                case "rating": fits = between(value, 1, AstraOwn.MAX_RATING); break;
                case "stars": fits = between(value, 0, AstraOwn.MAX_STARS); break;
                case "ratingPoints":
                case "ratingNext": fits = between(value, 0, AstraOwn.MAX_STARS) && from.has("ratingPoints") && from.has("ratingNext"); break;
                case "channelId": fits = value > 0; break;
                default: fits = between(value, 0, maxGram);
            }
            if (fits) {
                to.put(key, value);
            }
        }
        if (to.has("wallet") && from.optBoolean("isWalletPrivate")) {
            to.put("isWalletPrivate", true);
        }
        String phone = text(from, "phone", 32);
        if (!phone.isEmpty()) {
            to.put("phone", phone);
        }
        String tag = text(from, "tag", 16);
        if (!tag.isEmpty()) {
            to.put("tag", tag);
        }
        String channel = text(from, "channelName", 100);
        if (to.has("channelId") && !channel.isEmpty()) {
            to.put("channelName", channel);
        } else {
            to.remove("channelId");
        }
        if (from.optBoolean("isChecked")) {
            to.put("isChecked", true);
        }
        String style = from.isNull("checkStyle") ? "" : from.optString("checkStyle");
        for (String known : AstraOwn.CHECK_STYLES) {
            if (!known.isEmpty() && known.equals(style)) {
                to.put("checkStyle", style);
            }
        }
        HashSet<String> names = new HashSet<>();
        for (String key : new String[]{"usernames", "freeUsernames"}) {
            JSONArray list = from.optJSONArray(key);
            JSONArray valid = new JSONArray();
            for (int i = 0; list != null && i < list.length() && valid.length() < 5; i++) {
                String name = list.optString(i);
                if (AstraOwn.isUsername(name) && (key.equals("usernames") ? names.add(name) : names.contains(name))) {
                    valid.put(name);
                }
            }
            if (valid.length() > 0) {
                to.put(key, valid);
            }
        }
        JSONObject awards = from.optJSONObject("awards"), validAwards = new JSONObject();
        for (String award : AstraOwn.AWARDS) {
            long value = awards == null ? 0 : AstraBot.big(awards, award);
            if (between(value, 1, award.equals("premium") ? 120 : award.equals("boost") || award.equals("auction") ? 9999 : AstraOwn.MAX_STARS)) {
                validAwards.put(award, value);
            }
        }
        if (validAwards.length() > 0) {
            to.put("awards", validAwards);
        }
        JSONObject prices = from.optJSONObject("giftPrices"), validPrices = new JSONObject();
        for (Iterator<String> i = prices == null ? null : prices.keys(); i != null && i.hasNext(); ) {
            String ref = i.next();
            if (ref.matches("[or][0-9]{1,20}") && between(AstraBot.big(prices, ref), 1, maxGram)) {
                validPrices.put(ref, AstraBot.big(prices, ref));
            }
        }
        if (validPrices.length() > 0) {
            to.put("giftPrices", validPrices);
        }
        return to;
    }

    private static String text(JSONObject from, String key, int max) {
        String value = from.isNull(key) ? "" : from.optString(key).replaceAll("\\s+", " ").trim();
        return value.length() > max ? "" : value;
    }

    private static JSONArray stars(JSONArray from) throws Exception {
        JSONArray result = new JSONArray();
        for (int i = 0; from != null && i < from.length() && result.length() < 200; i++) {
            JSONObject item = from.optJSONObject(i);
            String kind = item == null ? "" : item.optString("kind");
            if (!TextUtils.equals(kind, "topUp") && !TextUtils.equals(kind, "reduced") && !TextUtils.equals(kind, "bought") && !TextUtils.equals(kind, "given") && !TextUtils.equals(kind, "returned") && !TextUtils.equals(kind, "number")
                || !between(AstraBot.big(item, "amount"), 1, AstraOwn.MAX_STARS)) {
                continue;
            }
            JSONObject to = operation(-1, item, item.optBoolean("isExchange") ? "converted" : item.optBoolean("isReaction") ? "reaction" : kind);
            if (to.optString("id").isEmpty()) {
                to.put("id", "t" + i);
            }
            to.put("user", AstraBot.big(item, "user")).put("gift", text(item, "gift", 200)).put("ref", "");
            result.put(to);
        }
        return result;
    }

    private static JSONArray grams(JSONArray from) throws Exception {
        JSONArray result = new JSONArray();
        for (int i = 0; from != null && i < from.length() && result.length() < 200; i++) {
            JSONObject item = from.optJSONObject(i);
            String kind = item == null ? "" : item.optString("kind");
            if (!kind.equals("topUp") && !kind.equals("sent") && !kind.equals("received") || !between(AstraBot.big(item, "amount"), 1, AstraOwn.MAX_GRAMS * AstraOwn.NANO + AstraOwn.NANO - 1)) {
                continue;
            }
            boolean dice = item.optBoolean("isDice");
            JSONObject to = operation(-1, item, dice && kind.equals("topUp") ? "received" : kind);
            if (to.optString("id").isEmpty()) {
                to.put("id", "t" + i);
            }
            to.put("user", AstraBot.big(item, "user")).put("comment", text(item, "comment", 1024));
            if (dice) {
                to.put("dice", true);
            }
            if (item.optBoolean("isWithdrawal")) {
                to.put("withdrawal", true);
            }
            result.put(to);
        }
        return result;
    }

    // Sending.

    static void send(BaseFragment from) {
        int account = from.getCurrentAccount();
        AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Перенести на другое устройство", "Transfer to Another Device"), AstraStrings.t(
            "Файл с настройками AstraGram, плагинами, своим номером, балансами и другими своими значениями уйдёт в ваши «Избранные». Сервер AstraGram его не получит. На другом устройстве откройте AstraGram, и оно предложит всё забрать.",
            "A file with AstraGram's settings, plugins, your own number, balances and other values of your own goes to your Saved Messages. AstraGram's server does not get it. Open AstraGram on the other device and it offers to take everything."),
            LocaleController.getString(R.string.Send), false, () -> {
            try {
                File folder = new File(AndroidUtilities.getCacheDir(), "transfer" + System.currentTimeMillis());
                folder.mkdirs();
                File file = new File(folder, NAME);
                try (FileOutputStream out = new FileOutputStream(file)) {
                    out.write(export(account).toString().getBytes(StandardCharsets.UTF_8));
                }
                SendMessagesHelper.prepareSendingDocument(AccountInstance.getInstance(account), file.getAbsolutePath(), file.getAbsolutePath(), null, AstraStrings.t(
                    "Настройки и профиль AstraGram с Android. Откройте AstraGram на другом устройстве, и оно предложит их забрать.",
                    "AstraGram settings and profile from Android. Open AstraGram on the other device and it offers to take them."),
                    "application/json", AstraOwn.user(account), null, null, null, null, null, false, 0, null, null, false);
                AstraUI.done(from, AstraStrings.t("Файл в «Избранном». Откройте AstraGram на другом устройстве.", "The file is in Saved Messages. Open AstraGram on your other device."));
            } catch (Exception e) {
                FileLog.e(e);
                AstraUI.toast(from, AstraStrings.t("Не получилось создать файл.", "Could not make the file."));
            }
        });
    }

    // Taking.

    private interface Found {
        /** Null when there is no such file. */
        void run(JSONObject file, int messageId);
    }

    /** The newest transfer file in Saved Messages with an ID above {@code after}. */
    private static void find(int account, int after, Found callback) {
        long self = AstraOwn.user(account);
        TLRPC.TL_messages_search req = new TLRPC.TL_messages_search();
        req.peer = MessagesController.getInstance(account).getInputPeer(self);
        req.q = NAME;
        req.saved_reaction = null;
        req.filter = new TLRPC.TL_inputMessagesFilterDocument();
        req.limit = 10;
        ConnectionsManager.getInstance(account).sendRequest(req, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (response instanceof TLRPC.messages_Messages && AstraOwn.user(account) == self) {
                for (TLRPC.Message message : ((TLRPC.messages_Messages) response).messages) {
                    TLRPC.Document document = message.media == null ? null : message.media.document;
                    if (message.id > after && DialogObject.getPeerDialogId(message.peer_id) == self && message.fwd_from == null && (message.from_id == null || DialogObject.getPeerDialogId(message.from_id) == self)
                        && document != null && document.size > 0 && document.size <= MAX_SIZE && NAME.equals(FileLoader.getDocumentFileName(document))) {
                        load(account, message, callback);
                        return;
                    }
                }
            }
            callback.run(null, 0);
        }), ConnectionsManager.RequestFlagFailOnServerErrors);
    }

    private static void load(int account, TLRPC.Message message, Found callback) {
        MessageObject object = new MessageObject(account, message, false, false);
        FileLoader loader = FileLoader.getInstance(account);
        loader.loadFile(object.getDocument(), object, FileLoader.PRIORITY_HIGH, 0);
        wait(account, object, callback, 60);
    }

    private static void wait(int account, MessageObject object, Found callback, int left) {
        Utilities.globalQueue.postRunnable(() -> {
            JSONObject file = null;
            for (File path : new File[]{FileLoader.getInstance(account).getPathToMessage(object.messageOwner), FileLoader.getInstance(account).getPathToAttach(object.getDocument(), true)}) {
                if (file != null || path == null || path.length() != object.getDocument().size) {
                    continue;
                }
                byte[] bytes = new byte[(int) path.length()];
                try (java.io.DataInputStream in = new java.io.DataInputStream(new FileInputStream(path))) {
                    in.readFully(bytes);
                    file = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                } catch (Exception e) {
                    FileLog.e(e);
                }
            }
            JSONObject result = file;
            AndroidUtilities.runOnUIThread(() -> {
                if (result != null || left <= 0) {
                    callback.run(result, object.getId());
                } else {
                    wait(account, object, callback, left - 1);
                }
            });
        }, 500);
    }

    /** The settings' row. */
    static void take(BaseFragment from) {
        int account = from.getCurrentAccount();
        AlertDialog progress = new AlertDialog(from.getParentActivity(), AlertDialog.ALERT_TYPE_SPINNER);
        progress.showDelayed(300);
        find(account, 0, (file, id) -> {
            progress.dismiss();
            if (from.getParentActivity() == null || from.isFinished) {
                return;
            }
            if (file == null) {
                AstraUI.message(from.getParentActivity(), AstraStrings.t("Файла пока нет", "No File Yet"), AstraStrings.t(
                    "На другом устройстве откройте Настройки → AstraGram, рядом с экспортом настроек нажмите «Перенести на другое устройство». Нужна версия AstraGram, где есть эта кнопка.",
                    "On the other device open Settings → AstraGram and tap “Transfer to Another Device” next to the settings export. It needs an AstraGram version with that button."));
                return;
            }
            offer(from.getParentActivity(), account, file, id);
        });
    }

    /** Looks for a file that another device has sent, at most once an hour, and offers each once. */
    static void check(int account) {
        long self = AstraOwn.user(account);
        Long last = asked.get(self);
        long time = android.os.SystemClock.elapsedRealtime();
        if (busy || self == 0 || !UserConfig.getInstance(account).isClientActivated() || AstraBot.isTest(account) || AstraHiddenChats.isSecondActive() || last != null && time - last < 3600000) {
            return;
        }
        asked.put(self, time);
        busy = true;
        find(account, prefs().getInt("transferSeen" + self, 0), (file, id) -> {
            busy = false;
            JSONObject transfer = file == null ? null : file.optJSONObject("transfer");
            if (transfer == null) {
                return;
            }
            Activity activity = LaunchActivity.instance;
            if (transfer.optString("device").equals(device())) {
                prefs().edit().putInt("transferSeen" + self, id).apply();
            } else if (UserConfig.selectedAccount != account || !AstraPrompts.isFree()) {
                asked.remove(self); // at the next return to the app
            } else {
                prefs().edit().putInt("transferSeen" + self, id).apply();
                offer(activity, account, file, id);
            }
        });
    }

    private static void offer(Activity activity, int account, JSONObject file, int id) {
        JSONObject transfer = file.optJSONObject("transfer");
        String device = transfer == null ? "" : transfer.optString("platform").equals("ios") ? "iPhone, " : "Android, ";
        String date = transfer == null ? "" : LocaleController.formatDateAudio(transfer.optLong("date"), false);
        new AlertDialog.Builder(activity).setTitle(AstraStrings.t("Настройки AstraGram", "AstraGram Settings"))
            .setMessage(AstraStrings.t(
                "На другом устройстве (" + device + date + ") вы сохранили настройки и профиль AstraGram. Перенести их сюда? Свои значения и настройки на этом устройстве заменятся.",
                "On another device (" + device + date + ") you saved AstraGram's settings and profile. Transfer them here? Your own values and settings on this device are replaced."))
            .setPositiveButton(AstraStrings.t("Перенести", "Transfer"), (dialog, which) -> {
                boolean done = false;
                try {
                    done = apply(account, file);
                } catch (Exception e) {
                    FileLog.e(e);
                }
                AstraUI.toast(done ? AstraStrings.t("Перенесено", "Transferred") : AstraStrings.t("Файл не подошёл.", "The file does not fit."));
            })
            .setNegativeButton(AstraStrings.t("Не сейчас", "Not Now"), null).show();
    }
}
