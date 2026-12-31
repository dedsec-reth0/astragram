package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.media.AudioManager;
import android.os.SystemClock;
import android.text.Editable;
import android.text.Selection;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.ui.ActionBar.Theme;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Locale;

/**
 * AstraGram's own keyboard for the message field, laid out as on the iPhone and drawn in the chosen theme. It is a panel
 * of the chat, as the emoji are, and types into the chat's field.
 */
@SuppressLint("ViewConstructor")
public class AstraKeyboardView extends View {
    public interface Host {
        EditText field();
        void openEmoji();
        /** Holding the globe: the phone's own keyboard, until the chat is opened again. */
        void openSystemKeyboard();
    }

    private enum Kind { CHARACTER, SHIFT, DELETE, SPACE, RETURN, NUMBERS, SYMBOLS, LETTERS, LANGUAGE, SYSTEM, EMOJI }

    private static class Key {
        final Kind kind;
        final String text;
        final RectF frame = new RectF();
        boolean strip;

        Key(Kind kind, String text) {
            this.kind = kind;
            this.text = text;
        }

        boolean is(Key other) {
            return other != null && kind == other.kind && (text == null ? other.text == null : text.equals(other.text));
        }
    }

    /** A finger on the keyboard and the key it is on. Keys are found by place, so new keys under a finger do not strand it. */
    private static class Touch {
        int pointer;
        Key key;
        boolean committed;
        float x;
        /** What the held key offers, once open, and the one the finger is on. */
        ArrayList<String> choices;
        int choice;
        Runnable hold;
    }

    private static final int LETTERS = 0, NUMBERS = 1, SYMBOLS = 2;

    private final Host host;
    private AstraKeyboardTheme theme;
    private Typeface typeface;
    private Bitmap image;
    private Shader gradient;
    private int gradientHeight;
    private int page = LETTERS;
    private AstraKeyboardData language;
    private boolean shifted, capsLocked;
    private long lastShiftTap, lastSpace;
    private boolean landscape, builtLandscape, bar;
    private final ArrayList<ArrayList<Key>> rows = new ArrayList<>();
    private final ArrayList<Key> keys = new ArrayList<>();
    private int layoutWidth, layoutHeight;
    private float barHeight, scale = 1f;
    private final ArrayList<Touch> touches = new ArrayList<>();

    /** The bar: what each slot shows and what it types. */
    private final ArrayList<String[]> slots = new ArrayList<>();
    private int pressedSlot = -1, slotPointer = -1;
    private boolean suggestionSpace;
    private String lastContext;
    private boolean checkQueued, typing;

    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), stroke = new Paint(Paint.ANTI_ALIAS_FLAG), text = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
    private final Paint icon = new Paint(Paint.ANTI_ALIAS_FLAG), picture = new Paint(Paint.FILTER_BITMAP_FLAG);
    private final Path path = new Path();
    private final RectF rect = new RectF();

    /** {@code host} is null for a picture of the keyboard in the list of themes. */
    AstraKeyboardView(Context context, AstraKeyboardTheme theme, Host host) {
        super(context);
        this.host = host;
        stroke.setStyle(Paint.Style.STROKE);
        icon.setStrokeCap(Paint.Cap.ROUND);
        icon.setStrokeJoin(Paint.Join.ROUND);
        text.setTextAlign(Paint.Align.CENTER);
        setImportantForAccessibility(host == null ? IMPORTANT_FOR_ACCESSIBILITY_NO : IMPORTANT_FOR_ACCESSIBILITY_YES);
        setContentDescription(AstraStrings.t("Клавиатура AstraGram", "AstraGram Keyboard"));
        language = AstraKeyboardData.language(host == null ? languages().get(0) : saved());
        setTheme(theme);
        bar = host != null && AstraConfig.keyboardSuggestions;
        if (host != null) {
            language.loadWords(this::updateSuggestions);
        }
        rebuild();
    }

    /** Whether the chat's field gets this keyboard: not with a real one, not for a screen reader (it reads the system's). */
    public static boolean isWanted() {
        return AstraConfig.customKeyboard && !AndroidUtilities.usingHardwareInput && !AndroidUtilities.isInMultiwindow && !AndroidUtilities.isAccessibilityTouchExplorationEnabled();
    }

    public static AstraKeyboardView create(Context context, Host host) {
        return new AstraKeyboardView(context, AstraKeyboardTheme.current(), host);
    }

    private static ArrayList<String> languages() {
        ArrayList<String> list = new ArrayList<>(AstraConfig.keyboardLanguages);
        if (list.isEmpty()) {
            list.add("ru");
        }
        return list;
    }

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_keyboards", Context.MODE_PRIVATE);
    }

    private static String saved() {
        String saved = prefs().getString("language", null);
        return languages().contains(saved) ? saved : languages().get(0);
    }

    private void setTheme(AstraKeyboardTheme theme) {
        this.theme = theme;
        typeface = theme.typeface();
        gradient = null;
        image = null;
        if (host != null) {
            loadImage();
        }
        invalidate();
    }

    private void loadImage() {
        AstraKeyboardTheme theme = this.theme;
        if (!theme.backgroundImage.isEmpty()) {
            theme.loadImage(host == null, result -> {
                if (this.theme == theme && (host != null || isAttachedToWindow())) {
                    image = result;
                    invalidate();
                }
            });
        }
    }

    /** In the list of themes only the pictures on the screen are in memory. */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        if (host == null) {
            loadImage();
        }
    }

    /** About to be shown: the settings may be other ones by now. */
    public void prepare() {
        shownView = new java.lang.ref.WeakReference<>(this);
        cancelTouches();
        AstraKeyboardTheme current = AstraKeyboardTheme.current();
        if (current != theme) {
            setTheme(current);
        }
        if (!languages().contains(language.id)) {
            language = AstraKeyboardData.language(languages().get(0));
        }
        AstraKeyboardData.forgetWords(languages());
        language.loadWords(this::updateSuggestions);
        bar = AstraConfig.keyboardSuggestions;
        landscape = AndroidUtilities.displaySize.x > AndroidUtilities.displaySize.y;
        page = LETTERS;
        capsLocked = shifted = false;
        lastContext = null;
        rebuild();
        contextChanged();
    }

    // MARK: size

    private float keyHeight(float width) {
        return AndroidUtilities.isTablet() ? landscape ? 68 : 54 : landscape ? 32 : width >= 428 ? 45 : width >= 390 ? 42.33f : 40;
    }

    private float rowGap(float width) {
        return AndroidUtilities.isTablet() ? 10 : landscape ? 7 : width >= 428 ? 11 : 11.67f;
    }

    private float strip() {
        return host == null || landscape ? 0 : 45;
    }

    /** The panel's height without the navigation bar. */
    public int desiredHeight() {
        landscape = AndroidUtilities.displaySize.x > AndroidUtilities.displaySize.y;
        float width = AndroidUtilities.displaySize.x / AndroidUtilities.density;
        int count = Math.max(4, language.rows.length + 1);
        return dp((bar ? landscape ? 38 : 44 : 0) + (landscape ? 6 : 7) + count * keyHeight(width) + (count - 1) * rowGap(width) + (landscape ? 4 : 0) + strip());
    }

    // MARK: keys

    private ArrayList<Key> characters(String line) {
        ArrayList<Key> row = new ArrayList<>();
        for (char c : line.toCharArray()) {
            row.add(new Key(Kind.CHARACTER, String.valueOf(c)));
        }
        return row;
    }

    private void rebuild() {
        builtLandscape = landscape;
        rows.clear();
        Key globe = new Key(languages().size() > 1 ? Kind.LANGUAGE : Kind.SYSTEM, null);
        // With the strip, the globe is under the keys and the emoji key takes its place.
        Key second = strip() > 0 ? new Key(Kind.EMOJI, null) : globe;
        if (page == LETTERS) {
            for (int i = 0; i < language.rows.length; i++) {
                rows.add(characters(language.rows[i]));
            }
            ArrayList<Key> last = rows.get(rows.size() - 1);
            last.add(0, new Key(Kind.SHIFT, null));
            last.add(new Key(Kind.DELETE, null));
        } else {
            rows.add(characters(page == NUMBERS ? "1234567890" : "[]{}#%^*+="));
            rows.add(characters(page == NUMBERS ? "-/:;()₽&@\"" : "_\\|~<>$€£•"));
            ArrayList<Key> last = characters(".,?!'");
            last.add(0, new Key(page == NUMBERS ? Kind.SYMBOLS : Kind.NUMBERS, null));
            last.add(new Key(Kind.DELETE, null));
            rows.add(last);
        }
        rows.add(new ArrayList<>(Arrays.asList(new Key(page == LETTERS ? Kind.NUMBERS : Kind.LETTERS, null), second, new Key(Kind.SPACE, null), new Key(Kind.RETURN, null))));
        keys.clear();
        for (ArrayList<Key> row : rows) {
            keys.addAll(row);
        }
        if (strip() > 0) {
            globe.strip = true;
            keys.add(globe);
        }
        layoutWidth = 0;
        invalidate();
    }

    private void place() {
        if (layoutWidth == getWidth() && layoutHeight == getHeight()) {
            return;
        }
        layoutWidth = getWidth();
        layoutHeight = getHeight();
        float density = AndroidUtilities.density, width = layoutWidth / density;
        barHeight = bar ? landscape ? 38 : 44 : 0;
        float top = barHeight + (landscape ? 6 : 7), gapY = rowGap(width);
        int count = rows.size();
        float room = layoutHeight / density - strip() - (landscape ? 4 : 0) - top - (host == null ? 6 : 0);
        float height = Math.max(20, Math.min(keyHeight(width), (room - gapY * (count - 1)) / count));
        // The iPhone keyboard's geometry on a screen 402 wide: margins 8.3, letters 30 wide and 9.3 apart, shift and
        // delete 41.3, 123 and emoji 40, return 89.3; a row of more letters makes them narrower in proportion.
        scale = width / 402f;
        float side = 8.33f * scale, gap = 9.33f * scale;
        float pitch10 = (width - side * 2 + gap) / 10;
        int longest = 10;
        for (int r = 0; r < count - 1; r++) {
            if (rows.get(r).get(0).kind == Kind.CHARACTER) {
                longest = Math.max(longest, rows.get(r).size());
            }
        }
        float pagePitch = Math.min(pitch10, (width - side * 2 + gap) / longest);
        for (int r = 0; r < count; r++) {
            ArrayList<Key> row = rows.get(r);
            float y = top + r * (height + gapY);
            if (r == count - 1) {
                float space = Math.max(pitch10 * 3, width - side * 2 - (89.3f + 40 * 2) * scale - gap * 3), x = side;
                for (Key key : row) {
                    float w = key.kind == Kind.RETURN ? 89.3f * scale : key.kind == Kind.SPACE ? space : 40 * scale;
                    key.frame.set(x, y, x + w, y + height);
                    x += w + gap;
                }
            } else {
                boolean edges = row.get(0).kind != Kind.CHARACTER;
                int letters = row.size() - (edges ? 2 : 0);
                float pitch = pagePitch;
                if (edges) {
                    float letterRoom = width - side * 2 - 2 * (41.3f * scale * .8f + 6);
                    pitch = Math.min(pitch, (letterRoom + pitch * (9.33f / 39.33f)) / letters);
                }
                float w = pitch * (30f / 39.33f), total = pitch * letters - (pitch - w), x = (width - total) / 2;
                float edge = Math.min(41.3f * scale, x - side - 6);
                for (Key key : row) {
                    if (key.kind == Kind.CHARACTER) {
                        key.frame.set(x, y, x + w, y + height);
                        x += pitch;
                    } else if (key == row.get(0)) {
                        key.frame.set(side, y, side + edge, y + height);
                    } else {
                        key.frame.set(width - side - edge, y, width - side, y + height);
                    }
                }
            }
        }
        float bottom = top + count * height + (count - 1) * gapY;
        for (Key key : keys) {
            if (key.strip) {
                key.frame.set(side + 8, bottom + 15, side + 60, bottom + 59);
            }
        }
        for (Key key : keys) {
            key.frame.set(key.frame.left * density, key.frame.top * density, key.frame.right * density, key.frame.bottom * density);
        }
        barHeight *= density;
    }

    private boolean isShift() {
        return shifted || capsLocked;
    }

    private String shown(String letter) {
        return isShift() && page == LETTERS ? language.shifted(letter) : letter;
    }

    // MARK: drawing

    private int faded(int color, float alpha) {
        return Theme.multAlpha(color, alpha);
    }

    private void drawBackground(Canvas canvas) {
        int width = getWidth(), height = getHeight();
        if (gradient == null || gradientHeight != height) {
            int[] colors = theme.background.length == 1 ? new int[] {theme.background[0], theme.background[0]} : theme.background;
            gradient = new LinearGradient(0, 0, 0, gradientHeight = height, colors, null, Shader.TileMode.CLAMP);
        }
        float round = host == null ? dp(16) : dp(26);
        path.rewind();
        rect.set(0, 0, width, height);
        path.addRoundRect(rect, host == null ? new float[] {round, round, round, round, round, round, round, round} : new float[] {round, round, round, round, 0, 0, 0, 0}, Path.Direction.CW);
        fill.setShader(gradient);
        fill.setColor(0xffffffff);
        canvas.drawPath(path, fill);
        fill.setShader(null);
        if (image != null) {
            float size = Math.max(width / (float) image.getWidth(), height / (float) image.getHeight());
            canvas.save();
            canvas.clipPath(path);
            rect.set((width - image.getWidth() * size) / 2, (height - image.getHeight() * size) / 2, (width + image.getWidth() * size) / 2, (height + image.getHeight() * size) / 2);
            canvas.drawBitmap(image, null, rect, picture);
            canvas.restore();
        }
    }

    private void label(Canvas canvas, String label, float x, float y, float size, int color, float maxWidth, boolean glow) {
        text.setTypeface(typeface);
        text.setTextSize(size);
        text.setColor(color);
        float width = text.measureText(label);
        if (width > maxWidth) {
            text.setTextSize(size * Math.max(.6f, maxWidth / width));
        }
        if (glow && theme.glow != 0) {
            text.setShadowLayer(dp(5), 0, 0, theme.glow);
        }
        canvas.drawText(label, x, y - (text.ascent() + text.descent()) / 2, text);
        text.clearShadowLayer();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        place();
        drawBackground(canvas);
        drawBar(canvas);
        for (Key key : keys) {
            drawKey(canvas, key);
        }
        for (Touch touch : touches) {
            if (!touch.committed) {
                drawCallout(canvas, touch);
            }
        }
    }

    private void drawBar(Canvas canvas) {
        if (!bar) {
            return;
        }
        float width = getWidth() / 3f;
        for (int i = 0; i < slots.size(); i++) {
            if (i == pressedSlot) {
                fill.setColor(faded(theme.keyText, .12f));
                rect.set(width * i + dp(4), dp(5), width * (i + 1) - dp(4), barHeight - dp(3));
                canvas.drawRoundRect(rect, dp(8), dp(8), fill);
            }
            String word = slots.get(i)[0];
            label(canvas, word.length() > 24 ? word.substring(0, 23) + "…" : word, width * (i + .5f), barHeight / 2, dp(17), theme.keyText, width - dp(16), false);
        }
        fill.setColor(faded(theme.keyText, .25f));
        for (int i = 1; i < 3; i++) {
            canvas.drawRect(width * i, barHeight * .27f, width * i + Math.max(1, dp(.5f)), barHeight * .73f, fill);
        }
    }

    private boolean isPressed(Key key) {
        for (Touch touch : touches) {
            if (!touch.committed && touch.key.is(key)) {
                return true;
            }
        }
        return false;
    }

    private void drawKey(Canvas canvas, Key key) {
        boolean pressed = isPressed(key);
        int background = theme.special, foreground = theme.specialText;
        if (key.kind == Kind.CHARACTER || key.kind == Kind.SPACE || key.kind == Kind.SHIFT && isShift()) {
            background = theme.key;
            foreground = theme.keyText;
        } else if (key.kind == Kind.RETURN) {
            background = theme.accent;
            foreground = theme.accentText;
        }
        if (key.strip) {
            foreground = faded(theme.keyText, pressed ? .45f : .85f);
        } else {
            float round = dp(8.5f);
            if (theme.shadow) {
                fill.setColor(0x4d000000);
                rect.set(key.frame);
                rect.offset(0, dp(1));
                canvas.drawRoundRect(rect, round, round, fill);
            }
            // A letter keeps its colour: the callout above it shows the press.
            boolean colored = pressed && (key.kind != Kind.CHARACTER || landscape);
            fill.setColor(colored && theme.pressed != 0 ? theme.pressed : background);
            canvas.drawRoundRect(key.frame, round, round, fill);
            if (theme.border != 0) {
                stroke.setColor(theme.border);
                stroke.setStrokeWidth(dp(1));
                rect.set(key.frame);
                rect.inset(dp(.5f), dp(.5f));
                canvas.drawRoundRect(rect, round, round, stroke);
            }
        }
        float x = key.frame.centerX(), y = key.frame.centerY(), width = key.frame.width() - dp(4);
        switch (key.kind) {
            case CHARACTER: label(canvas, shown(key.text), x, y, dp(landscape ? 22 : 25) * Math.min(1, key.frame.height() / dp(32)), foreground, width + dp(4), true); break;
            case SPACE: label(canvas, language.space, x, y, dp(16), foreground, width, true); break;
            case NUMBERS: label(canvas, "123", x, y, dp(16), foreground, width, true); break;
            case SYMBOLS: label(canvas, "#+=", x, y, dp(16), foreground, width, true); break;
            case LETTERS: {
                StringBuilder letters = new StringBuilder();
                for (char c : language.rows[0].substring(0, 3).toCharArray()) {
                    letters.append(language.hasCapitals() ? language.shifted(String.valueOf(c)) : String.valueOf(c));
                }
                label(canvas, letters.toString(), x, y, dp(16), foreground, width, true);
                break;
            }
            case LANGUAGE:
                if (!key.strip) {
                    label(canvas, language.shortName, x, y, dp(16), foreground, width, true);
                    break;
                }
            case SYSTEM: drawGlobe(canvas, x, y, key.strip ? 11 : 9, foreground); break;
            default: drawIcon(canvas, key.kind, x, y, foreground);
        }
    }

    private void pen(int color, float width) {
        icon.setColor(color);
        icon.setStyle(Paint.Style.STROKE);
        icon.setStrokeWidth(dp(width));
    }

    private void drawGlobe(Canvas canvas, float x, float y, float radius, int color) {
        pen(color, 1.6f);
        float r = dp(radius);
        canvas.drawCircle(x, y, r, icon);
        rect.set(x - r * .45f, y - r, x + r * .45f, y + r);
        canvas.drawOval(rect, icon);
        canvas.drawLine(x - r, y, x + r, y, icon);
        canvas.drawLine(x - r * .87f, y - r * .5f, x + r * .87f, y - r * .5f, icon);
        canvas.drawLine(x - r * .87f, y + r * .5f, x + r * .87f, y + r * .5f, icon);
    }

    private void line(float x, float y, float... points) {
        path.rewind();
        path.moveTo(x + dp(points[0]), y + dp(points[1]));
        for (int i = 2; i < points.length; i += 2) {
            path.lineTo(x + dp(points[i]), y + dp(points[i + 1]));
        }
    }

    private void drawIcon(Canvas canvas, Kind kind, float x, float y, int color) {
        pen(color, 1.8f);
        if (kind == Kind.SHIFT) {
            float up = capsLocked ? -2 : 0;
            line(x, y + dp(up), 0, -9, 9, 0, 4.5f, 0, 4.5f, 7, -4.5f, 7, -4.5f, 0, -9, 0);
            path.close();
            if (isShift()) {
                icon.setStyle(Paint.Style.FILL_AND_STROKE);
            }
            canvas.drawPath(path, icon);
            if (capsLocked) {
                canvas.drawLine(x - dp(4.5f), y + dp(9), x + dp(4.5f), y + dp(9), icon);
            }
        } else if (kind == Kind.DELETE) {
            line(x, y, -11, 0, -5, -7, 10, -7, 10, 7, -5, 7);
            path.close();
            canvas.drawPath(path, icon);
            canvas.drawLine(x - dp(1), y - dp(3), x + dp(5), y + dp(3), icon);
            canvas.drawLine(x - dp(1), y + dp(3), x + dp(5), y - dp(3), icon);
        } else if (kind == Kind.RETURN) {
            line(x, y, 9, -6, 9, 2, -9, 2);
            canvas.drawPath(path, icon);
            line(x, y, -4, -3, -9, 2, -4, 7);
            canvas.drawPath(path, icon);
        } else if (kind == Kind.EMOJI) {
            canvas.drawCircle(x, y, dp(9.5f), icon);
            rect.set(x - dp(5), y - dp(4), x + dp(5), y + dp(5));
            canvas.drawArc(rect, 20, 140, false, icon);
            icon.setStyle(Paint.Style.FILL);
            canvas.drawCircle(x - dp(3.2f), y - dp(2.5f), dp(1.4f), icon);
            canvas.drawCircle(x + dp(3.2f), y - dp(2.5f), dp(1.4f), icon);
        }
    }

    private void drawCallout(Canvas canvas, Touch touch) {
        if (touch.choices == null && (touch.key.kind != Kind.CHARACTER || landscape)) {
            return;
        }
        RectF frame = touch.key.frame;
        fill.setColor(0xff000000 | (theme.key >>> 24 > 0x80 ? theme.key : androidx.core.graphics.ColorUtils.compositeColors(faded(theme.keyText, .18f), 0xff000000 | theme.background[0])));
        fill.setShadowLayer(dp(4), 0, dp(1), 0x40000000);
        if (touch.choices == null) {
            float width = Math.max(frame.width() + dp(22), dp(46)), left = Math.min(Math.max(dp(2), frame.centerX() - width / 2), getWidth() - width - dp(2));
            float top = Math.max(0, frame.top - dp(56));
            rect.set(left, top, left + width, top + dp(54));
            canvas.drawRoundRect(rect, dp(12), dp(12), fill);
            fill.clearShadowLayer();
            label(canvas, shown(touch.key.text), rect.centerX(), rect.centerY(), dp(34), theme.keyText, rect.width(), false);
            return;
        }
        rect.set(choicesFrame(touch));
        canvas.drawRoundRect(rect, dp(12), dp(12), fill);
        fill.clearShadowLayer();
        float item = (rect.width() - dp(8)) / touch.choices.size(), left = rect.left + dp(4), top = rect.top + dp(4), bottom = rect.bottom - dp(4);
        for (int i = 0; i < touch.choices.size(); i++) {
            boolean chosen = i == touch.choice;
            if (chosen) {
                fill.setColor(theme.accent);
                rect.set(left + item * i, top, left + item * (i + 1), bottom);
                canvas.drawRoundRect(rect, dp(8), dp(8), fill);
            }
            label(canvas, touch.choices.get(i), left + item * (i + .5f), (top + bottom) / 2, dp(25), chosen ? theme.accentText : theme.keyText, item, false);
        }
    }

    private RectF choicesFrame(Touch touch) {
        int count = touch.choices.size();
        float item = Math.min(dp(38), (getWidth() - dp(12)) / (float) count), width = item * count + dp(8);
        RectF frame = touch.key.frame;
        // Opens to the left from a key on the right, so the first choice stays over the finger.
        int home = frame.centerX() > getWidth() / 2f ? count - 1 : 0;
        float x = Math.min(Math.max(dp(2), frame.centerX() - dp(4) - item * (home + .5f)), getWidth() - width - dp(2)), y = Math.max(0, frame.top - dp(54));
        return new RectF(x, y, x + width, y + dp(50));
    }

    /** Where the keys and the suggestions are on the screen, for the walk through the app in the emulator. */
    static String places() {
        AstraKeyboardView view = shownView == null ? null : shownView.get();
        if (view == null || !view.isShown()) {
            return "none";
        }
        view.place();
        int[] at = new int[2];
        view.getLocationOnScreen(at);
        StringBuilder result = new StringBuilder(view.language.id + (view.isShift() ? " shift" : "") + (view.capsLocked ? " caps" : ""));
        for (Key key : view.keys) {
            result.append('\t').append(key.kind == Kind.CHARACTER ? view.shown(key.text) : key.kind.name()).append('=').append(at[0] + (int) key.frame.centerX()).append(',').append(at[1] + (int) key.frame.centerY());
        }
        for (int i = 0; i < view.slots.size(); i++) {
            result.append("\tslot").append(i).append(':').append(view.slots.get(i)[0]).append('=').append(at[0] + (int) (view.getWidth() * (i + .5f) / 3)).append(',').append(at[1] + (int) (view.barHeight / 2));
        }
        return result.toString();
    }

    private static java.lang.ref.WeakReference<AstraKeyboardView> shownView;

    // MARK: touches

    /** The key whose shape is nearest, so the gaps belong to the keys beside them. */
    private Key keyAt(float x, float y) {
        Key best = null;
        float least = dp(24) * (float) dp(24);
        for (Key key : keys) {
            float dx = Math.max(Math.max(key.frame.left - x, 0), x - key.frame.right), dy = Math.max(Math.max(key.frame.top - y, 0), y - key.frame.bottom);
            float distance = dx * dx + dy * dy;
            if (distance < least || best == null && distance <= least) {
                best = key;
                least = distance;
            }
        }
        return best;
    }

    private Touch touch(int pointer) {
        for (Touch touch : touches) {
            if (touch.pointer == pointer) {
                return touch;
            }
        }
        return null;
    }

    @SuppressLint("ClickableViewAccessibility")
    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (host == null) {
            return false;
        }
        place();
        int index = event.getActionIndex(), pointer = event.getPointerId(index);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                cancelTouches();
                getParent().requestDisallowInterceptTouchEvent(true);
            case MotionEvent.ACTION_POINTER_DOWN:
                down(pointer, event.getX(index), event.getY(index));
                break;
            case MotionEvent.ACTION_MOVE:
                for (int i = 0; i < event.getPointerCount(); i++) {
                    move(event.getPointerId(i), event.getX(i), event.getY(i));
                }
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                up(pointer, event.getX(index), event.getY(index));
                break;
            case MotionEvent.ACTION_CANCEL:
                cancelTouches();
        }
        invalidate();
        return true;
    }

    private void click() {
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
        AudioManager audio = (AudioManager) getContext().getSystemService(Context.AUDIO_SERVICE);
        if (audio != null) {
            audio.playSoundEffect(AudioManager.FX_KEYPRESS_STANDARD); // follows the phone's touch sounds setting
        }
    }

    private void down(int pointer, float x, float y) {
        if (bar && y < barHeight) {
            pressedSlot = Math.min(2, (int) (x / (getWidth() / 3f)));
            slotPointer = pointer;
            return;
        }
        Key key = keyAt(x, y);
        if (key == null) {
            return;
        }
        // Two thumbs: a new finger types the letter under the one still down.
        for (Touch other : new ArrayList<>(touches)) {
            if (!other.committed && other.key.kind == Kind.CHARACTER) {
                commit(other);
            }
        }
        Touch touch = new Touch();
        touch.pointer = pointer;
        touch.key = key;
        touch.x = x;
        touches.add(touch);
        click();
        if (key.kind == Kind.DELETE) {
            deleteBackward();
            hold(touch, 500, new Runnable() {
                private int count;

                @Override
                public void run() {
                    if (++count > 20) {
                        deleteWord();
                    } else {
                        deleteBackward();
                    }
                    click();
                    hold(touch, 100, this);
                }
            });
        } else if (key.kind == Kind.LANGUAGE || key.kind == Kind.SYSTEM) {
            hold(touch, 500, () -> {
                touch.committed = true;
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                host.openSystemKeyboard();
            });
        } else {
            holdLetter(touch);
        }
    }

    private void hold(Touch touch, long delay, Runnable action) {
        release(touch);
        touch.hold = action;
        AndroidUtilities.runOnUIThread(action, delay);
    }

    private void release(Touch touch) {
        if (touch.hold != null) {
            AndroidUtilities.cancelRunOnUIThread(touch.hold);
            touch.hold = null;
        }
    }

    /** Holding a letter opens the letters behind it. */
    private void holdLetter(Touch touch) {
        release(touch);
        if (touch.key.kind != Kind.CHARACTER) {
            return;
        }
        ArrayList<String> alternates = language.alternates(touch.key.text, isShift());
        if (alternates.isEmpty()) {
            return;
        }
        hold(touch, 400, () -> {
            if (alternates.size() > 1) {
                // A single letter behind the key is typed on lifting the finger; among several, the key's own is first.
                alternates.add(0, shown(touch.key.text));
                if (touch.key.frame.centerX() > getWidth() / 2f) {
                    Collections.reverse(alternates);
                    touch.choice = alternates.size() - 1;
                }
            }
            touch.choices = alternates;
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
            invalidate();
        });
    }

    private void move(int pointer, float x, float y) {
        if (pointer == slotPointer) {
            pressedSlot = y < barHeight + dp(20) ? Math.max(0, Math.min(2, (int) (x / (getWidth() / 3f)))) : -1;
            return;
        }
        Touch touch = touch(pointer);
        if (touch == null || touch.committed) {
            return;
        }
        if (touch.choices != null) {
            if (Math.abs(x - touch.x) > dp(10)) {
                RectF frame = choicesFrame(touch);
                int choice = (int) Math.floor((x - frame.left - dp(4)) / ((frame.width() - dp(8)) / touch.choices.size()));
                touch.choice = Math.max(0, Math.min(touch.choices.size() - 1, choice));
            }
            return;
        }
        // A finger sliding over the letters moves to the letter under it before it is lifted.
        Key key = touch.key.kind == Kind.CHARACTER ? keyAt(x, y) : null;
        if (key != null && key.kind == Kind.CHARACTER && key != touch.key) {
            touch.key = key;
            touch.x = x;
            holdLetter(touch);
        }
    }

    private void up(int pointer, float x, float y) {
        if (pointer == slotPointer) {
            int slot = pressedSlot;
            pressedSlot = slotPointer = -1;
            if (slot >= 0 && slot < slots.size()) {
                accept(slots.get(slot)[1]);
            }
            return;
        }
        Touch touch = touch(pointer);
        if (touch != null) {
            touches.remove(touch);
            if (!touch.committed) {
                commit(touch);
            }
        }
    }

    private void commit(Touch touch) {
        touch.committed = true;
        release(touch);
        if (touch.choices != null) {
            type(touch.choices.get(touch.choice));
        } else {
            perform(touch.key);
        }
    }

    private void cancelTouches() {
        for (Touch touch : touches) {
            release(touch);
        }
        touches.clear();
        pressedSlot = slotPointer = -1;
        invalidate();
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        if (host == null) {
            return;
        }
        landscape = AndroidUtilities.displaySize.x > AndroidUtilities.displaySize.y;
        if (landscape != builtLandscape) { // turned while it is on screen: other keys, with the strip or without it
            cancelTouches();
            rebuild();
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        cancelTouches(); // nothing keeps repeating, the delete key above all
        if (host == null) {
            image = null;
        }
        super.onDetachedFromWindow();
    }

    @Override
    protected void onVisibilityChanged(View changed, int visibility) {
        super.onVisibilityChanged(changed, visibility);
        if (visibility != VISIBLE && touches != null) {
            cancelTouches();
        }
    }

    // MARK: typing

    private String before() {
        EditText field = host == null ? null : host.field();
        if (field == null) {
            return null;
        }
        int start = Math.min(field.getSelectionStart(), field.getSelectionEnd());
        return start < 0 ? null : field.getText().subSequence(Math.max(0, start - 200), start).toString();
    }

    private boolean hasSelection() {
        EditText field = host.field();
        return field != null && field.getSelectionStart() != field.getSelectionEnd();
    }

    private void insert(String value) {
        replace(0, value);
    }

    /** Puts {@code value} instead of the selection and {@code back} characters before it. */
    private void replace(int back, String value) {
        EditText field = host.field();
        if (field == null) {
            return;
        }
        typing = true;
        try {
            Editable content = field.getText();
            int a = field.getSelectionStart(), b = field.getSelectionEnd();
            if (a < 0 || b < 0) {
                a = b = content.length();
            }
            int start = Math.max(0, Math.min(a, b) - back), end = Math.max(a, b);
            Selection.setSelection(content, end); // moves with the text, also past what is added in answer to it (a calculated result)
            content.replace(start, end, value);
        } catch (Exception e) {
            FileLog.e(e);
        }
        typing = false;
        lastContext = before();
    }

    private void press(int code) {
        EditText field = host.field();
        if (field == null) {
            return;
        }
        typing = true;
        try { // the field removes whole emoji itself, and Enter follows the "send by Enter" setting
            long now = SystemClock.uptimeMillis();
            field.dispatchKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_DOWN, code, 0));
            field.dispatchKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_UP, code, 0));
        } catch (Exception e) {
            FileLog.e(e);
        }
        typing = false;
        lastContext = before();
    }

    private void deleteBackward() {
        press(KeyEvent.KEYCODE_DEL);
        suggestionSpace = false;
        lastSpace = 0;
        updateShift();
        updateSuggestions();
    }

    /** Delete held long: whole words go, back to the previous space. */
    private void deleteWord() {
        String before = before();
        if (hasSelection() || before == null || before.isEmpty()) {
            deleteBackward();
            return;
        }
        int start = before.length();
        while (start > 0 && Character.isWhitespace(before.charAt(start - 1))) {
            start--;
        }
        while (start > 0 && !Character.isWhitespace(before.charAt(start - 1))) {
            start--;
        }
        replace(before.length() - start, "");
        updateShift();
        updateSuggestions();
    }

    /** Punctuation after an accepted suggestion takes the place of its space. */
    private void type(String value) {
        replace(suggestionSpace && ".,!?:;)…".contains(value) && !hasSelection() ? 1 : 0, value);
        suggestionSpace = false;
        lastSpace = 0;
        if (shifted && !capsLocked) {
            shifted = false;
        }
        updateSuggestions();
    }

    private void accept(String value) {
        click();
        replace(word().length(), value + " ");
        suggestionSpace = true;
        if (shifted && !capsLocked) {
            shifted = false;
        }
        updateSuggestions();
    }

    private void perform(Key key) {
        long now = SystemClock.uptimeMillis();
        switch (key.kind) {
            case CHARACTER:
                type(shown(key.text));
                break;
            case SPACE: {
                String before = before();
                int length = before == null ? 0 : before.length();
                // Two spaces end the sentence.
                if (now - lastSpace < 450 && length > 1 && before.endsWith(" ") && Character.isLetterOrDigit(before.charAt(length - 2)) && !hasSelection()) {
                    replace(1, ". ");
                    lastSpace = 0;
                } else {
                    insert(" ");
                    lastSpace = suggestionSpace ? 0 : now;
                }
                suggestionSpace = false;
                if (page != LETTERS) {
                    page = LETTERS;
                    rebuild();
                }
                updateShift();
                updateSuggestions();
                break;
            }
            case RETURN:
                press(KeyEvent.KEYCODE_ENTER);
                suggestionSpace = false;
                updateShift();
                updateSuggestions();
                break;
            case SHIFT:
                if (now - lastShiftTap < 300) {
                    capsLocked = shifted = true;
                } else if (capsLocked) {
                    capsLocked = shifted = false;
                } else {
                    shifted = !shifted;
                }
                lastShiftTap = now;
                updateSuggestions();
                break;
            case NUMBERS:
            case SYMBOLS:
            case LETTERS:
                page = key.kind == Kind.NUMBERS ? NUMBERS : key.kind == Kind.SYMBOLS ? SYMBOLS : LETTERS;
                rebuild();
                break;
            case LANGUAGE: {
                ArrayList<String> languages = languages();
                int height = desiredHeight();
                language = AstraKeyboardData.language(languages.get((languages.indexOf(language.id) + 1) % languages.size()));
                prefs().edit().putString("language", language.id).apply();
                language.loadWords(this::updateSuggestions);
                shifted = capsLocked = false;
                page = LETTERS;
                rebuild();
                updateShift();
                updateSuggestions();
                if (height != desiredHeight()) { // Kazakh and Armenian have a row more
                    heightChanged.run();
                }
                break;
            }
            case SYSTEM:
                host.openSystemKeyboard();
                break;
            case EMOJI:
                host.openEmoji();
                break;
            default:
        }
        invalidate();
    }

    private Runnable heightChanged;

    /** Runs when the panel needs another height. */
    public void setOnHeightChanged(Runnable listener) {
        heightChanged = listener;
    }

    /** The field changed without this keyboard: a sent message, a moved caret, an edit. */
    public void contextChanged() {
        if (host == null || typing || checkQueued) {
            return;
        }
        checkQueued = true;
        AndroidUtilities.runOnUIThread(() -> {
            checkQueued = false;
            String before = before();
            if (before == null || before.equals(lastContext)) {
                return; // a Shift the person pressed stays
            }
            lastContext = before;
            suggestionSpace = false;
            updateShift();
            updateSuggestions();
        });
    }

    private static boolean startsSentence(String head) {
        String trimmed = head.replace(" ", "");
        return trimmed.isEmpty() || head.endsWith("\n") || head.endsWith(" ") && ".!?…".indexOf(trimmed.charAt(trimmed.length() - 1)) >= 0;
    }

    /** A capital letter at the start of the message and of a sentence. */
    private void updateShift() {
        String before = before();
        if (page != LETTERS || capsLocked || before == null || !language.hasCapitals()) {
            return;
        }
        shifted = startsSentence(before);
        invalidate();
    }

    private String word() {
        String before = before();
        if (before == null) {
            return "";
        }
        int start = before.length();
        while (start > 0) {
            char c = before.charAt(start - 1);
            if (!Character.isLetter(c) && !((c == '\'' || c == '’' || c == '-') && start < before.length())) {
                break;
            }
            start--;
        }
        while (start < before.length() && !Character.isLetter(before.charAt(start))) {
            start++;
        }
        return before.substring(start);
    }

    private void updateSuggestions() {
        slots.clear();
        invalidate();
        if (!bar || host == null) {
            return;
        }
        String word = word(), before = before();
        if (word.isEmpty()) {
            boolean start = before == null || startsSentence(before);
            for (String common : start ? language.starters() : language.middles()) {
                String shown = start || isShift() ? language.capitalized(common) : common;
                slots.add(new String[] {shown, shown});
            }
            return;
        }
        ArrayList<String> candidates = language.completions(word, 4);
        boolean wrong = candidates.isEmpty() && !language.knows(word);
        if (!language.knows(word) && candidates.size() < 2) {
            candidates.addAll(language.corrections(word, 3));
        }
        slots.add(new String[] {wrong ? "«" + word + "»" : word, word});
        HashSet<String> seen = new HashSet<>();
        seen.add(word.toLowerCase(Locale.ROOT));
        boolean capital = Character.isUpperCase(word.charAt(0));
        for (String candidate : candidates) {
            if (slots.size() < 3 && seen.add(candidate.toLowerCase(Locale.ROOT))) {
                String shown = capital ? language.capitalized(candidate) : candidate;
                slots.add(new String[] {shown, shown});
            }
        }
    }
}
