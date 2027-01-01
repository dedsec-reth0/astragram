package org.astragram;

import android.graphics.Color;
import android.text.Editable;
import android.text.SpannableStringBuilder;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.AlertDialog;

import java.text.DateFormatSymbols;
import java.util.Calendar;
import java.util.Locale;

/** The small settings of appearance, writing and sending: each is one question that Telegram's code asks at its place. */
public class AstraLook {

    // The last time a person with a hidden status did something here.

    private static android.content.SharedPreferences activity() {
        return org.telegram.messenger.ApplicationLoader.applicationContext.getSharedPreferences("astra_activity", android.content.Context.MODE_PRIVATE);
    }

    private static final int ACTIVITY_DAYS = 31;
    private static final java.util.concurrent.ConcurrentHashMap<String, Integer> activity = new java.util.concurrent.ConcurrentHashMap<>();
    private static final java.util.HashSet<String> unsaved = new java.util.HashSet<>();
    private static final Runnable saveActivity = AstraLook::saveActivity;
    private static volatile boolean activityRead;

    private static java.util.concurrent.ConcurrentHashMap<String, Integer> times() {
        if (!activityRead) {
            synchronized (unsaved) {
                if (!activityRead) {
                    int old = (int) (System.currentTimeMillis() / 1000) - ACTIVITY_DAYS * 86400;
                    for (java.util.Map.Entry<String, ?> entry : activity().getAll().entrySet()) {
                        if (entry.getValue() instanceof Integer && (Integer) entry.getValue() > old) {
                            activity.put(entry.getKey(), (Integer) entry.getValue());
                        } else {
                            unsaved.add(entry.getKey()); // absent from the map: removed with the next save
                        }
                    }
                    activityRead = true;
                }
            }
        }
        return activity;
    }

    public static void noteActivity(int account, long user, int date) {
        if (!AstraConfig.showObservedActivity || user <= 0) {
            return;
        }
        String key = UserConfig.getInstance(account).getClientUserId() + "_" + user;
        Integer known = times().get(key);
        if (known != null && date - known <= 20) {
            return;
        }
        activity.put(key, date);
        synchronized (unsaved) {
            unsaved.add(key);
        }
        if (!savePending) {
            savePending = true;
            org.telegram.messenger.Utilities.globalQueue.postRunnable(saveActivity, 60000);
        }
    }

    private static volatile boolean savePending;

    /** The file holds everybody and is written whole, so once a minute at most and when the app is left. */
    private static void saveActivity() {
        savePending = false;
        android.content.SharedPreferences.Editor editor = activity().edit();
        synchronized (unsaved) {
            if (unsaved.isEmpty()) {
                return;
            }
            for (String key : unsaved) {
                Integer date = activity.get(key);
                if (date == null) {
                    editor.remove(key);
                } else {
                    editor.putInt(key, date);
                }
            }
            unsaved.clear();
        }
        editor.commit();
    }

    static void onPause() {
        org.telegram.messenger.Utilities.globalQueue.cancelRunnable(saveActivity);
        org.telegram.messenger.Utilities.globalQueue.postRunnable(saveActivity);
    }

    /** What the chat's header says instead of "last seen recently", null when nothing was noticed. */
    public static String observed(int account, TLGen_User user) {
        if (!AstraConfig.showObservedActivity || user == null || user.bot || user.status == null || user.status.expires >= 0) {
            return null;
        }
        Integer noted = times().get(UserConfig.getInstance(account).getClientUserId() + "_" + user.id);
        int date = noted == null ? 0 : noted;
        int now = org.telegram.tgnet.ConnectionsManager.getInstance(account).getCurrentTime();
        // Something older than what "recently", "within a week" and "within a month" mean says nothing new.
        int status = user.status.expires;
        int days = status == -100 || status == -1000 ? 3 : status == -101 || status == -1001 ? 7 : status == -102 || status == -1002 ? 30 : 0;
        if (date <= 0 || date > now || now - date >= days * 86400) {
            return null;
        }
        String passed = lastSeen(now, date);
        return passed != null ? passed : org.telegram.messenger.LocaleController.formatDateOnline(date, null);
    }

    /** A chat without wallpaper, for the black and white look. */
    public static android.graphics.drawable.Drawable wallpaper(android.graphics.drawable.Drawable wallpaper) {
        if (!AstraConfig.monochrome || !AstraConfig.monochromePlainBackground) {
            return wallpaper;
        }
        int color = org.telegram.ui.ActionBar.Theme.isCurrentThemeDark() ? Color.BLACK : Color.WHITE;
        if (plain == null || plain.getColor() != color) {
            plain = new android.graphics.drawable.ColorDrawable(color);
        }
        return plain;
    }

    private static android.graphics.drawable.ColorDrawable plain;

    // Avatars.

    /** The corner radius of an avatar in lists and chats: a circle's, or a rounded square's. */
    public static int avatarRadius(int radius) {
        return AstraConfig.squareAvatars ? Math.round(radius * 0.56f) : radius;
    }

    /** The ring or the gap around an avatar, in its shape. */
    public static void drawAvatarShape(android.graphics.Canvas canvas, float x, float y, float radius, android.graphics.Paint paint) {
        if (AstraConfig.squareAvatars) {
            AndroidUtilities.rectTmp.set(x - radius, y - radius, x + radius, y + radius);
            canvas.drawRoundRect(AndroidUtilities.rectTmp, radius * 0.56f, radius * 0.56f, paint);
        } else {
            canvas.drawCircle(x, y, radius, paint);
        }
    }

    // Colors.

    /** Every color of the theme without its hue. */
    public static int color(int color) {
        if (!AstraConfig.monochrome) {
            return color;
        }
        int gray = Math.round(Color.red(color) * 0.299f + Color.green(color) * 0.587f + Color.blue(color) * 0.114f);
        return Color.argb(Color.alpha(color), gray, gray, gray);
    }

    // Names.

    /** Others' emoji statuses are not shown; the user's own accounts keep theirs. */
    public static boolean hidesStatus(TLRPC.EmojiStatus status) {
        if (!AstraConfig.hidePremiumStatuses || status == null) {
            return false;
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            TLGen_User self = UserConfig.getInstance(account).getCurrentUser();
            if (self != null && (isSame(self.emoji_status, status) || isSame(AstraLooks.status(self), status))) {
                return false;
            }
        }
        return true;
    }

    /** An update can bring the same status in another object. */
    private static boolean isSame(TLRPC.EmojiStatus one, TLRPC.EmojiStatus other) {
        if (one == other) {
            return true;
        }
        if (one instanceof TLRPC.TL_emojiStatus && other instanceof TLRPC.TL_emojiStatus) {
            return ((TLRPC.TL_emojiStatus) one).document_id == ((TLRPC.TL_emojiStatus) other).document_id;
        }
        return one instanceof TLRPC.TL_emojiStatusCollectible && other instanceof TLRPC.TL_emojiStatusCollectible
            && ((TLRPC.TL_emojiStatusCollectible) one).collectible_id == ((TLRPC.TL_emojiStatusCollectible) other).collectible_id;
    }

    /** ◆ before the name of a channel that writes to a group. */
    public static String channelName(MessageObject message, TLGen_Chat author, String name) {
        if (AstraConfig.channelBadge && message != null && author != null && author.broadcast && message.getDialogId() != -author.id) {
            return "◆ " + name;
        }
        return name;
    }

    // Numbers and dates.

    public static String exactNumber(int number) {
        String digits = Integer.toString(number);
        if (number < 1000 && number > -1000) {
            return digits;
        }
        StringBuilder result = new StringBuilder(digits);
        for (int i = digits.length() - 3; i > (number < 0 ? 1 : 0); i -= 3) {
            result.insert(i, AstraStrings.ru() ? '\u00A0' : ',');
        }
        return result.toString();
    }

    /** "Last seen 3 hours ago" for up to a week; null when the usual text stays. */
    public static String lastSeen(int now, int seen) {
        int passed = now - seen;
        if (!AstraConfig.relativeLastSeen || seen <= 0 || passed < 0 || passed >= 7 * 86400) {
            return null;
        }
        if (passed < 60) {
            return AstraStrings.t("был(а) только что", "last seen just now");
        }
        if (passed < 3600) {
            return AstraStrings.t("был(а) " + passed / 60 + " мин. назад", "last seen " + passed / 60 + " min ago");
        }
        if (passed < 86400) {
            return AstraStrings.t("был(а) " + passed / 3600 + " ч. назад", "last seen " + passed / 3600 + " h ago");
        }
        return AstraStrings.t("был(а) " + passed / 86400 + " дн. назад", "last seen " + passed / 86400 + " d ago");
    }

    /** A service message with the time it came. */
    public static CharSequence serviceText(CharSequence text, MessageObject message) {
        if (!AstraConfig.showServiceMessageTime || text == null || text.length() == 0 || message == null || message.messageOwner == null || message.messageOwner.date == 0
                || message.isDateObject || message.type != MessageObject.TYPE_ACTION_WALLPAPER && !(message.messageOwner instanceof TLRPC.TL_messageService)) {
            return text;
        }
        return new SpannableStringBuilder(text).append(" · ").append(AstraMarks.formatter().format(message.messageOwner.date * 1000L));
    }

    // Text.

    private static boolean isCombining(char c) {
        return c >= 0x0300 && c <= 0x036F || c >= 0x1AB0 && c <= 0x1AFF || c >= 0x1DC0 && c <= 0x1DFF || c >= 0x20D0 && c <= 0x20FF || c >= 0xFE20 && c <= 0xFE2F;
    }

    /** Marks piled on letters, more than two in a row, become zero-width spaces: the length, and so every link, stays in place. */
    public static CharSequence filterZalgo(CharSequence text) {
        if (!AstraConfig.filterZalgo || text == null) {
            return text;
        }
        SpannableStringBuilder result = null;
        int run = 0;
        for (int i = 0; i < text.length(); i++) {
            if (!isCombining(text.charAt(i))) {
                run = 0;
            } else if (++run > 2) {
                if (result == null) {
                    result = new SpannableStringBuilder(text);
                }
                result.replace(i, i + 1, "\u200B");
            }
        }
        return result == null ? text : result;
    }

    /** What follows an inserted mention: a comma too when it opens the message. */
    public static String afterMention(int start) {
        return AstraConfig.commaAfterMention && start == 0 ? ", " : " ";
    }

    // The calculator in the message field.

    private static boolean calculating;

    /** The user typed "=" after an expression: the result is put after it. */
    public static void calculate(Editable text, int previousLength) {
        if (!AstraConfig.inlineCalculator || calculating || text.length() != previousLength + 1 || text.charAt(text.length() - 1) != '=') {
            return;
        }
        String result = calculatorResult(text.toString());
        if (result != null) {
            calculating = true;
            text.append(result);
            calculating = false;
        }
    }

    static String calculatorResult(String text) {
        String line = text.substring(text.lastIndexOf('\n') + 1);
        if (!line.endsWith("=")) {
            return null;
        }
        String expression = line.substring(0, line.length() - 1).trim();
        // A bare number ("5=", "-5=") is not a calculation: at least one operator after the first character is needed.
        if (expression.isEmpty() || expression.length() > 120 || !expression.matches("[0-9.,+\\-*/×÷:()%^ ]+") || !expression.matches(".*[+*×÷^%].*") && !expression.substring(1).matches(".*[-/:].*")) {
            return null;
        }
        boolean comma = expression.indexOf(',') >= 0 && expression.indexOf('.') < 0;
        double value;
        try {
            Calculator calculator = new Calculator(expression.replace(" ", "").replace(',', '.'));
            value = calculator.sum();
            if (calculator.index != calculator.text.length()) {
                return null;
            }
        } catch (RuntimeException e) {
            return null;
        }
        if (Double.isNaN(value) || Double.isInfinite(value)) {
            return null;
        }
        String result;
        if (Math.abs(value) < 1e15 && value == Math.rint(value)) {
            result = Long.toString((long) value);
        } else {
            result = String.format(Locale.US, "%.6f", value).replaceAll("\\.?0+$", "");
        }
        if (comma) {
            result = result.replace('.', ',');
        }
        return line.endsWith(" =") ? " " + result : result;
    }

    private static class Calculator {
        final String text;
        int index;
        int depth;

        Calculator(String text) {
            this.text = text;
        }

        private char current() {
            return index < text.length() ? text.charAt(index) : 0;
        }

        double sum() {
            double value = product();
            while (current() == '+' || current() == '-') {
                boolean plus = text.charAt(index++) == '+';
                double next = product();
                value = plus ? value + next : value - next;
            }
            return value;
        }

        private double product() {
            double value = power();
            while (current() != 0 && "*/×÷:".indexOf(current()) >= 0) {
                char operator = text.charAt(index++);
                double next = power();
                value = operator == '*' || operator == '×' ? value * next : value / next;
            }
            return value;
        }

        private double power() {
            if (current() == '-' || current() == '+') {
                boolean minus = text.charAt(index++) == '-';
                guard();
                double value = power();
                depth--;
                return minus ? -value : value;
            }
            double value = atom();
            while (current() == '%') {
                index++;
                value /= 100;
            }
            if (current() == '^') {
                index++;
                guard();
                value = Math.pow(value, power());
                depth--;
            }
            return value;
        }

        private void guard() {
            if (++depth > 50) {
                throw new IllegalArgumentException();
            }
        }

        private double atom() {
            if (current() == '(') {
                index++;
                guard();
                double value = sum();
                depth--;
                if (current() != ')') {
                    throw new IllegalArgumentException();
                }
                index++;
                return value;
            }
            int start = index;
            while (current() >= '0' && current() <= '9' || current() == '.') {
                index++;
            }
            return Double.parseDouble(text.substring(start, index));
        }
    }

    // Sending.

    private static boolean confirmed;

    /** Asks before a message goes. True when the question is shown; {@code send} runs after the answer and is not asked again. */
    public static boolean asksToSend(android.content.Context context, boolean wanted, String question, Runnable send) {
        if (!wanted || confirmed || context == null) {
            return false;
        }
        new AlertDialog.Builder(context)
            .setTitle("AstraGram")
            .setMessage(question)
            .setPositiveButton(LocaleController.getString(org.telegram.messenger.R.string.Send), (dialog, which) -> withoutAsking(send))
            .setNegativeButton(LocaleController.getString(org.telegram.messenger.R.string.Cancel), null)
            .show();
        return true;
    }

    public static void withoutAsking(Runnable send) {
        confirmed = true;
        try {
            send.run();
        } finally {
            confirmed = false;
        }
    }

    public static boolean asksToSendText(android.content.Context context, Runnable send) {
        return asksToSend(context, AstraConfig.confirmMessageSend, AstraStrings.t("Отправить сообщение?", "Send the message?"), send);
    }

    public static boolean asksToSendSticker(android.content.Context context, Runnable send) {
        return asksToSend(context, AstraConfig.confirmStickerSend, AstraStrings.t("Отправить?", "Send?"), send);
    }

    // Media.

    public static void onMinimize() {
        if (!AstraConfig.pauseMediaOnMinimize) {
            return;
        }
        MediaController media = MediaController.getInstance();
        MessageObject playing = media.getPlayingMessageObject();
        if (playing != null && !media.isMessagePaused()) {
            media.pauseMessage(playing);
        }
    }

    static boolean reducesMotion() {
        return !org.telegram.messenger.SharedConfig.animationsEnabled();
    }

    // Profile rows.

    public static final int ROW_ID = 0, ROW_REGISTERED = 1, ROW_DATA_CENTER = 2, ROW_STREAK = 3;

    public static String rowTitle(int row) {
        switch (row) {
            case ROW_ID: return "ID";
            case ROW_REGISTERED: return AstraStrings.t("Регистрация", "Registered");
            case ROW_STREAK: return AstraStrings.t("Огонёк", "Streak");
            default: return AstraStrings.t("Дата-центр", "Data center");
        }
    }

    /** The text of an AstraGram row in a profile, null when there is nothing to show. */
    public static String rowText(int account, int row, TLGen_User user, TLGen_Chat chat) {
        switch (row) {
            case ROW_ID:
                if (!AstraConfig.showPeerId || user != null && user.self) {
                    return null;
                }
                return user != null ? "" + user.id : chat != null ? "" + AstraMessageDetails.botApiId(account, -chat.id) : null;
            case ROW_REGISTERED:
                return AstraConfig.showRegistrationDate && user != null && !user.self ? registered(account, user) : null;
            case ROW_STREAK:
                return user != null && !user.bot && !user.self && !user.support && !user.deleted ? AstraStreaks.summary(account, user.id) : null;
            default: {
                if (!AstraConfig.showDataCenter || user != null && user.self) {
                    return null;
                }
                int center = user != null && user.photo != null ? user.photo.dc_id : chat != null && chat.photo != null ? chat.photo.dc_id : 0;
                if (center <= 0) {
                    return null;
                }
                return "DC" + center + (center == 1 || center == 3 ? AstraStrings.t(", Майами", ", Miami") : center == 2 || center == 4 ? AstraStrings.t(", Амстердам", ", Amsterdam") : center == 5 ? AstraStrings.t(", Сингапур", ", Singapore") : "");
            }
        }
    }

    private static String registered(int account, TLGen_User user) {
        TLGen_UserFull full = org.telegram.messenger.MessagesController.getInstance(account).getUserFull(user.id);
        String month = full != null && full.settings != null ? full.settings.registration_month : null;
        if (month != null) {
            String[] parts = month.split("\\.");
            if (parts.length == 2) {
                int index = org.telegram.messenger.Utilities.parseInt(parts[0]);
                if (index >= 1 && index <= 12) {
                    return monthName(index - 1) + " " + parts[1];
                }
            }
        }
        long approximate = AstraMessageDetails.registrationDate(user.id);
        if (approximate <= 0) {
            return null;
        }
        Calendar calendar = Calendar.getInstance();
        calendar.setTimeInMillis(approximate * 1000L);
        return "≈ " + monthName(calendar.get(Calendar.MONTH)) + " " + calendar.get(Calendar.YEAR);
    }

    private static String monthName(int month) {
        Locale locale = AstraStrings.ru() ? new Locale("ru") : Locale.ENGLISH;
        Calendar calendar = Calendar.getInstance();
        calendar.set(2020, month, 1);
        String name = new java.text.SimpleDateFormat(AstraStrings.ru() ? "LLLL" : "MMMM", locale).format(calendar.getTime());
        return name.substring(0, 1).toUpperCase(locale) + name.substring(1);
    }
}
