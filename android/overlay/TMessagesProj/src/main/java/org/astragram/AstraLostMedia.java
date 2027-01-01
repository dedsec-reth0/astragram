package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.text.TextPaint;
import android.view.View;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.WeakHashMap;

/**
 * View-once and self-destructing media whose file is gone for good: the server's copy of the message has none any more
 * (it was opened), and neither does this device. Its download would spin forever, so the chat says that the file was not
 * kept. Only the server's own answer marks a message.
 */
public class AstraLostMedia {
    private static final long PRESENT = 10 * 60 * 1000L;
    private static final int MAX = 1000;

    private static final HashMap<Long, LinkedHashSet<String>> lost = new HashMap<>();
    private static final HashMap<String, Long> present = new HashMap<>();
    private static final HashSet<String> asking = new HashSet<>();
    private static final java.util.Set<View> waiting = Collections.newSetFromMap(new WeakHashMap<>());

    private static Paint background;
    private static TextPaint text;
    private static Drawable eye;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_lost", Context.MODE_PRIVATE);
    }

    private static String key(MessageObject message) {
        return message.getDialogId() + "_" + message.getId();
    }

    private static LinkedHashSet<String> lost(int account) {
        long user = UserConfig.getInstance(account).getClientUserId();
        LinkedHashSet<String> set = lost.get(user);
        if (set == null) {
            set = new LinkedHashSet<>();
            for (String key : prefs().getString("lost" + AstraBot.userId(account), "").split(",")) {
                if (!key.isEmpty()) {
                    set.add(key);
                }
            }
            lost.put(user, set);
        }
        return set;
    }

    /** Received media that the server gives out until it is opened; there is such media in private chats only. */
    private static boolean isCandidate(MessageObject message) {
        return message != null && message.messageOwner != null && message.getId() > 0 && message.getDialogId() > 0 && !message.isOut() && !message.scheduled && message.isSecretMedia()
            && !message.mediaExists && !message.attachPathExists;
    }

    public static boolean isLost(MessageObject message) {
        return isCandidate(message) && lost(message.currentAccount).contains(key(message));
    }

    /** A chat row shows the message: asks the server once whether its file is still there. */
    public static void shown(View cell, MessageObject message) {
        if (!isCandidate(message) || AstraRemoteConfig.isOff("lostMedia")) {
            return;
        }
        int account = message.currentAccount;
        String key = key(message);
        String asked = UserConfig.getInstance(account).getClientUserId() + "_" + key;
        Long date = present.get(asked);
        if (lost(account).contains(key) || date != null && Math.abs(System.currentTimeMillis() - date) < PRESENT) {
            return;
        }
        waiting.add(cell);
        if (!asking.add(asked)) {
            return;
        }
        Utilities.globalQueue.postRunnable(() -> {
            boolean here = AstraMedia.local(message) != null || AstraKeptMedia.has(account, message.messageOwner);
            AndroidUtilities.runOnUIThread(() -> {
                if (here) {
                    present.put(asked, System.currentTimeMillis());
                    asking.remove(asked);
                    return;
                }
                TLMethod_messages_getMessages request = new TLMethod_messages_getMessages();
                TLGen_InputMessage_inputMessageID input = new TLGen_InputMessage_inputMessageID();
                input.id = message.getId();
                request.id.add(input);
                ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
                    asking.remove(asked);
                    if (response instanceof TLGen_messages_Messages) {
                        answer(account, key, asked, message.getId(), (TLGen_messages_Messages) response);
                    }
                }));
            });
        });
    }

    private static void answer(int account, String key, String asked, int id, TLGen_messages_Messages messages) {
        for (TLRPC.Message message : messages.messages) {
            if (message.id != id || message instanceof TLRPC.TL_messageEmpty) {
                continue;
            }
            if (isExpired(message.media)) {
                note(account, key);
            } else {
                present.put(asked, System.currentTimeMillis());
            }
        }
    }

    private static boolean isExpired(TLRPC.MessageMedia media) {
        if (media instanceof TLRPC.TL_messageMediaPhoto) {
            return media.photo == null || media.photo instanceof TLRPC.TL_photoEmpty;
        }
        return media instanceof TLRPC.TL_messageMediaDocument && (media.document == null || media.document instanceof TLRPC.TL_documentEmpty);
    }

    static void onLogout(int account) {
        lost.remove(UserConfig.getInstance(account).getClientUserId());
        prefs().edit().remove("lost" + AstraBot.userId(account)).apply();
    }

    static void note(int account, String key) {
        LinkedHashSet<String> set = lost(account);
        if (!set.add(key)) {
            return;
        }
        while (set.size() > MAX) {
            set.remove(set.iterator().next());
        }
        prefs().edit().putString("lost" + AstraBot.userId(account), String.join(",", set)).apply();
        for (View cell : waiting) {
            cell.invalidate();
        }
        waiting.clear();
    }

    /** The label over a photo, a video or a round video, the crossed out sign on a voice message. */
    public static void draw(Canvas canvas, MessageObject message, RectF image, RectF button, int circle, int sign) {
        if (!isLost(message)) {
            return;
        }
        if (background == null) {
            background = new Paint(Paint.ANTI_ALIAS_FLAG);
            text = new TextPaint(Paint.ANTI_ALIAS_FLAG);
            text.setColor(0xFFFFFFFF);
            text.setTypeface(AndroidUtilities.bold());
            eye = ApplicationLoader.applicationContext.getResources().getDrawable(R.drawable.msg_spoiler_off).mutate();
        }
        if (message.isVoice()) {
            background.setColor(circle);
            canvas.drawCircle(button.centerX(), button.centerY(), button.width() / 2f, background);
            sign(canvas, button.centerX(), button.centerY(), AndroidUtilities.dp(24), sign);
            return;
        }
        String label = AstraStrings.t("Файл не сохранился", "File not saved");
        text.setTextSize(AndroidUtilities.dp(13));
        float width = text.measureText(label) + AndroidUtilities.dp(24);
        if (width > image.width() - AndroidUtilities.dp(8)) {
            text.setTextSize(AndroidUtilities.dp(13) * (image.width() - AndroidUtilities.dp(16)) / width);
            width = text.measureText(label) + AndroidUtilities.dp(16);
        }
        float x = image.centerX(), y = image.centerY();
        background.setColor(0xB3000000);
        canvas.drawCircle(x, y - AndroidUtilities.dp(20), AndroidUtilities.dp(25), background);
        sign(canvas, x, y - AndroidUtilities.dp(20), AndroidUtilities.dp(26), 0xFFFFFFFF);
        AndroidUtilities.rectTmp.set(x - width / 2, y + AndroidUtilities.dp(14), x + width / 2, y + AndroidUtilities.dp(40));
        canvas.drawRoundRect(AndroidUtilities.rectTmp, AndroidUtilities.dp(13), AndroidUtilities.dp(13), background);
        canvas.drawText(label, x - text.measureText(label) / 2, y + AndroidUtilities.dp(27) - (text.ascent() + text.descent()) / 2, text);
    }

    private static void sign(Canvas canvas, float x, float y, int size, int color) {
        eye.setColorFilter(new PorterDuffColorFilter(color, PorterDuff.Mode.SRC_IN));
        eye.setBounds((int) x - size / 2, (int) y - size / 2, (int) x + size / 2, (int) y + size / 2);
        eye.draw(canvas);
    }

    /** A tap on such media says what happened to it. False: the tap is Telegram's. */
    public static boolean tapped(Context context, MessageObject message) {
        if (!isLost(message)) {
            return false;
        }
        String title;
        if (message.isRoundVideo()) {
            title = AstraStrings.t("Кружок не сохранился", "Video Message Wasn't Saved");
        } else if (message.isVoice()) {
            title = AstraStrings.t("Голосовое не сохранилось", "Voice Message Wasn't Saved");
        } else if (message.isVideo()) {
            title = AstraRemoteConfig.text("lostMedia.video.title", AstraStrings.t("Видео не сохранилось", "Video Wasn't Saved"));
        } else {
            title = AstraRemoteConfig.text("lostMedia.photo.title", AstraStrings.t("Фото не сохранилось", "Photo Wasn't Saved"));
        }
        AstraUI.message(context, title, AstraRemoteConfig.text(message.isRoundVideo() || message.isVoice() ? "lostMedia.once.text" : "lostMedia.text", AstraStrings.t(
            "Это сообщение уже открывали, а после просмотра Telegram удаляет файл со своего сервера. На этом устройстве копии тоже нет. Вернуть файл нельзя.\n\nНовые одноразовые медиа AstraGram хранит отдельно от кэша.",
            "This message was already opened, and Telegram deletes the file from its server after that. There is no copy on this device either. The file can't be recovered.\n\nAstraGram keeps new view-once media apart from the cache.")));
        return true;
    }
}
