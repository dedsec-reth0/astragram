package org.astragram;

import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.text.Spanned;
import android.text.SpannableStringBuilder;
import android.text.TextPaint;
import android.text.style.CharacterStyle;
import android.text.style.ReplacementSpan;
import android.text.style.UpdateAppearance;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;

import java.util.HashMap;
import java.util.Iterator;

/**
 * What AstraGram draws over what Telegram knows of a person: a worn gift or a Local Premium status beside the name, the
 * colours of the name and the profile, badges. Telegram's own objects are never changed (they are stored and sent), the
 * places that draw them ask here instead.
 */
public class AstraLooks {
    /** What Telegram draws for people without these; looked up while drawing, so replaced as a whole. */
    private static volatile HashMap<Long, TLRPC.EmojiStatus> statuses = new HashMap<>();
    private static volatile HashMap<Long, JSONObject> premium = new HashMap<>();

    static void rebuild() {
        HashMap<Long, TLRPC.EmojiStatus> result = new HashMap<>();
        HashMap<Long, JSONObject> looks = new HashMap<>();
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (!UserConfig.getInstance(account).isClientActivated()) {
                continue;
            }
            JSONObject all = AstraOwn.others(account, "premiumLooks");
            for (Iterator<String> i = all.keys(); i.hasNext(); ) {
                String id = i.next();
                JSONObject look = all.optJSONObject(id);
                if (look == null) {
                    continue;
                }
                looks.put(Long.parseLong(id), look);
                if (look.has("status") && (look.optLong("statusUntil") == 0 || look.optLong("statusUntil") > AstraOwn.now())) {
                    result.put(Long.parseLong(id), emoji(AstraBot.big(look, "status")));
                }
            }
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            JSONObject look = AstraLocalPremium.look(account);
            if (look != null) {
                long id = UserConfig.getInstance(account).getClientUserId();
                looks.put(id, look);
                if (look.has("status") && (look.optLong("statusUntil") == 0 || look.optLong("statusUntil") > AstraOwn.now())) {
                    result.put(id, emoji(AstraBot.big(look, "status")));
                }
            }
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (!UserConfig.getInstance(account).isClientActivated()) {
                continue;
            }
            JSONObject all = AstraOwn.others(account, "worn");
            for (Iterator<String> i = all.keys(); i.hasNext(); ) {
                String id = i.next();
                JSONObject worn = all.optJSONObject(id);
                TLRPC.EmojiStatus status = worn == null ? null : worn(account, worn);
                if (status != null) {
                    result.put(Long.parseLong(id), status);
                }
            }
        }
        statuses = result;
        premium = looks;
    }

    private static TLRPC.EmojiStatus emoji(long id) {
        TLRPC.TL_emojiStatus status = new TLRPC.TL_emojiStatus();
        status.document_id = id;
        return status;
    }

    private static TLRPC.EmojiStatus worn(int account, JSONObject worn) {
        long id = AstraBot.big(worn, "gift");
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, id);
        if (gift == null || gift.sticker == null) {
            return null;
        }
        JSONObject look = worn.optJSONObject("u");
        TL_stars.TL_starGiftUnique unique = look == null ? null : AstraGifts.unique(account, id, look, 0);
        if (unique == null) {
            return gift.sticker.file_reference == null || gift.sticker.file_reference.length == 0 ? null : emoji(gift.sticker.id);
        }
        TLRPC.TL_emojiStatusCollectible status = new TLRPC.TL_emojiStatusCollectible();
        status.collectible_id = unique.id;
        // Names draw Telegram's files only: a colour made here stays the gift's own there.
        TLRPC.Document model = ((TL_stars.starGiftAttributeModel) unique.attributes.get(0)).document;
        status.document_id = model.file_reference == null || model.file_reference.length == 0 ? gift.sticker.id : model.id;
        status.title = unique.title + " #" + unique.num;
        status.slug = "";
        status.pattern_document_id = ((TL_stars.starGiftAttributePattern) unique.attributes.get(1)).document.id;
        TL_stars.starGiftAttributeBackdrop backdrop = (TL_stars.starGiftAttributeBackdrop) unique.attributes.get(2);
        status.center_color = backdrop.center_color;
        status.edge_color = backdrop.edge_color;
        status.pattern_color = backdrop.pattern_color;
        status.text_color = backdrop.text_color;
        return status;
    }

    public static TLRPC.EmojiStatus status(TLRPC.User user) {
        if (user == null) {
            return null;
        }
        TLRPC.EmojiStatus status = statuses.get(user.id);
        return status == null ? user.emoji_status : status;
    }

    /** Local Premium, this account's own or that of somebody whose AstraGram shared it. */
    public static boolean looksPremium(int account, TLRPC.User user) {
        return premium.containsKey(user.id) && (user.id != UserConfig.getInstance(account).getClientUserId() || AstraLocalPremium.is(account));
    }

    /** nameColor, backgroundEmoji, profileColor or profileBackgroundEmoji of a Local Premium look; `value` without one. */
    public static long premium(TLRPC.User user, String key, long value) {
        JSONObject look = user == null ? null : premium.get(user.id);
        return look != null && look.has(key) ? AstraBot.big(look, key) : value;
    }

    // Names.

    /** The name with AstraGram's badges, and with the colours of AstraGram Plus. */
    public static CharSequence name(int account, long userId, CharSequence name) {
        if (userId <= 0 || name == null) {
            return name;
        }
        JSONObject plus = AstraPlus.look(account, userId);
        SpannableStringBuilder result = colored(name, plus);
        String check = AstraOwn.nameSuffix(account, userId);
        if (!check.isEmpty()) {
            result = result == null ? new SpannableStringBuilder(name) : result;
            result.append(check);
        }
        if (plus != null && "plus".equals(plus.optString("badge"))) {
            result = badge(result == null ? new SpannableStringBuilder(name) : result, true);
        } else if (AstraBadges.has(userId)) {
            result = badge(result == null ? new SpannableStringBuilder(name) : result, false);
        }
        return result == null ? name : result;
    }

    /** The name in the colours of a look; null without them. */
    private static SpannableStringBuilder colored(CharSequence name, JSONObject plus) {
        JSONArray colors = plus == null ? null : plus.optJSONArray("name");
        if (colors == null || colors.length() < 2) {
            return null;
        }
        int[] values = new int[colors.length()];
        for (int i = 0; i < values.length; i++) {
            values[i] = 0xff000000 | colors.optInt(i);
        }
        SpannableStringBuilder result = new SpannableStringBuilder(name);
        result.setSpan(new Gradient(values, name.toString()), 0, name.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return result;
    }

    /** The name as somebody with this look has it. */
    static CharSequence dressed(CharSequence name, JSONObject plus) {
        SpannableStringBuilder result = colored(name, plus);
        if ("plus".equals(plus.optString("badge"))) {
            result = badge(result == null ? new SpannableStringBuilder(name) : result, true);
        }
        return result == null ? name : result;
    }

    private static SpannableStringBuilder badge(SpannableStringBuilder text, boolean plus) {
        text.append(" ");
        text.append("A");
        text.setSpan(new Badge(plus), text.length() - 1, text.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return text;
    }

    private static class Gradient extends CharacterStyle implements UpdateAppearance {
        private final int[] colors;
        private final String text;
        private Shader shader;
        private float size;

        Gradient(int[] colors, String text) {
            this.colors = colors;
            this.text = text;
        }

        @Override
        public void updateDrawState(TextPaint paint) {
            if (shader == null || size != paint.getTextSize()) {
                size = paint.getTextSize();
                shader = new LinearGradient(0, 0, Math.max(1, paint.measureText(text)), 0, colors, null, Shader.TileMode.CLAMP);
            }
            paint.setShader(shader);
        }
    }

    /** AstraGram's star in a circle, or the plus of AstraGram Plus. */
    static class Badge extends ReplacementSpan {
        private final boolean plus;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

        Badge(boolean plus) {
            this.plus = plus;
        }

        @Override
        public int getSize(Paint paint, CharSequence text, int start, int end, Paint.FontMetricsInt metrics) {
            return Math.round(paint.getTextSize() * 0.95f);
        }

        @Override
        public void draw(Canvas canvas, CharSequence text, int start, int end, float x, int top, int y, int bottom, Paint textPaint) {
            float size = textPaint.getTextSize() * 0.95f;
            float center = y - textPaint.getTextSize() * 0.36f;
            paint.setShader(new LinearGradient(x, center - size / 2, x + size, center + size / 2, plus ? new int[]{0xffffb02e, 0xffff5f6d, 0xffb04dff} : new int[]{0xff9a5cff, 0xff4f7dff}, null, Shader.TileMode.CLAMP));
            canvas.drawCircle(x + size / 2, center, size / 2, paint);
            paint.setShader(null);
            paint.setColor(0xffffffff);
            if (plus) {
                float half = size * 0.27f, thick = size * 0.065f;
                canvas.drawRoundRect(x + size / 2 - half, center - thick, x + size / 2 + half, center + thick, thick, thick, paint);
                canvas.drawRoundRect(x + size / 2 - thick, center - half, x + size / 2 + thick, center + half, thick, thick, paint);
            } else {
                Path path = new Path();
                for (int i = 0; i < 8; i++) {
                    double angle = Math.PI / 4 * i - Math.PI / 2;
                    float radius = size * (i % 2 == 0 ? 0.34f : 0.11f);
                    float px = x + size / 2 + (float) Math.cos(angle) * radius;
                    float py = center + (float) Math.sin(angle) * radius;
                    if (i == 0) {
                        path.moveTo(px, py);
                    } else {
                        path.lineTo(px, py);
                    }
                }
                path.close();
                canvas.drawPath(path, paint);
            }
        }
    }
}
