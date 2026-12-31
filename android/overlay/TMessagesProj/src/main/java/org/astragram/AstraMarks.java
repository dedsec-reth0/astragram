package org.astragram;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextUtils;
import android.text.style.ReplacementSpan;
import android.util.SparseArray;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.Emoji;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ImageReceiver;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.time.FastDateFormat;
import org.telegram.ui.ActionBar.MessageDrawable;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.QuoteSpan;
import org.telegram.ui.Components.TypefaceSpan;

import java.util.ArrayList;
import java.util.ArrayList;
import java.util.Locale;

/** What a message shows about itself: the deleted and edited marks, seconds, and the text it had before an edit. */
public class AstraMarks {
    private static FastDateFormat seconds;
    private static String secondsPattern;

    /** Lies over the previous text above an edited message, so that it can be taken off again. */
    private static class PreviousSpan {
    }

    public static CharSequence withoutPrevious(CharSequence text) {
        if (!(text instanceof Spanned)) {
            return text;
        }
        Spanned spanned = (Spanned) text;
        PreviousSpan[] spans = spanned.getSpans(0, text.length(), PreviousSpan.class);
        if (spans.length == 0) {
            return text;
        }
        SpannableStringBuilder result = new SpannableStringBuilder(text);
        int end = Math.min(result.length(), result.getSpanEnd(spans[0]) + 1);
        result.delete(0, end);
        return result;
    }

    public static CharSequence withPrevious(MessageObject message, CharSequence text) {
        if (text == null || message.translated || message.summarized || message.messageOwner == null || message.getId() <= 0 || message.isOut()) {
            return text;
        }
        if (!AstraConfig.showPreviousText && !AstraReveal.isRevealed(message.currentAccount, message.getDialogId())) {
            return text;
        }
        String previous = AstraDeleted.previousText(message.currentAccount, message.getDialogId(), message.getId());
        if (TextUtils.isEmpty(previous) || previous.equals(message.messageOwner.message)) {
            return text;
        }
        ArrayList<TLRPC.MessageEntity> entities = AstraDeleted.previousEntities(message.currentAccount, message.getDialogId(), message.getId(), previous);
        SpannableStringBuilder result = new SpannableStringBuilder(previous);
        MessageObject.addEntitiesToText(result, entities, false, false, false, false);
        CharSequence body = AstraLook.filterZalgo(result);
        if (Theme.chat_msgTextPaint != null) {
            body = Emoji.replaceEmoji(body, Theme.chat_msgTextPaint.getFontMetricsInt(), false);
            body = MessageObject.replaceAnimatedEmoji(body, entities, Theme.chat_msgTextPaint.getFontMetricsInt());
        }
        String title = AstraStrings.t("Было", "Before");
        result = new SpannableStringBuilder(title).append("\n").append(body);
        result.setSpan(new TypefaceSpan(AndroidUtilities.bold()), 0, title.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        int end = result.length();
        QuoteSpan.putQuote(result, 0, end, previous.length() > 400);
        result.setSpan(new PreviousSpan(), 0, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        result.append("\n");
        return result.append(text);
    }

    public static FastDateFormat formatter() {
        if (!AstraConfig.showMessageSeconds) {
            return LocaleController.getInstance().getFormatterDay();
        }
        String pattern = LocaleController.is24HourFormat ? "HH:mm:ss" : "h:mm:ss a";
        if (seconds == null || !pattern.equals(secondsPattern)) {
            secondsPattern = pattern;
            seconds = FastDateFormat.getInstance(pattern, Locale.US);
        }
        return seconds;
    }

    public static String edited() {
        String mark = AstraConfig.editedMark == null ? "" : AstraConfig.editedMark.trim();
        return mark.isEmpty() ? LocaleController.getString(R.string.EditedMessage) : mark;
    }

    public static String time(MessageObject current, MessageObject message, boolean edited, String time) {
        if (AstraConfig.doubleBottomMark && message != null && message.messageOwner != null && AstraDoubleBottom.secret(message.messageOwner.message) != null) {
            time = "· " + time;
        }
        if (AstraDeleted.isDeleted(message) || AstraDeleted.isDeleted(current)) {
            String mark = AstraConfig.deletedMark();
            if (!mark.isEmpty()) {
                return mark + " " + time;
            }
        }
        return time;
    }

    // A message kept after its deletion stands out: its bubble is see-through and has a red outline along its own shape.

    public static final float DELETED_FILL = 0.45f;
    private static Paint outline;

    /** An album is marked only when all of it is deleted. */
    public static boolean isDeleted(MessageObject.GroupedMessages group) {
        if (group == null || group.messages.isEmpty()) {
            return false;
        }
        for (int i = 0; i < group.messages.size(); i++) {
            if (!AstraDeleted.isDeleted(group.messages.get(i))) {
                return false;
            }
        }
        return true;
    }

    public static boolean hasDeleted(MessageObject.GroupedMessages group) {
        if (group != null) {
            for (int i = 0; i < group.messages.size(); i++) {
                if (AstraDeleted.isDeleted(group.messages.get(i))) {
                    return true;
                }
            }
        }
        return false;
    }

    /** 0: none of what is going to be removed is a kept deleted message, 1: some, 2: all. */
    public static int deletedPart(MessageObject message, MessageObject.GroupedMessages group, SparseArray<MessageObject>[] selected) {
        ArrayList<MessageObject> messages = new ArrayList<>();
        if (group != null) {
            messages.addAll(group.messages);
        } else if (message != null) {
            messages.add(message);
        } else if (selected != null) {
            for (SparseArray<MessageObject> part : selected) {
                for (int i = 0; i < part.size(); i++) {
                    messages.add(part.valueAt(i));
                }
            }
        }
        int deleted = 0;
        for (MessageObject one : messages) {
            if (AstraDeleted.isDeleted(one)) {
                deleted++;
            }
        }
        return deleted == 0 ? 0 : deleted == messages.size() ? 2 : 1;
    }

    private static Paint outline(float alpha) {
        if (outline == null) {
            outline = new Paint(Paint.ANTI_ALIAS_FLAG);
            outline.setStyle(Paint.Style.STROKE);
        }
        outline.setColor(0xFFFF3B30);
        outline.setAlpha((int) (255 * alpha));
        outline.setStrokeWidth(AndroidUtilities.dp(2));
        return outline;
    }

    public static void drawOutline(Canvas canvas, MessageDrawable bubble, float alpha) {
        bubble.draw(canvas, outline(alpha));
    }

    public static void drawRing(Canvas canvas, ImageReceiver video) {
        canvas.drawCircle(video.getCenterX(), video.getCenterY(), video.getImageWidth() / 2f, outline(1f));
    }

    public static boolean hidesReactions(MessageObject message) {
        if (!AstraConfig.hideReactionsPrivate && !AstraConfig.hideReactionsGroups && !AstraConfig.hideReactionsChannels) {
            return false;
        }
        long dialogId = message.getDialogId();
        if (dialogId > 0) {
            if (dialogId == org.telegram.messenger.UserConfig.getInstance(message.currentAccount).getClientUserId()) {
                return false; // the tags of Saved Messages
            }
            return AstraConfig.hideReactionsPrivate;
        }
        org.telegram.tgnet.TLRPC.Chat chat = org.telegram.messenger.MessagesController.getInstance(message.currentAccount).getChat(-dialogId);
        return org.telegram.messenger.ChatObject.isChannelAndNotMegaGroup(chat) ? AstraConfig.hideReactionsChannels : AstraConfig.hideReactionsGroups;
    }
}
