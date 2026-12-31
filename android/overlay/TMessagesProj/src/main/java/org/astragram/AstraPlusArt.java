package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.animation.ValueAnimator;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.SweepGradient;
import android.graphics.Typeface;
import android.os.Build;
import android.os.SystemClock;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.SharedConfig;

/** The colours, frames, fonts and places AstraGram Plus dresses a profile with. The words are the server's. */
class AstraPlusArt {
    static final String[] NAMES = {"gold", "candy", "sea", "fire", "mint", "rainbow"};
    static final int[][] NAME_COLORS = {{0xFFD76A, 0xE09A2B, 0xFFE9A8}, {0xFF6FB5, 0xB07BFF}, {0x4FE3FF, 0x5B8CFF}, {0xFFC93C, 0xFF5B4A}, {0x7CF5C0, 0x2FC7B8}, {0xFF7A7A, 0xFFD25A, 0x6FB7FF}};
    static final String[] FRAMES = {"gold", "neon", "ice", "fire", "rainbow", "rose", "emerald", "galaxy", "comet"};
    static final int[][] FRAME_COLORS = {
        {0xFFD76A, 0xB8791A, 0xFFF3C4, 0xD9A036}, {0xFF2FD0, 0x7A3CFF, 0x22E1FF, 0x7A3CFF}, {0xE4FAFF, 0x6CC8FF, 0xFFFFFF, 0x3D8BFF},
        {0xFFD23F, 0xFF7A18, 0xE4002B, 0xFF7A18}, {0xFF4D4D, 0xFFB03A, 0x4CD964, 0x34AADC, 0x8E5CF7}, {0xFFD1E0, 0xFF6F9F, 0xFFF0F5, 0xE8407C},
        {0xB6FFD8, 0x17B978, 0xE9FFF4, 0x0B7A55}, {0x2B1B6B, 0xB04DFF, 0x4DA3FF, 0xFF8AE2}, {0x7A3CFF, 0x22E1FF, 0xFFFFFF}
    };
    static final String[] BACKGROUNDS = {"sunset", "ocean", "aurora", "night", "rose"};
    /** The middle's colour and the edges'. */
    static final int[][] BACKGROUND_COLORS = {{0xE8683F, 0x8C2A52}, {0x2C8FD6, 0x12487F}, {0x1FA98A, 0x14525F}, {0x5A4FC4, 0x221D4E}, {0xD6588C, 0x7A2A66}};
    static final String[] FONTS = {"wide", "poster", "hand", "book", "pixel"};
    static final String[] ENTRANCES = {"type", "up", "drop"};
    /** avatar, gifts, name, font, entrance; null is the usual one. */
    static final String[] LAYOUT_KEYS = {"avatar", "gifts", "name", "font", "entrance"};
    static final String[][] TEMPLATES = {
        {null, null, null, null, null}, {"none", "none", null, null, "type"}, {"none", null, null, null, null}, {"left", "row", null, null, null},
        {"right", "row", null, null, null}, {"none", "one", null, "book", "up"}, {"none", "none", "left", "poster", "drop"}
    };

    /** Animations are switched off, in the app or in the system: everything stands. */
    static boolean isStill() {
        return !SharedConfig.animationsEnabled() || Build.VERSION.SDK_INT >= 26 && !ValueAnimator.areAnimatorsEnabled();
    }

    static String nameTitle(int i) {
        return AstraStrings.t(new String[]{"Золото", "Конфета", "Море", "Огонь", "Мята", "Радуга"}[i], new String[]{"Gold", "Candy", "Sea", "Fire", "Mint", "Rainbow"}[i]);
    }

    static String frameTitle(int i) {
        return AstraStrings.t(new String[]{"Золото", "Неон", "Лёд", "Огонь", "Радуга", "Роза", "Изумруд", "Галактика", "Комета"}[i], new String[]{"Gold", "Neon", "Ice", "Fire", "Rainbow", "Rose", "Emerald", "Galaxy", "Comet"}[i]);
    }

    static String backgroundTitle(int i) {
        return AstraStrings.t(new String[]{"Закат", "Океан", "Сияние", "Ночь", "Роза"}[i], new String[]{"Sunset", "Ocean", "Aurora", "Night", "Rose"}[i]);
    }

    static String templateTitle(int i) {
        return AstraStrings.t(new String[]{"Как обычно", "Только имя", "Имя и подарки", "Аватарка слева", "Аватарка справа", "Витрина", "Афиша"}[i], new String[]{"Usual", "Name Only", "Name and Gifts", "Avatar on the Left", "Avatar on the Right", "Showcase", "Poster"}[i]);
    }

    /** The words of a part of the layout, the usual one (null) first. */
    static String[] layoutValues(String key) {
        switch (key) {
            case "avatar": return new String[]{null, "left", "right", "none"};
            case "gifts": return new String[]{null, "row", "one", "none"};
            case "name": return new String[]{null, "left", "right"};
            case "font": return new String[]{null, "wide", "poster", "hand", "book", "pixel"};
            default: return new String[]{null, "type", "up", "drop"};
        }
    }

    static String[] layoutTitles(String key) {
        String[] ru, en;
        switch (key) {
            case "avatar":
                ru = new String[]{"По центру", "Слева", "Справа", "Скрыта"};
                en = new String[]{"Center", "Left", "Right", "Hidden"};
                break;
            case "gifts":
                ru = new String[]{"Вокруг", "В ряд", "Один, крупный", "Скрыты"};
                en = new String[]{"Around", "In a Row", "One, Large", "Hidden"};
                break;
            case "name":
                ru = new String[]{"По центру", "Слева", "Справа"};
                en = new String[]{"Center", "Left", "Right"};
                break;
            case "font":
                ru = new String[]{"Обычный", "Широкий", "Плакат", "Рукописный", "Книжный", "Пиксели"};
                en = new String[]{"Regular", "Wide", "Poster", "Handwritten", "Book", "Pixel"};
                break;
            default:
                ru = new String[]{"Сразу", "Печатается", "Всплывает", "Падает"};
                en = new String[]{"At Once", "Typed", "Floats Up", "Drops In"};
        }
        String[] result = new String[ru.length];
        for (int i = 0; i < ru.length; i++) {
            result[i] = AstraStrings.t(ru[i], en[i]);
        }
        return result;
    }

    static int index(String[] list, String value) {
        for (int i = 0; i < list.length; i++) {
            if (value == null ? list[i] == null : value.equals(list[i])) {
                return i;
            }
        }
        return -1;
    }

    static String string(JSONObject object, String key) {
        String value = object == null || object.isNull(key) ? "" : object.optString(key);
        return value.isEmpty() ? null : value;
    }

    static int nameIndex(JSONObject look) {
        JSONArray name = look.optJSONArray("name");
        for (int i = 0; name != null && i < NAME_COLORS.length; i++) {
            boolean same = name.length() == NAME_COLORS[i].length;
            for (int j = 0; same && j < name.length(); j++) {
                same = name.optInt(j) == NAME_COLORS[i][j];
            }
            if (same) {
                return i;
            }
        }
        return -1;
    }

    /** `color` with every part multiplied, up to white. */
    static int scaled(int color, double factor) {
        int result = 0;
        for (int shift = 0; shift <= 16; shift += 8) {
            result |= (int) Math.max(0, Math.min(255, ((color >> shift) & 0xff) * factor)) << shift;
        }
        return result;
    }

    /** `color`, made darker where white texts would not read on it. */
    static int darkened(int color, double luminance) {
        double own = (0.299 * ((color >> 16) & 0xff) + 0.587 * ((color >> 8) & 0xff) + 0.114 * (color & 0xff)) / 255;
        return own <= luminance ? color & 0xffffff : scaled(color, luminance / own);
    }

    /** The middle's colour and the edges' of whatever background there is, opaque; null without one. */
    static int[] background(JSONObject look) {
        if (look == null) {
            return null;
        }
        JSONObject media = look.optJSONObject("media");
        int inner, outer;
        if (media != null) {
            outer = media.optInt("color") & 0xffffff;
            inner = scaled(outer, 1.35);
        } else if (look.has("tint") && !look.isNull("tint")) {
            inner = darkened(look.optInt("tint"), 0.42);
            outer = scaled(inner, 0.5);
        } else {
            int index = index(BACKGROUNDS, string(look, "background"));
            if (index < 0) {
                return null;
            }
            inner = BACKGROUND_COLORS[index][0];
            outer = BACKGROUND_COLORS[index][1];
        }
        return new int[]{0xff000000 | inner, 0xff000000 | outer};
    }

    /** Two colours made of one of the owner's own. */
    static JSONArray ownName(int color) {
        float[] hsv = new float[3];
        android.graphics.Color.colorToHSV(0xff000000 | color, hsv);
        int first = android.graphics.Color.HSVToColor(new float[]{hsv[0], Math.min(hsv[1], 0.72f), Math.max(hsv[2], 0.92f)});
        int second = android.graphics.Color.HSVToColor(new float[]{(hsv[0] + 32.4f) % 360, Math.min(hsv[1], 0.6f), 1});
        return new JSONArray().put(first & 0xffffff).put(second & 0xffffff);
    }

    static JSONArray array(int[] colors) {
        JSONArray result = new JSONArray();
        for (int color : colors) {
            result.put(color);
        }
        return result;
    }

    static JSONObject copy(JSONObject object) {
        try {
            return object == null ? new JSONObject() : new JSONObject(object.toString());
        } catch (JSONException e) {
            return new JSONObject();
        }
    }

    // The name's fonts, sized so that all look about as big as the usual one.

    static Typeface font(String font) {
        switch (font == null ? "" : font) {
            case "wide":
            case "poster": return AndroidUtilities.getTypeface("fonts/rextrabold.ttf");
            case "hand": return AndroidUtilities.getTypeface("fonts/AstraHand-Regular.ttf");
            case "book": return Typeface.create(Typeface.SERIF, Typeface.BOLD_ITALIC);
            case "pixel": return AndroidUtilities.getTypeface("fonts/AstraPixel-Regular.ttf");
            default: return AndroidUtilities.bold();
        }
    }

    static float fontSize(String font) {
        switch (font == null ? "" : font) {
            case "wide": return 0.8f;
            case "poster": return 1.2f;
            case "hand": return 1.24f;
            case "pixel": return 0.66f;
            default: return 1;
        }
    }

    static float fontWidth(String font) {
        return "wide".equals(font) ? 1.28f : "poster".equals(font) ? 0.72f : 1;
    }

    // The frame round an avatar.

    static final int OUTSET = 6, LINE = 3;

    /** One ring, drawn anew at every frame while it turns. */
    static class Frame {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Matrix matrix = new Matrix();
        private int shown = -1;

        /** `radius` is the avatar's. */
        void draw(Canvas canvas, String frame, float cx, float cy, float radius, float alpha) {
            int index = index(FRAMES, frame);
            if (index < 0 || alpha <= 0) {
                return;
            }
            boolean comet = index == FRAMES.length - 1;
            if (shown != index) {
                shown = index;
                int[] colors = new int[FRAME_COLORS[index].length + (comet ? 2 : 1)];
                for (int i = 0; i < FRAME_COLORS[index].length; i++) {
                    colors[i + (comet ? 1 : 0)] = 0xff000000 | FRAME_COLORS[index][i];
                }
                if (comet) {
                    // A tail that ends in a bright head.
                    colors[0] = FRAME_COLORS[index][0];
                    colors[4] = 0xffffff;
                } else {
                    colors[colors.length - 1] = colors[0];
                }
                paint.setShader(new SweepGradient(0, 0, colors, comet ? new float[]{0, 0.45f, 0.75f, 0.97f, 1} : null));
                paint.setStyle(Paint.Style.STROKE);
            }
            float period = comet ? 2600 : 9000;
            matrix.setRotate(isStill() ? 0 : 360 * (SystemClock.elapsedRealtime() % (long) period) / period);
            matrix.postTranslate(cx, cy);
            paint.getShader().setLocalMatrix(matrix);
            paint.setStrokeWidth(dpf2(LINE));
            paint.setAlpha((int) (255 * alpha));
            canvas.drawCircle(cx, cy, radius + dpf2(OUTSET - LINE / 2f), paint);
        }
    }

    // Places.

    /**
     * Where a layout puts the parts of a header `width` wide, whose avatar (100 dp) would stand in the middle with its
     * centre at 0. All in dp. The profile and the settings' example use the same.
     */
    static class Places {
        static final float NAME_HEIGHT = 34, TEXT_HEIGHT = 20;
        float avatarX, avatarY, nameScale, nameY, textY, textMin, textMax;
        boolean isAvatarHidden;
        /** -1 left, 1 right, 0 in the middle. */
        int side;

        static Places of(JSONObject layout, float width, float nameWidth, boolean hasGifts) {
            String avatar = string(layout, "avatar");
            if (index(layoutValues("avatar"), avatar) <= 0) {
                return null;
            }
            Places p = new Places();
            if ("none".equals(avatar)) {
                p.isAvatarHidden = true;
                p.avatarX = width / 2;
                String name = string(layout, "name");
                p.side = "left".equals(name) ? -1 : "right".equals(name) ? 1 : 0;
                p.textMin = 20;
                p.textMax = width - 20;
                p.nameScale = scale(nameWidth, width - 40, 1.43f);
                p.nameY = 76 - (hasGifts ? 8 : 40);
            } else {
                boolean left = "left".equals(avatar);
                p.avatarX = left ? 72 : width - 72;
                p.avatarY = 40;
                p.side = left ? -1 : 1;
                p.textMin = left ? 142 : 16;
                p.textMax = width - (left ? 16 : 142);
                p.nameScale = scale(nameWidth, p.textMax - p.textMin, 1);
                p.nameY = hasGifts ? 10 : 29;
            }
            p.textY = p.nameY + NAME_HEIGHT / 2 * p.nameScale + 1 + TEXT_HEIGHT / 2;
            return p;
        }

        private static float scale(float nameWidth, float available, float max) {
            return Math.min(max, Math.max(0.5f, available / Math.max(1, nameWidth)));
        }

        /** The middle of a line `width` wide on the name's side. */
        float centerX(float width) {
            return side < 0 ? textMin + width / 2 : side > 0 ? textMax - width / 2 : (textMin + textMax) / 2;
        }
    }

    /** The middle and the radius of gift `index` of `count`; null: it goes round the avatar. A zero radius hides it. */
    static float[] gift(String style, Places places, int index, int count, float width) {
        if (style == null || index(layoutValues("gifts"), style) <= 0) {
            return null;
        }
        float middle = width / 2;
        if ("none".equals(style) || "one".equals(style) && index > 0) {
            return new float[]{middle, 0, 0};
        }
        if ("one".equals(style)) {
            return places == null ? new float[]{middle + 100, 22, 30} : places.isAvatarHidden ? new float[]{middle, -6, 36} : new float[]{places.centerX(56), 83, 28};
        }
        if (places == null) {
            // Half of them on each side of the avatar, the first ones nearest to it.
            float first = 83;
            int perSide = (count + 1) / 2;
            float pitch = perSide > 1 ? Math.min(46, (middle - first - 24) / (perSide - 1)) : 46;
            float distance = first + index / 2 * pitch;
            return new float[]{middle + (index % 2 == 0 ? -distance : distance), 6, Math.min(19, pitch / 2.25f)};
        }
        float pitch = Math.min(46, (places.textMax - places.textMin) / count), row = pitch * count;
        return new float[]{places.centerX(row) - row / 2 + pitch / 2 + index * pitch, places.isAvatarHidden ? -1 : 76, Math.min(places.isAvatarHidden ? 20 : 18, pitch / 2.25f)};
    }

    // How a name comes when the profile is opened.

    /** Draws `text` as far as it has come; false when the entrance is over. `width` is the text's, px. */
    static boolean entrance(Canvas canvas, String entrance, long passed, float width, float height, CharSequence text, int color, Runnable draw) {
        if (isStill()) {
            return false;
        }
        if ("up".equals(entrance) || "drop".equals(entrance)) {
            boolean up = "up".equals(entrance);
            double t = passed / 1000.0, stiffness = up ? 140 : 210, damping = up ? 18 : 11;
            if (t > (up ? 1 : 1.4)) {
                return false;
            }
            double decay = damping / 2, omega = Math.sqrt(Math.max(0.01, stiffness - decay * decay));
            float shift = dp(up ? 36 : -70) * (float) (Math.exp(-decay * t) * (Math.cos(omega * t) + decay / omega * Math.sin(omega * t)));
            canvas.saveLayerAlpha(-width, -dp(200), width * 4, height + dp(200), (int) (255 * Math.min(1, t / 0.3)));
            canvas.translate(0, shift);
            draw.run();
            canvas.restore();
            return true;
        }
        if (!"type".equals(entrance) || text == null || text.length() == 0) {
            return false;
        }
        int letters = Character.codePointCount(text, 0, text.length());
        double letter = Math.min(0.09, 1.5 / (letters + 1)), at = passed / 1000.0 - 0.35;
        if (at > letter * letters + 0.35) {
            return false;
        }
        int shown = at < 0 ? 0 : Math.min(letters, (int) (at / letter) + 1);
        float edge = width * shown / letters;
        canvas.save();
        canvas.clipRect(-dp(60), -dp(20), shown == letters ? width + dp(400) : edge, height + dp(20));
        draw.run();
        canvas.restore();
        Paint cursor = new Paint(Paint.ANTI_ALIAS_FLAG);
        cursor.setColor(color);
        canvas.drawRoundRect(edge + dp(3), height * 0.16f, edge + dp(5.5f), height * 0.84f, dp(1), dp(1), cursor);
        return true;
    }
}
