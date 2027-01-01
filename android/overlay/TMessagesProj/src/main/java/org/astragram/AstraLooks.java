package org.astragram;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Shader;
import android.graphics.drawable.Drawable;
import android.text.Spanned;
import android.text.SpannableStringBuilder;
import android.text.TextPaint;
import android.text.style.CharacterStyle;
import android.text.style.ReplacementSpan;
import android.text.style.UpdateAppearance;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.Theme;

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

    /** Telegram's gifts as the status and the name's colour of an account with Local Premium. */
    private static volatile HashMap<Long, TLRPC.EmojiStatus> giftStatuses = new HashMap<>();
    private static volatile HashMap<Long, TLRPC.PeerColor> giftColors = new HashMap<>();

    /** When the first of the statuses set for a time ends. */
    private static long nextEnd;

    /** A status set for a time has ended: nothing else says so. */
    static void dropEnded() {
        if (nextEnd != 0 && nextEnd <= AstraOwn.now()) {
            AstraGifts.changed();
        }
    }

    private static boolean hasStatus(JSONObject look) {
        long until = look.optLong("statusUntil");
        if (!look.has("status") || until != 0 && until <= AstraOwn.now()) {
            return false;
        }
        if (until != 0) {
            nextEnd = nextEnd == 0 ? until : Math.min(nextEnd, until);
        }
        return true;
    }

    static void rebuild() {
        nextEnd = 0;
        HashMap<Long, TLRPC.EmojiStatus> gifts = new HashMap<>();
        HashMap<Long, TLRPC.PeerColor> colors = new HashMap<>();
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
                if (look == null || UserConfig.getInstance(account).isRealPremium() && id.equals("" + UserConfig.getInstance(account).getClientUserId())) {
                    continue; // left from Local Premium, before the real one
                }
                looks.put(Long.parseLong(id), look);
                if (hasStatus(look)) {
                    result.put(Long.parseLong(id), emoji(AstraBot.big(look, "status")));
                }
            }
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            JSONObject look = AstraLocalPremium.look(account);
            if (look != null) {
                long id = UserConfig.getInstance(account).getClientUserId();
                looks.put(id, look);
                if (hasStatus(look)) {
                    result.put(id, emoji(AstraBot.big(look, "status")));
                }
                TLRPC.EmojiStatus gift = AstraLocalPremium.giftStatus(account);
                if (gift != null) {
                    result.put(id, gift);
                    gifts.put(id, gift);
                }
                TLRPC.PeerColor color = AstraLocalPremium.giftColor(account);
                if (color != null) {
                    colors.put(id, color);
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
        giftStatuses = gifts;
        giftColors = colors;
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
        TLRPC.Document model = ((TLGen_StarGiftAttribute_starGiftAttributeModel) unique.attributes.get(0)).document;
        status.document_id = model.file_reference == null || model.file_reference.length == 0 ? gift.sticker.id : model.id;
        status.title = unique.title + " #" + unique.num;
        status.slug = "";
        status.pattern_document_id = ((TLGen_StarGiftAttribute_starGiftAttributePattern) unique.attributes.get(1)).document.id;
        TLGen_StarGiftAttribute_starGiftAttributeBackdrop backdrop = (TLGen_StarGiftAttribute_starGiftAttributeBackdrop) unique.attributes.get(2);
        status.center_color = backdrop.center_color;
        status.edge_color = backdrop.edge_color;
        status.pattern_color = backdrop.pattern_color;
        status.text_color = backdrop.text_color;
        return status;
    }

    public static TLRPC.EmojiStatus status(TLGen_User user) {
        if (user == null) {
            return null;
        }
        TLRPC.EmojiStatus status = statuses.get(user.id);
        return status == null ? user.emoji_status : status;
    }

    /** The status Telegram has, or the gift of an account with Local Premium: what the colours' screen starts from. */
    public static TLRPC.EmojiStatus giftStatus(TLGen_User user) {
        TLRPC.EmojiStatus status = user == null ? null : giftStatuses.get(user.id);
        return status == null && user != null ? user.emoji_status : status;
    }

    public static TLRPC.PeerColor color(TLGen_User user) {
        TLRPC.PeerColor color = user == null ? null : giftColors.get(user.id);
        return color == null && user != null ? user.color : color;
    }

    /** Local Premium, this account's own or that of somebody whose AstraGram shared it. */
    public static boolean looksPremium(int account, TLGen_User user) {
        return premium.containsKey(user.id) && (user.id != UserConfig.getInstance(account).getClientUserId() || AstraLocalPremium.is(account));
    }

    /** Whether the profile's colour is AstraGram's: of the Plus background, a worn gift or Local Premium, not Telegram's own. */
    public static boolean coloursProfile(int account, TLGen_User user) {
        if (user == null) {
            return false;
        }
        if (AstraPlus.profileColors(account, user.id) != null) {
            return true;
        }
        TLRPC.EmojiStatus status = org.telegram.messenger.MessagesController.getInstance(account).isSuspiciousPeer(user.id) ? null : status(user);
        return status instanceof TLRPC.TL_emojiStatusCollectible ? status != user.emoji_status : premium(user, "profileColor", -1) >= 0;
    }

    /** nameColor, backgroundEmoji, profileColor or profileBackgroundEmoji of a Local Premium look; `value` without one. */
    public static long premium(TLGen_User user, String key, long value) {
        JSONObject look = user == null ? null : premium.get(user.id);
        return look != null && look.has(key) ? AstraBot.big(look, key) : value;
    }

    // Names.

    /** The name with AstraGram's badges, and with the colours of AstraGram Plus. */
    public static CharSequence name(int account, long userId, CharSequence name) {
        if (userId <= 0 || name == null) {
            return name;
        }
        // Telegram's warning of a scam or a fake stands alone.
        if (AstraPlus.isBlamed(account, userId)) {
            return name;
        }
        JSONObject plus = AstraPlus.look(account, userId);
        SpannableStringBuilder result = colored(name, plus);
        int check = AstraOwn.checkOf(account, userId);
        if (check >= 0) {
            result = result == null ? new SpannableStringBuilder(name) : result;
            AstraCheckBadge.append(result, account, userId, check);
        }
        if (plus != null && "plus".equals(plus.optString("badge"))) {
            result = badge(result == null ? new SpannableStringBuilder(name) : result, new Badge(true, plus.optJSONArray("name")));
        } else if (AstraBadges.has(account, userId)) {
            result = badge(result == null ? new SpannableStringBuilder(name) : result, new Badge(false, null));
        }
        return result == null ? name : result;
    }

    /** The name in a line `width` wide: a long one is cut, what stands after it is not. */
    public static CharSequence listName(int account, long userId, CharSequence name, android.text.TextPaint paint, float width) {
        CharSequence probe = name(account, userId, "A");
        if (!(probe instanceof Spanned)) {
            return android.text.TextUtils.ellipsize(name, paint, width, android.text.TextUtils.TruncateAt.END);
        }
        float more = android.text.Layout.getDesiredWidth(probe, paint) - paint.measureText("A");
        return name(account, userId, android.text.TextUtils.ellipsize(name, paint, Math.max(0, width - more), android.text.TextUtils.TruncateAt.END));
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
            result = badge(result == null ? new SpannableStringBuilder(name) : result, new Badge(true, plus.optJSONArray("name")));
        }
        return result == null ? name : result;
    }

    private static SpannableStringBuilder badge(SpannableStringBuilder text, Badge badge) {
        text.append(" ");
        text.append("A");
        text.setSpan(badge, text.length() - 1, text.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return text;
    }

    /** The width AstraGram's star takes after an author's name in a chat; 0 without one. */
    public static int nameBadge(int account, TLGen_User author, long dialogId, Paint paint) {
        if (author == null || author.id == dialogId || author.bot || author.verified || author.scam || author.fake || !AstraBadges.has(account, author.id)) {
            return 0;
        }
        return (int) Math.ceil(paint.measureText(" ") + paint.getTextSize() * 0.95f);
    }

    public static CharSequence withNameBadge(CharSequence name) {
        return badge(new SpannableStringBuilder(name), new Badge(false, null));
    }

    private static final HashMap<String, Drawable> badges = new HashMap<>();

    /** The badge of a person in a list of people; null without one. */
    public static Drawable badge(int account, TLGen_User user) {
        if (user == null || user.scam || user.fake || user.verified) {
            return null;
        }
        JSONObject look = AstraPlus.look(account, user.id);
        boolean plus = look != null && "plus".equals(look.optString("badge"));
        if (!plus && !AstraBadges.has(account, user.id)) {
            return null;
        }
        JSONArray name = plus ? look.optJSONArray("name") : null;
        String key = plus ? "plus" + name : "star";
        Drawable result = badges.get(key);
        if (result == null) {
            badges.put(key, result = new BadgeDrawable(new Badge(plus, name)));
        }
        return result;
    }

    private static class BadgeDrawable extends Drawable {
        private final Badge badge;

        BadgeDrawable(Badge badge) {
            this.badge = badge;
        }

        @Override
        public void draw(Canvas canvas) {
            badge.draw(canvas, getBounds().exactCenterX(), getBounds().exactCenterY(), getBounds().height(), 255);
        }

        @Override
        public int getIntrinsicWidth() {
            return AndroidUtilities.dp(15);
        }

        @Override
        public int getIntrinsicHeight() {
            return AndroidUtilities.dp(15);
        }

        @Override
        public void setAlpha(int alpha) {
        }

        @Override
        public void setColorFilter(ColorFilter filter) {
        }

        @Override
        public int getOpacity() {
            return PixelFormat.TRANSLUCENT;
        }
    }

    private static class Gradient extends CharacterStyle implements UpdateAppearance {
        private final int[] colors;
        private final String text;
        private Shader shader;
        private float size;
        private boolean deep;

        Gradient(int[] colors, String text) {
            this.colors = colors;
            this.text = text;
        }

        @Override
        public void updateDrawState(TextPaint paint) {
            // Bright colours do not read on a light background; a name that is white itself stands on a coloured one.
            boolean isDeep = !Theme.isCurrentThemeDark() && AndroidUtilities.computePerceivedBrightness(paint.getColor()) < 0.85f;
            if (shader == null || size != paint.getTextSize() || deep != isDeep) {
                size = paint.getTextSize();
                deep = isDeep;
                int[] shown = colors.clone();
                for (int i = 0; deep && i < shown.length; i++) {
                    shown[i] = 0xff000000 | AstraPlusArt.scaled(shown[i], 0.68);
                }
                shader = new LinearGradient(0, 0, Math.max(1, paint.measureText(text)), 0, shown, null, Shader.TileMode.CLAMP);
            }
            paint.setShader(shader);
        }
    }

    /** AstraGram's star in a circle, or the plus of AstraGram Plus. */
    static class Badge extends ReplacementSpan {
        private static final int[] PLUS = {0xff8e5cf7, 0xffff5fa2, 0xffffb03a};
        final boolean plus;
        /** The pulse in a profile. */
        float scale = 1;
        private int[] colors = PLUS;
        private Shader shader;
        private float shaderSize;
        private Path spark;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

        /** The plus takes the colours of the name, a bit stronger. */
        Badge(boolean plus, JSONArray name) {
            this.plus = plus;
            if (name != null && name.length() > 1) {
                colors = new int[name.length()];
                float[] hsv = new float[3];
                for (int i = 0; i < colors.length; i++) {
                    Color.colorToHSV(0xff000000 | name.optInt(i), hsv);
                    hsv[1] = Math.min(1, hsv[1] * 1.15f);
                    hsv[2] *= 0.85f;
                    colors[i] = Color.HSVToColor(hsv);
                }
            }
        }

        /** The size `passed` ms after the start of a beat. */
        static float pulse(long passed) {
            float[] times = {0, 200, 400, 600}, sizes = {1, 1.18f, 0.96f, 1};
            for (int i = 1; i < times.length; i++) {
                if (passed < times[i]) {
                    float t = (passed - times[i - 1]) / (times[i] - times[i - 1]);
                    t = t * t * (3 - 2 * t);
                    return sizes[i - 1] + (sizes[i] - sizes[i - 1]) * t;
                }
            }
            return 1;
        }

        private void drawPlus(Canvas canvas, float size, int alpha) {
            if (shader == null || shaderSize != size) {
                shaderSize = size;
                shader = new LinearGradient(-size / 2, -size / 2, size / 2, size / 2, colors, null, Shader.TileMode.CLAMP);
                float x = size * 0.21f, y = -size * 0.21f, ray = size * 0.12f, waist = ray * 0.28f;
                spark = new Path();
                for (int i = 0; i < 8; i++) {
                    double angle = Math.PI / 4 * i;
                    float radius = i % 2 == 0 ? ray : waist, px = x + (float) Math.cos(angle) * radius, py = y + (float) Math.sin(angle) * radius;
                    if (i == 0) {
                        spark.moveTo(px, py);
                    } else {
                        spark.lineTo(px, py);
                    }
                }
                spark.close();
            }
            paint.setColor(0xffffffff);
            paint.setAlpha(alpha);
            paint.setShader(shader);
            canvas.drawCircle(0, 0, size * 0.42f, paint);
            paint.setShader(null);
            float half = size * 0.22f, thick = size * 0.06f;
            canvas.drawRoundRect(-half, -thick, half, thick, thick, thick, paint);
            canvas.drawRoundRect(-thick, -half, thick, half, thick, thick, paint);
            canvas.drawPath(spark, paint);
        }

        @Override
        public int getSize(Paint paint, CharSequence text, int start, int end, Paint.FontMetricsInt metrics) {
            return Math.round(paint.getTextSize() * 0.95f);
        }

        @Override
        public void draw(Canvas canvas, CharSequence text, int start, int end, float x, int top, int y, int bottom, Paint textPaint) {
            float size = textPaint.getTextSize() * 0.95f;
            draw(canvas, x + size / 2, y - textPaint.getTextSize() * 0.36f, size, textPaint.getAlpha());
        }

        void draw(Canvas canvas, float x, float y, float size, int alpha) {
            canvas.save();
            canvas.translate(x, y);
            if (plus) {
                canvas.scale(scale, scale);
                drawPlus(canvas, size, alpha);
            } else {
                drawStar(canvas, size, alpha);
            }
            canvas.restore();
        }

        private void drawStar(Canvas canvas, float size, int alpha) {
            if (shader == null || shaderSize != size) {
                shaderSize = size;
                shader = new LinearGradient(-size / 2, -size / 2, size / 2, size / 2, new int[]{0xff9a5cff, 0xff4f7dff}, null, Shader.TileMode.CLAMP);
                spark = new Path();
                for (int i = 0; i < 8; i++) {
                    double angle = Math.PI / 4 * i - Math.PI / 2;
                    float radius = size * (i % 2 == 0 ? 0.34f : 0.11f);
                    float px = (float) Math.cos(angle) * radius, py = (float) Math.sin(angle) * radius;
                    if (i == 0) {
                        spark.moveTo(px, py);
                    } else {
                        spark.lineTo(px, py);
                    }
                }
                spark.close();
            }
            paint.setColor(0xffffffff);
            paint.setAlpha(alpha);
            paint.setShader(shader);
            canvas.drawCircle(0, 0, size / 2, paint);
            paint.setShader(null);
            canvas.drawPath(spark, paint);
        }
    }
}
