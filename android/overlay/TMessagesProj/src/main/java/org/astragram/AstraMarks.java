package org.astragram;

import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextPaint;
import android.text.TextUtils;
import android.text.style.CharacterStyle;
import android.text.style.ReplacementSpan;

import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.time.FastDateFormat;

import java.util.Locale;

/** What a message shows about itself: the deleted and edited marks, seconds, and the text it had before an edit. */
public class AstraMarks {
    private static FastDateFormat seconds;
    private static String secondsPattern;

    /** The previous text above an edited message: Telegram's own strings are matched against this span to skip it. */
    private static class PreviousSpan extends CharacterStyle {
        @Override
        public void updateDrawState(TextPaint paint) {
            paint.setAlpha(paint.getAlpha() * 55 / 100);
            paint.setStrikeThruText(true);
        }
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
        if (!AstraConfig.showPreviousText || text == null || message.translated || message.summarized || message.messageOwner == null || message.getId() <= 0) {
            return text;
        }
        String previous = AstraDeleted.previousText(message.currentAccount, message.getDialogId(), message.getId());
        if (TextUtils.isEmpty(previous) || previous.equals(message.messageOwner.message)) {
            return text;
        }
        SpannableStringBuilder result = new SpannableStringBuilder(previous).append("\n");
        result.setSpan(new PreviousSpan(), 0, previous.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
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
        if (AstraDeleted.isDeleted(message) || AstraDeleted.isDeleted(current)) {
            String mark = AstraConfig.deletedMark();
            if (!mark.isEmpty()) {
                return mark + " " + time;
            }
        }
        if (AstraConfig.doubleBottomMark && message != null && message.messageOwner != null && AstraDoubleBottom.secret(message.messageOwner.message) != null) {
            return "• " + time;
        }
        return time;
    }

    public static boolean hidesReactions(MessageObject message) {
        if (!AstraConfig.hideReactionsPrivate && !AstraConfig.hideReactionsGroups && !AstraConfig.hideReactionsChannels) {
            return false;
        }
        long dialogId = message.getDialogId();
        if (dialogId > 0) {
            return AstraConfig.hideReactionsPrivate;
        }
        org.telegram.tgnet.TLRPC.Chat chat = org.telegram.messenger.MessagesController.getInstance(message.currentAccount).getChat(-dialogId);
        return org.telegram.messenger.ChatObject.isChannelAndNotMegaGroup(chat) ? AstraConfig.hideReactionsChannels : AstraConfig.hideReactionsGroups;
    }
}
