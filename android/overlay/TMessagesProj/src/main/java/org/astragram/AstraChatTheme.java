package org.astragram;

import android.graphics.Color;

import androidx.core.graphics.ColorUtils;

import org.json.JSONObject;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.EmojiThemes;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;

/**
 * An upgraded AstraGram gift as the theme of a chat, on this device only: Telegram's server makes the themes of its own
 * gifts, this makes one of the gift's backdrop. As with Telegram's, one gift colors one chat.
 */
public class AstraChatTheme {
    private static final String PREFIX = "astra_";
    /** Telegram's default pattern, which every app has inside. */
    private static final String PATTERN = "fqv01SQemVIBAAAApND8LDRUhRU";
    private static final HashMap<String, EmojiThemes> made = new HashMap<>();

    private static JSONObject chosen(int account) {
        JSONObject result = AstraGifts.state(account).optJSONObject("themes");
        return result == null ? new JSONObject() : result;
    }

    public static boolean isOwn(String slug) {
        return slug != null && slug.startsWith(PREFIX);
    }

    public static boolean isOwn(EmojiThemes theme) {
        return theme != null && theme.getThemeKey() != null && isOwn(theme.getThemeKey().giftSlug);
    }

    /** The theme of the gift; null while its look is not known. */
    public static EmojiThemes bySlug(int account, String slug) {
        long self = UserConfig.getInstance(account).getClientUserId();
        AstraGifts.Entry entry = isOwn(slug) ? AstraGifts.find(account, self, slug.substring(PREFIX.length())) : null;
        if (entry == null || entry.look == null) {
            return null;
        }
        String key = account + slug + entry.look;
        EmojiThemes result = made.get(key);
        TL_stars.TL_starGiftUnique gift = result != null ? null : AstraGifts.unique(account, entry.gift, entry.look, self);
        if (gift != null) {
            gift.slug = slug;
            TLGen_ChatTheme_chatThemeUniqueGift theme = theme(gift);
            result = theme == null ? null : new EmojiThemes(account, theme);
            if (result != null) {
                result.initColors();
                result.loadPreviewColors(account);
                made.put(key, result);
            }
        }
        return result;
    }

    /** The theme chosen for the chat here; it covers the one both sides see. */
    public static EmojiThemes of(int account, long dialog) {
        String ref = chosen(account).optString("" + dialog);
        return ref.isEmpty() ? null : bySlug(account, PREFIX + ref);
    }

    /** All the themes this account's gifts give, for the list in a chat. */
    public static ArrayList<EmojiThemes> all(int account) {
        ArrayList<EmojiThemes> result = new ArrayList<>();
        for (AstraGifts.Entry entry : AstraGifts.entries(account, UserConfig.getInstance(account).getClientUserId())) {
            EmojiThemes theme = entry.look == null ? null : bySlug(account, PREFIX + entry.ref());
            if (theme != null) {
                result.add(theme);
            }
        }
        return result;
    }

    /** The chat the gift colors now, 0 for none. */
    public static long userOf(int account, String slug) {
        JSONObject chosen = chosen(account);
        for (Iterator<String> i = chosen.keys(); i.hasNext(); ) {
            String dialog = i.next();
            if ((PREFIX + chosen.optString(dialog)).equals(slug)) {
                return Long.parseLong(dialog);
            }
        }
        return 0;
    }

    /** A null slug takes the theme off the chat. */
    public static void set(int account, long dialog, String slug) {
        JSONObject chosen = chosen(account);
        if (slug == null && !chosen.has("" + dialog)) {
            return;
        }
        try {
            long before = slug == null ? 0 : userOf(account, slug);
            if (before != 0) {
                chosen.remove("" + before);
            }
            if (slug == null) {
                chosen.remove("" + dialog);
            } else {
                chosen.put("" + dialog, slug.substring(PREFIX.length()));
            }
            AstraGifts.state(account).put("themes", chosen);
        } catch (Exception ignore) {
        }
        AstraGifts.save(account);
    }

    static String slug(AstraGifts.Saved saved) {
        return PREFIX + saved.entry.ref();
    }

    public static String note() {
        return AstraStrings.t("Тема подарка видна только на этом устройстве", "The gift's theme shows on this device only");
    }

    // The gift behind the account's QR code, kept here as well.

    public static void setQr(int account, TL_stars.TL_starGiftUnique gift) {
        String ref = gift instanceof AstraGifts.Unique ? ((AstraGifts.Unique) gift).ref : null;
        JSONObject state = AstraGifts.state(account);
        if (ref == null && !state.has("qrGift")) {
            return;
        }
        try {
            state.put("qrGift", ref);
        } catch (Exception ignore) {
        }
        AstraGifts.save(account);
    }

    public static TL_stars.TL_starGiftUnique qr(int account) {
        long self = UserConfig.getInstance(account).getClientUserId();
        AstraGifts.Entry entry = AstraGifts.find(account, self, AstraGifts.state(account).optString("qrGift"));
        AstraGifts.Saved saved = entry == null || entry.look == null ? null : AstraGifts.saved(account, self, entry);
        return saved != null && saved.gift instanceof TL_stars.TL_starGiftUnique ? (TL_stars.TL_starGiftUnique) saved.gift : null;
    }

    // The colors, the same as the iPhone app's.

    private static int limited(int color, float minBrightness, float maxBrightness, float minSaturation) {
        float[] hsv = new float[3];
        Color.colorToHSV(color | 0xff000000, hsv);
        hsv[2] = Math.max(minBrightness, Math.min(maxBrightness, hsv[2]));
        if (hsv[1] >= .08f) {
            // A gray backdrop has no hue to strengthen.
            hsv[1] = Math.max(minSaturation, hsv[1]);
        }
        return Color.HSVToColor(hsv);
    }

    private static int light(int color, float white) {
        return ColorUtils.blendARGB(color | 0xff000000, 0xffffffff, white);
    }

    private static TLGen_ThemeSettings_themeSettings settings(boolean dark, int accent, int outgoing, int[] messages, int[] wallpaper, int intensity) {
        TLGen_ThemeSettings_themeSettings result = new TLGen_ThemeSettings_themeSettings();
        result.base_theme = dark ? TLGen_BaseTheme.baseThemeNight : TLGen_BaseTheme.baseThemeClassic;
        result.accent_color = accent;
        result.outbox_accent_color = outgoing;
        for (int color : messages) {
            result.message_colors.add(color & 0xffffff);
        }
        result.flags = 1 | 2 | (outgoing == 0 ? 0 : 8);
        TLGen_WallPaper_wallPaper paper = new TLGen_WallPaper_wallPaper();
        paper.pattern = true;
        paper.dark = dark;
        paper.slug = PATTERN;
        paper.settings = new TLGen_WallPaperSettings_wallPaperSettings();
        paper.settings.background_color = wallpaper[0];
        paper.settings.second_background_color = wallpaper[1];
        paper.settings.third_background_color = wallpaper[2];
        paper.settings.fourth_background_color = wallpaper[3];
        paper.settings.intensity = intensity;
        paper.settings.flags = 1 | 8 | 16 | 32 | 64;
        result.wallpaper = paper;
        return result;
    }

    private static TLGen_ChatTheme_chatThemeUniqueGift theme(TL_stars.TL_starGiftUnique gift) {
        TLGen_StarGiftAttribute_starGiftAttributeBackdrop backdrop = null;
        for (TLGen_StarGiftAttribute each : gift.attributes) {
            if (each instanceof TLGen_StarGiftAttribute_starGiftAttributeBackdrop) {
                backdrop = (TLGen_StarGiftAttribute_starGiftAttributeBackdrop) each;
            }
        }
        if (backdrop == null) {
            return null;
        }
        int inner = backdrop.center_color, outer = backdrop.edge_color;
        TLGen_ChatTheme_chatThemeUniqueGift result = new TLGen_ChatTheme_chatThemeUniqueGift();
        result.gift = gift;
        result.theme_settings = new ArrayList<>();
        result.theme_settings.add(settings(false, limited(outer, 0, .6f, .5f), limited(outer, 0, .5f, .5f), new int[]{light(inner, .78f)},
            new int[]{light(inner, .35f), light(outer, .45f), light(inner, .55f), light(outer, .3f)}, 50));
        result.theme_settings.add(settings(true, light(limited(inner, .65f, 1, 0), .35f), 0, new int[]{limited(inner, .36f, .4f, 0), limited(outer, .3f, .36f, 0)},
            new int[]{limited(inner, .45f, .7f, 0), limited(outer, .45f, .6f, 0), limited(inner, .45f, .55f, 0), limited(outer, .45f, .7f, 0)}, -35));
        return result;
    }
}
