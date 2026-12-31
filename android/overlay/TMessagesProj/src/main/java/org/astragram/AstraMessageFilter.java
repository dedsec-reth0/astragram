package org.astragram;

import android.content.Context;
import android.util.LruCache;
import android.view.View;

import org.telegram.messenger.MessageObject;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;

import java.util.ArrayList;
import java.util.HashSet;

/** Messages the user does not want to see. Their rows stay in the chat, empty, so that loading works as before. */
public class AstraMessageFilter {
    public static final int VIEW_TYPE = 990;

    private static ArrayList<String> compiledFrom;
    private static final ArrayList<String> words = new ArrayList<>();
    private static final ArrayList<AstraRegex> expressions = new ArrayList<>();
    private static HashSet<String> hidden;

    /** Text -> whether it matches: a chat asks about every message each time it lays itself out. */
    private static final LruCache<String, Boolean> answers = new LruCache<>(500);

    public static View emptyRow(Context context) {
        return new View(context) {
            @Override
            protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
                setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), 0);
            }
        };
    }

    private static AstraRegex expression(String filter) {
        return AstraRegex.compile(filter.substring(1, filter.length() - 1));
    }

    private static boolean isExpression(String filter) {
        return filter.length() >= 2 && filter.startsWith("/") && filter.endsWith("/");
    }

    public static boolean isValid(String filter) {
        filter = filter.trim();
        if (isExpression(filter)) {
            AstraRegex expression = expression(filter);
            if (expression == null) {
                return false;
            }
            expression.release();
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
        for (AstraRegex expression : expressions) {
            expression.release();
        }
        expressions.clear();
        answers.evictAll();
        for (String value : filters) {
            String filter = value.trim();
            if (filter.isEmpty()) {
                continue;
            }
            if (isExpression(filter)) {
                AstraRegex expression = expression(filter);
                if (expression != null) {
                    expressions.add(expression);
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
        Boolean known = answers.get(text);
        if (known == null) {
            answers.put(text, known = finds(text));
        }
        return known;
    }

    private static boolean finds(String text) {
        String lower = text.toLowerCase();
        for (String word : words) {
            if (lower.contains(word)) {
                return true;
            }
        }
        for (AstraRegex expression : expressions) {
            if (expression.find(text)) {
                return true;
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
        NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, org.telegram.messenger.MessagesController.UPDATE_MASK_MESSAGE_TEXT);
    }

    public static boolean hasHidden() {
        return !hidden().isEmpty();
    }

    static int hiddenCount() {
        return hidden().size();
    }

    public static void unhideAll() {
        hidden().clear();
        AstraConfig.prefs().edit().remove("hiddenMessages").apply();
        AstraConfig.notifyChanged();
        changed();
    }

    /** Other messages are hidden now: the open chats and the chat lists show it. */
    static void changed() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.astraMessagesChanged, 0L, null);
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, org.telegram.messenger.MessagesController.UPDATE_MASK_MESSAGE_TEXT);
            }
        }
    }

    /** Whether the chat list may not show its last message, which can be an album. */
    public static boolean hidesLast(MessageObject message, ArrayList<MessageObject> group) {
        if (group != null) {
            for (int i = 0; i < group.size(); i++) {
                if (hides(group.get(i))) {
                    return true;
                }
            }
        }
        return hides(message);
    }

    /** An album goes whole when one of its captions is filtered out; an item hidden by hand goes alone. */
    public static boolean hides(MessageObject message, MessageObject.GroupedMessages group) {
        if (hides(message)) {
            return true;
        }
        if (group == null) {
            return false;
        }
        for (int i = 0; i < group.messages.size(); i++) {
            MessageObject other = group.messages.get(i);
            if (other != message && !isHidden(other) && hides(other)) {
                return true;
            }
        }
        return false;
    }

    private static boolean isHidden(MessageObject message) {
        return !hidden().isEmpty() && message.getId() > 0 && hidden.contains(key(message.currentAccount, message.getDialogId(), message.getId()));
    }

    public static boolean hides(MessageObject message) {
        if (message == null || message.messageOwner == null || message.isDateObject || message.isSponsored() || message.scheduled) {
            return false;
        }
        if (isHidden(message)) {
            return true;
        }
        if (message.isOutOwner() || message.isOut()) {
            return false;
        }
        long from = message.getFromChatId();
        if (AstraConfig.hideBlockedUsersMessages && from != message.getDialogId() && AstraBlocked.has(message.currentAccount, from)) {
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
