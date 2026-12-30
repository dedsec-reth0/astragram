package org.astragram;

import android.content.Context;
import android.view.View;

import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Messages the user does not want to see. Their rows stay in the chat, empty, so that loading works as before. */
public class AstraMessageFilter {
    public static final int VIEW_TYPE = 990;

    private static ArrayList<String> compiledFrom;
    private static final ArrayList<String> words = new ArrayList<>();
    private static final ArrayList<Pattern> expressions = new ArrayList<>();
    private static HashSet<String> hidden;

    /** Stops an expression like (a+)+$ that would take minutes on an unlucky text. */
    private static class Limited implements CharSequence {
        private final CharSequence text;
        private final long deadline;

        Limited(CharSequence text, long deadline) {
            this.text = text;
            this.deadline = deadline;
        }

        @Override
        public int length() {
            return text.length();
        }

        @Override
        public char charAt(int index) {
            if (System.nanoTime() > deadline) {
                throw new IllegalStateException("timeout");
            }
            return text.charAt(index);
        }

        @Override
        public CharSequence subSequence(int start, int end) {
            return new Limited(text.subSequence(start, end), deadline);
        }

        @Override
        public String toString() {
            return text.toString();
        }
    }

    public static View emptyRow(Context context) {
        return new View(context) {
            @Override
            protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
                setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), 0);
            }
        };
    }

    private static Pattern pattern(String filter) {
        return Pattern.compile(filter.substring(1, filter.length() - 1), Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
    }

    private static boolean isExpression(String filter) {
        return filter.length() >= 2 && filter.startsWith("/") && filter.endsWith("/");
    }

    public static boolean isValid(String filter) {
        filter = filter.trim();
        if (isExpression(filter)) {
            try {
                pattern(filter);
            } catch (Throwable e) {
                return false;
            }
        }
        return !filter.isEmpty();
    }

    private static synchronized void compile() {
        ArrayList<String> filters = AstraConfig.messageFilters;
        if (filters.equals(compiledFrom)) {
            return;
        }
        compiledFrom = new ArrayList<>(filters);
        words.clear();
        expressions.clear();
        for (String value : filters) {
            String filter = value.trim();
            if (filter.isEmpty()) {
                continue;
            }
            if (isExpression(filter)) {
                try {
                    expressions.add(pattern(filter));
                } catch (Throwable ignore) {
                }
            } else {
                words.add(filter.toLowerCase());
            }
        }
    }

    public static synchronized boolean matches(String text) {
        if (!AstraConfig.messageFiltersEnabled || AstraConfig.messageFilters.isEmpty() || text == null || text.isEmpty()) {
            return false;
        }
        compile();
        String lower = text.toLowerCase();
        for (String word : words) {
            if (lower.contains(word)) {
                return true;
            }
        }
        for (Pattern expression : expressions) {
            try {
                Matcher matcher = expression.matcher(new Limited(text, System.nanoTime() + 20_000_000L));
                if (matcher.find()) {
                    return true;
                }
            } catch (Throwable ignore) {
            }
        }
        return false;
    }

    private static synchronized HashSet<String> hidden() {
        if (hidden == null) {
            hidden = new HashSet<>(AstraConfig.prefs().getStringSet("hiddenMessages", new HashSet<>()));
        }
        return hidden;
    }

    private static String key(int account, long dialogId, int id) {
        return UserConfig.getInstance(account).getClientUserId() + "_" + dialogId + "_" + id;
    }

    /** "Hide message": on this device only. */
    public static void hide(int account, long dialogId, ArrayList<Integer> ids) {
        HashSet<String> set = hidden();
        for (Integer id : ids) {
            set.add(key(account, dialogId, id));
        }
        AstraConfig.prefs().edit().putStringSet("hiddenMessages", new HashSet<>(set)).apply();
        NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.astraMessagesChanged, dialogId, ids);
    }

    public static boolean hasHidden() {
        return !hidden().isEmpty();
    }

    public static void unhideAll() {
        hidden().clear();
        AstraConfig.prefs().edit().remove("hiddenMessages").apply();
    }

    public static boolean hides(MessageObject message) {
        if (message == null || message.messageOwner == null || message.isDateObject || message.isSponsored() || message.scheduled) {
            return false;
        }
        if (!hidden().isEmpty() && message.getId() > 0 && hidden.contains(key(message.currentAccount, message.getDialogId(), message.getId()))) {
            return true;
        }
        if (message.isOutOwner() || message.isOut()) {
            return false;
        }
        long from = message.getFromChatId();
        if (AstraConfig.hideBlockedUsersMessages && from != message.getDialogId() && MessagesController.getInstance(message.currentAccount).blockePeers.indexOfKey(from) >= 0) {
            return true;
        }
        if (AstraConfig.hideStickersFromOthers && message.isAnyKindOfSticker() && !message.isAnimatedEmojiStickers()) {
            return true;
        }
        if (AstraConfig.hideGifsFromOthers && message.isGif()) {
            return true;
        }
        if (AstraPlugins.hides(message)) {
            return true;
        }
        return matches(message.messageOwner.message);
    }
}
