package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.os.SystemClock;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.view.MotionEvent;
import android.view.VelocityTracker;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.dynamicanimation.animation.DynamicAnimation;
import androidx.dynamicanimation.animation.SpringAnimation;
import androidx.dynamicanimation.animation.SpringForce;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.Emoji;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ActionBar.BaseFragment;

import java.util.HashMap;

/**
 * "Серийчик": the little flame that lives in a chat with a streak. It grows with the streak, shows how today goes and
 * wears what the best streak unlocked. Drawn in a box of 100 x 104 units (y down, the feet stand on y = 100).
 */
public class AstraStreakPet {
    static final int HEAD = 0, FACE = 1, TOP = 2, BOTTOM = 3, FEET = 4, EXTRA = 5;
    private static final String[] SLOTS = {"head", "face", "top", "bottom", "feet", "extra"};

    static class Item {
        final String id;
        final int slot;
        final int days;
        final String title;
        final int image;
        final float x, y, width, height;
        /** 0 hangs from y, 1 is centred on it, 2 stands on it. */
        final int anchor;

        Item(String id, int slot, int days, String ru, String en, int image, float x, float y, float width, float height, int anchor) {
            this.id = id;
            this.slot = slot;
            this.days = days;
            this.title = AstraStrings.t(ru, en);
            this.image = image;
            this.x = x;
            this.y = y;
            this.width = width;
            this.height = height;
            this.anchor = anchor;
        }
    }

    static Item[] wardrobe() {
        return new Item[]{
            new Item("beanie", HEAD, 0, "Шапка", "Beanie", R.drawable.astra_pet_beanie, 50, 30, 52, 0, 2),
            new Item("cap", HEAD, 3, "Кепка", "Cap", R.drawable.astra_pet_cap, 54, 32, 56, 0, 2),
            new Item("flowers", HEAD, 5, "Венок", "Flower Crown", R.drawable.astra_pet_flowers, 50, 32, 56, 0, 2),
            new Item("fedora", HEAD, 14, "Шляпа", "Fedora", R.drawable.astra_pet_fedora, 50, 32, 62, 0, 2),
            new Item("pirate", HEAD, 30, "Пират", "Pirate Hat", R.drawable.astra_pet_pirate, 50, 31, 66, 0, 2),
            new Item("sunglasses", FACE, 7, "Очки", "Sunglasses", R.drawable.astra_pet_sunglasses, 50, 45, 46, 0, 1),
            new Item("tshirt", TOP, 0, "Футболка", "T-Shirt", R.drawable.astra_pet_tshirt, 50, 59, 70, 30, 0),
            new Item("hoodie", TOP, 2, "Худи", "Hoodie", R.drawable.astra_pet_hoodie, 50, 59, 70, 30, 0),
            new Item("sweater", TOP, 10, "Свитер", "Sweater", R.drawable.astra_pet_sweater, 50, 59, 70, 30, 0),
            new Item("hawaii", TOP, 21, "Гавайка", "Hawaiian", R.drawable.astra_pet_hawaii, 50, 59, 70, 30, 0),
            new Item("vest", TOP, 40, "Жилетка", "Denim Vest", R.drawable.astra_pet_vest, 50, 59, 70, 30, 0),
            new Item("tuxedo", TOP, 100, "Смокинг", "Tuxedo", R.drawable.astra_pet_tuxedo, 50, 59, 70, 30, 0),
            new Item("jeans", BOTTOM, 0, "Шорты", "Denim Shorts", R.drawable.astra_pet_jeans, 50, 84, 38, 16, 0),
            new Item("cargo", BOTTOM, 4, "Карго", "Cargo Shorts", R.drawable.astra_pet_cargo, 50, 84, 38, 16, 0),
            new Item("pinkSkirt", BOTTOM, 6, "Юбка", "Skirt", R.drawable.astra_pet_pinkskirt, 50, 84, 38, 16, 0),
            new Item("graySkirt", BOTTOM, 12, "Мини", "Mini Skirt", R.drawable.astra_pet_grayskirt, 50, 84, 38, 16, 0),
            new Item("plaid", BOTTOM, 25, "Пижама", "Plaid Pants", R.drawable.astra_pet_plaid, 50, 84, 38, 16, 0),
            new Item("sneakers", FEET, 1, "Кеды", "Sneakers", R.drawable.astra_pet_sneakers, 50, 103, 34, 0, 2),
            new Item("bag", EXTRA, 3, "Сумка", "Bag", R.drawable.astra_pet_bag, 12, 76, 22, 0, 1),
            new Item("scarf", EXTRA, 8, "Шарф", "Scarf", R.drawable.astra_pet_scarf, 50, 57, 38, 30, 0),
            new Item("mic", EXTRA, 15, "Микрофон", "Microphone", R.drawable.astra_pet_mic, 92, 64, 14, 0, 1),
            new Item("skateboard", EXTRA, 30, "Скейт", "Skateboard", R.drawable.astra_pet_skateboard, 88, 92, 34, 0, 1),
            new Item("boombox", EXTRA, 50, "Магнитофон", "Boombox", R.drawable.astra_pet_boombox, 10, 76, 30, 0, 1),
            new Item("watch", EXTRA, 70, "Часы", "Watch", R.drawable.astra_pet_watch, 89, 71, 13, 0, 1)
        };
    }

    static String slotTitle(int slot) {
        switch (slot) {
            case HEAD: return AstraStrings.t("На голову", "Head");
            case FACE: return AstraStrings.t("На лицо", "Face");
            case TOP: return AstraStrings.t("Верх", "Top");
            case BOTTOM: return AstraStrings.t("Низ", "Bottom");
            case FEET: return AstraStrings.t("Обувь", "Shoes");
            default: return AstraStrings.t("Аксессуар", "Accessory");
        }
    }

    // Growth and mood.

    static final int[] STAGE_FROM = {0, 3, 7, 30, 100};
    private static final int[][] STAGE_COLORS = {
        {0xFFFFF3A0, 0xFFFFB02E, 0xFFFF6A13}, {0xFFFFF0A0, 0xFFFF9A22, 0xFFF2470F}, {0xFFFFE7A0, 0xFFFF7F1E, 0xFFE0300C},
        {0xFFFFD9EC, 0xFFFF6FA8, 0xFFD6245B}, {0xFFE4FAFF, 0xFF6FC8FF, 0xFF5B3DF0}};
    private static final float[] STAGE_SCALE = {0.8f, 0.87f, 0.94f, 1f, 1f};

    static int stage(int days) {
        int stage = 0;
        while (stage + 1 < STAGE_FROM.length && days >= STAGE_FROM[stage + 1]) {
            stage++;
        }
        return stage;
    }

    static String stageName(int stage) {
        String[] ru = {"Искорка", "Огонёк", "Пламя", "Костёр", "Звезда"};
        String[] en = {"Spark", "Flicker", "Flame", "Blaze", "Star"};
        return AstraStrings.t(ru[stage], en[stage]);
    }

    static final int HAPPY = 0, WAITING = 1, SAD = 2, SLEEPY = 3;

    static int mood(AstraStreaks.State state) {
        if (state == null) {
            return SLEEPY;
        }
        return state.todayDone ? HAPPY : state.restorableDay != 0 ? SAD : state.count == 0 ? SLEEPY : WAITING;
    }

    // What it wears.

    static class Look {
        String name = "";
        int best;
        final String[] items = new String[SLOTS.length];
    }

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_pets", Context.MODE_PRIVATE);
    }

    private static String key(int account, long friend) {
        return UserConfig.getInstance(account).getClientUserId() + "_" + friend;
    }

    static Look look(int account, long friend) {
        Look look = new Look();
        try {
            JSONObject json = new JSONObject(prefs().getString(key(account, friend), "{}"));
            look.name = json.optString("name", "");
            look.best = json.optInt("best");
            for (int i = 0; i < SLOTS.length; i++) {
                look.items[i] = json.optString(SLOTS[i], null);
            }
        } catch (Exception ignore) {
        }
        return look;
    }

    static void saveLook(int account, long friend, Look look) {
        JSONObject json = AstraBot.json("name", look.name, "best", look.best);
        for (int i = 0; i < SLOTS.length; i++) {
            if (look.items[i] != null) {
                try {
                    json.put(SLOTS[i], look.items[i]);
                } catch (Exception ignore) {
                }
            }
        }
        prefs().edit().putString(key(account, friend), json.toString()).apply();
        for (Runnable listener : AstraStreaks.listeners) {
            listener.run();
        }
    }

    private static final HashMap<Integer, Bitmap> bitmaps = new HashMap<>();

    static Bitmap bitmap(int resource) {
        Bitmap bitmap = bitmaps.get(resource);
        if (bitmap == null) {
            bitmaps.put(resource, bitmap = BitmapFactory.decodeResource(ApplicationLoader.applicationContext.getResources(), resource));
        }
        return bitmap;
    }

    /** The creature: it breathes, sways and blinks. */
    static class PetView extends View {
        private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint image = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private final Path path = new Path();
        private final RectF rect = new RectF();
        private final HashMap<String, Item> items = new HashMap<>();
        private int stage;
        private int mood = WAITING;
        private Look look = new Look();
        private long hopAt;
        /** In a chat it moves smoothly for a while after something happened to it, then with half the frames. */
        boolean calmsDown;
        /** Drawn at the top of a view that is higher than wide, with room for something under it. */
        boolean atTop;
        private long livelyUntil;

        /** Made once for all pets: the drawing has its own coordinates, so they fit every size. */
        private static final Shader[] GLOWS = new Shader[STAGE_COLORS.length], BODIES = new Shader[STAGE_COLORS.length], EYES = new Shader[2];

        private static Shader glow(int stage) {
            if (GLOWS[stage] == null) {
                int[] colors = STAGE_COLORS[stage];
                GLOWS[stage] = new RadialGradient(50, 54, 58, new int[]{colors[1], colors[1] & 0xFFFFFF}, new float[]{0.5f, 1}, Shader.TileMode.CLAMP);
            }
            return GLOWS[stage];
        }

        private static Shader body(int stage) {
            if (BODIES[stage] == null) {
                BODIES[stage] = new RadialGradient(50, 58, 44, STAGE_COLORS[stage], new float[]{0.08f, 0.58f, 1}, Shader.TileMode.CLAMP);
            }
            return BODIES[stage];
        }

        private static Shader eye(int x) {
            int i = x < 50 ? 0 : 1;
            if (EYES[i] == null) {
                EYES[i] = new RadialGradient(x, 46.7f, 6, 0xFF8A4A22, 0xFF3B1A0C, Shader.TileMode.CLAMP);
            }
            return EYES[i];
        }

        private void liven() {
            livelyUntil = SystemClock.uptimeMillis() + 10000;
            invalidate();
        }

        PetView(Context context) {
            super(context);
            line.setStyle(Paint.Style.STROKE);
            line.setStrokeCap(Paint.Cap.ROUND);
            for (Item item : wardrobe()) {
                items.put(item.id, item);
            }
        }

        void update(int days, int mood, Look look) {
            if (this.stage != stage(days) || this.mood != mood) {
                liven();
            }
            this.stage = stage(days);
            this.mood = mood;
            this.look = look;
            invalidate();
        }

        void hop() {
            hopAt = SystemClock.uptimeMillis();
            liven();
        }

        private void quad(Canvas canvas, int color, float width, float x1, float y1, float cx, float cy, float x2, float y2) {
            path.rewind();
            path.moveTo(x1, y1);
            path.quadTo(cx, cy, x2, y2);
            line.setColor(color);
            line.setStrokeWidth(width);
            canvas.drawPath(path, line);
        }

        private void oval(Canvas canvas, int color, float x, float y, float width, float height) {
            fill.setShader(null);
            fill.setColor(color);
            rect.set(x - width / 2, y - height / 2, x + width / 2, y + height / 2);
            canvas.drawOval(rect, fill);
        }

        private void item(Canvas canvas, int slot) {
            Item item = look.items[slot] == null ? null : items.get(look.items[slot]);
            Bitmap bitmap = item == null ? null : bitmap(item.image);
            if (bitmap == null) {
                return;
            }
            float height = item.height != 0 ? item.height : item.width * bitmap.getHeight() / bitmap.getWidth();
            float top = item.anchor == 0 ? item.y : item.anchor == 1 ? item.y - height / 2 : item.y - height;
            rect.set(item.x - item.width / 2, top, item.x + item.width / 2, top + height);
            canvas.drawBitmap(bitmap, null, rect, image);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float side = Math.min(getWidth(), getHeight());
            if (side <= 0) {
                return;
            }
            boolean still = AstraLook.reducesMotion();
            float time = still ? 0 : SystemClock.uptimeMillis() % 1000000 / 1000f;
            float unit = side * STAGE_SCALE[stage] / 118f;
            float hop = 0;
            float since = (SystemClock.uptimeMillis() - hopAt) / 600f;
            if (hopAt != 0 && since < 1) {
                hop = -side * 0.18f * (float) Math.abs(Math.sin(since * Math.PI * 1.5)) * (1 - since * 0.6f);
            }
            canvas.save();
            canvas.translate(getWidth() / 2f - 50 * unit, (atTop ? side : (getHeight() + side) / 2f) - 104 * unit + hop);
            canvas.scale(unit, unit);
            canvas.rotate(still ? 0 : 2.3f * (float) Math.sin(time * Math.PI / 1.7), 50, 104);
            canvas.scale(1, still ? 1 : 1.005f + 0.035f * (float) Math.sin(time * Math.PI / 1.1), 50, 104);

            int[] colors = STAGE_COLORS[stage];
            // Legs.
            fill.setShader(null);
            fill.setColor(colors[2]);
            for (int x = 41; x <= 59; x += 18) {
                rect.set(x - 3.6f, 78, x + 3.6f, 96);
                canvas.drawRoundRect(rect, 3.6f, 3.6f, fill);
                oval(canvas, colors[2], x + (x < 50 ? -1.5f : 1.5f), 96, 10.4f, 6);
            }
            item(canvas, FEET);
            item(canvas, BOTTOM);
            // Arms.
            float wave = still || time % 4.2f < 2.5f ? 0 : -1.2f * (float) Math.sin((time % 4.2f - 2.5f) * Math.PI * 2.4);
            quad(canvas, colors[2], 6, 18, 58, 10, 66 + wave, 11, 75 + wave);
            quad(canvas, colors[2], 6, 82, 58, 90, 66 + wave, 89, 75 + wave);
            // The glow, then the body: a round belly with three tongues of flame.
            float glow = still ? 0.35f : 0.32f + 0.08f * (float) Math.sin(time * 4.8);
            fill.setShader(glow(stage));
            fill.setAlpha((int) (255 * glow));
            canvas.drawCircle(50, 54, 58, fill);
            fill.setAlpha(255);
            path.rewind();
            path.moveTo(50, 4);
            path.cubicTo(56, 14, 66, 18, 70, 30);
            path.cubicTo(72, 24, 74, 20, 78, 17);
            path.cubicTo(80, 27, 86, 38, 86, 54);
            path.cubicTo(86, 74, 70, 86, 50, 86);
            path.cubicTo(30, 86, 14, 74, 14, 54);
            path.cubicTo(14, 40, 20, 30, 24, 22);
            path.cubicTo(27, 27, 29, 30, 31, 33);
            path.cubicTo(33, 22, 42, 14, 50, 4);
            path.close();
            fill.setShader(body(stage));
            canvas.drawPath(path, fill);
            fill.setShader(null);
            path.rewind();
            path.moveTo(50, 22);
            path.cubicTo(56, 32, 62, 40, 62, 50);
            path.cubicTo(62, 58, 56, 62, 50, 62);
            path.cubicTo(44, 62, 38, 58, 38, 50);
            path.cubicTo(38, 40, 44, 32, 50, 22);
            path.close();
            fill.setColor(colors[0] & 0xFFFFFF | 0x59000000);
            canvas.drawPath(path, fill);
            // The face.
            if (mood != SAD) {
                oval(canvas, 0x61FF5A6E, 31, 54.5f, 12, 7.2f);
                oval(canvas, 0x61FF5A6E, 69, 54.5f, 12, 7.2f);
            }
            if (mood == SLEEPY) {
                quad(canvas, 0xFF5A2412, 1.8f, 32.5f, 45.5f, 38, 49, 43.5f, 45.5f);
                quad(canvas, 0xFF5A2412, 1.8f, 56.5f, 45.5f, 62, 49, 67.5f, 45.5f);
            } else {
                float blink = time % 3.6f;
                canvas.save();
                canvas.scale(1, !still && blink > 3.3f && blink < 3.55f ? Math.max(0.1f, Math.abs(blink - 3.42f) / 0.13f) : 1, 50, 45);
                for (int x = 38; x <= 62; x += 24) {
                    oval(canvas, 0xFFFFFFFF, x, 45, 14.4f, 16.4f);
                    fill.setShader(eye(x));
                    rect.set(x - 5.4f, 40, x + 5.4f, 52.4f);
                    canvas.drawOval(rect, fill);
                    oval(canvas, 0xFF1D0C05, x, 46.6f, 5.6f, 6.4f);
                    oval(canvas, 0xFFFFFFFF, x - 3.9f, 43.4f, 3.7f, 4.3f);
                    oval(canvas, 0xFFFFFFFF, x + 3.1f, 48.4f, 1.8f, 1.8f);
                }
                canvas.restore();
            }
            boolean sad = mood == SAD;
            quad(canvas, 0xFF9B3A10, 1.8f, 33, 33.5f, 38, sad ? 33.5f : 31, 42.5f, sad ? 31 : 33);
            quad(canvas, 0xFF9B3A10, 1.8f, 57.5f, sad ? 31 : 33, 62, sad ? 33.5f : 31, 67, 33.5f);
            if (mood == HAPPY) {
                path.rewind();
                path.moveTo(45, 56);
                path.quadTo(50, 63, 55, 56);
                path.close();
                fill.setShader(null);
                fill.setColor(0xFF7A2412);
                canvas.drawPath(path, fill);
                quad(canvas, 0xFF7A2412, 2, 45, 56, 50, 63, 55, 56);
            } else if (mood == WAITING) {
                quad(canvas, 0xFF7A2412, 2, 46, 57, 50, 60, 54, 57);
            } else if (mood == SLEEPY) {
                oval(canvas, 0xFF7A2412, 50, 58.2f, 4, 4.4f);
            } else {
                quad(canvas, 0xFF7A2412, 2, 46, 60, 50, 56, 54, 60);
                oval(canvas, 0xFF7CCBFF, 64.5f, 54.5f + (still ? 0 : time % 1.4f / 1.4f * 9), 4, 5.6f);
            }
            item(canvas, TOP);
            boolean scarf = "scarf".equals(look.items[EXTRA]);
            if (scarf) {
                item(canvas, EXTRA);
            }
            item(canvas, FACE);
            item(canvas, HEAD);
            if (!scarf) {
                item(canvas, EXTRA);
            }
            canvas.restore();
            if (!still && isAttachedToWindow() && isShown()) {
                postInvalidateDelayed(calmsDown && SystemClock.uptimeMillis() > livelyUntil ? 66 : 33);
            }
        }

        @Override
        protected void onVisibilityChanged(View changedView, int visibility) {
            super.onVisibilityChanged(changedView, visibility);
            liven();
        }
    }

    /** The pet over an open chat: dragged anywhere, tapped for its page. */
    public static class Floating extends PetView {
        private final BaseFragment fragment;
        private final long friend;
        private final Runnable reload = this::reload;
        private final Paint pill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final TextPaint number = new TextPaint(Paint.ANTI_ALIAS_FLAG);
        private final RectF pillRect = new RectF();
        private final SpringAnimation flyX = new SpringAnimation(this, DynamicAnimation.X), flyY = new SpringAnimation(this, DynamicAnimation.Y);
        private final SpringAnimation growX = new SpringAnimation(this, DynamicAnimation.SCALE_X), growY = new SpringAnimation(this, DynamicAnimation.SCALE_Y);
        private final Runnable appear = this::appear;
        private VelocityTracker velocity;
        private StaticLayout badge;
        private float badgeWidth;
        private boolean appeared;
        private float downX, downY, startX, startY;
        private boolean dragging;

        /** Puts the pet into the chat; it shows itself while there is a streak. */
        public static void attach(BaseFragment fragment, ViewGroup chat, long dialogId) {
            if (dialogId > 0 && dialogId != AstraBot.userId(fragment.getCurrentAccount())) {
                chat.addView(new Floating(fragment, dialogId), new FrameLayout.LayoutParams(AndroidUtilities.dp(72), AndroidUtilities.dp(88)));
            }
        }

        private Floating(BaseFragment fragment, long friend) {
            super(fragment.getParentActivity());
            this.fragment = fragment;
            this.friend = friend;
            calmsDown = true;
            atTop = true;
            pill.setColor(0x8C000000);
            number.setColor(0xFFFFFFFF);
            number.setTextSize(AndroidUtilities.dp(12));
            number.setTypeface(AndroidUtilities.bold());
            for (SpringAnimation animation : new SpringAnimation[]{flyX, flyY, growX, growY}) {
                animation.setSpring(new SpringForce().setStiffness(380).setDampingRatio(0.7f));
            }
            setContentDescription(AstraStrings.t("Серийчик", "Streak Buddy"));
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            if (badge != null) {
                float width = Math.max(AndroidUtilities.dp(30), badgeWidth + AndroidUtilities.dp(12)), top = getWidth() - AndroidUtilities.dp(4);
                pillRect.set((getWidth() - width) / 2, top, (getWidth() + width) / 2, top + AndroidUtilities.dp(18));
                canvas.drawRoundRect(pillRect, AndroidUtilities.dp(9), AndroidUtilities.dp(9), pill);
                canvas.save();
                canvas.translate((getWidth() - badgeWidth) / 2, pillRect.centerY() - badge.getHeight() / 2f);
                badge.draw(canvas);
                canvas.restore();
            }
        }

        private void appear() {
            animate().alpha(1).setDuration(200).start();
            grow(1);
        }

        private void grow(float scale) {
            if (AstraLook.reducesMotion()) {
                setScaleX(scale);
                setScaleY(scale);
                return;
            }
            growX.animateToFinalPosition(scale);
            growY.animateToFinalPosition(scale);
        }

        /** It goes a little further where it was thrown, and stays there. */
        private void drop(ViewGroup parent) {
            dragging = false;
            float x = getX(), y = getY();
            if (velocity != null) {
                velocity.computeCurrentVelocity(1000);
                x += velocity.getXVelocity() * 0.08f;
                y += velocity.getYVelocity() * 0.08f;
            }
            x = clampX(parent, x);
            y = clampY(parent, y);
            prefs().edit().putFloat("x", x / Math.max(1, parent.getWidth() - getWidth())).putFloat("y", y / Math.max(1, parent.getHeight() - getHeight())).apply();
            grow(1);
            if (AstraLook.reducesMotion()) {
                setX(x);
                setY(y);
            } else {
                flyX.animateToFinalPosition(x);
                flyY.animateToFinalPosition(y);
            }
        }

        @Override
        protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            AstraStreaks.listeners.add(reload);
            reload();
        }

        @Override
        protected void onDetachedFromWindow() {
            super.onDetachedFromWindow();
            AstraStreaks.listeners.remove(reload);
            AndroidUtilities.cancelRunOnUIThread(appear);
            for (SpringAnimation animation : new SpringAnimation[]{flyX, flyY, growX, growY}) {
                animation.cancel();
            }
            setScaleX(1);
            setScaleY(1);
            setAlpha(1);
        }

        private void reload() {
            AstraStreaks.Streak streak = AstraStreaks.get(fragment.getCurrentAccount(), friend);
            setVisibility(streak == null ? GONE : VISIBLE);
            if (streak == null) {
                return;
            }
            Look look = look(fragment.getCurrentAccount(), friend);
            int days = streak.state == null ? 0 : streak.state.shown();
            if (days > look.best) {
                look.best = days;
                saveLook(fragment.getCurrentAccount(), friend, look);
            }
            update(days, mood(streak.state), look);
            String text = streak.state == null ? null : "🔥" + days;
            badge = text == null ? null : new StaticLayout(Emoji.replaceEmoji(text, number.getFontMetricsInt(), false), number, AndroidUtilities.dp(100), Layout.Alignment.ALIGN_NORMAL, 1, 0, false);
            badgeWidth = badge == null ? 0 : badge.getLineWidth(0);
            setContentDescription(AstraStrings.t("Серийчик", "Streak Buddy") + (text == null ? "" : ", 🔥 " + days));
            if (!appeared) {
                appeared = true;
                if (!AstraLook.reducesMotion()) {
                    setScaleX(0.2f);
                    setScaleY(0.2f);
                    setAlpha(0);
                    AndroidUtilities.runOnUIThread(appear, 150);
                }
            }
        }

        private void place() {
            ViewGroup parent = (ViewGroup) getParent();
            if (parent == null || parent.getWidth() == 0 || getWidth() == 0 || dragging || flyX.isRunning() || flyY.isRunning()) {
                return;
            }
            float x = prefs().getFloat("x", 1f);
            float y = prefs().getFloat("y", 0.62f);
            setTranslationX(clampX(parent, x * (parent.getWidth() - getWidth())) - getLeft());
            setTranslationY(clampY(parent, y * (parent.getHeight() - getHeight())) - getTop());
        }

        private float clampX(ViewGroup parent, float x) {
            return Math.max(AndroidUtilities.dp(6), Math.min(parent.getWidth() - getWidth() - AndroidUtilities.dp(6), x));
        }

        private float clampY(ViewGroup parent, float y) {
            return Math.max(AndroidUtilities.dp(90), Math.min(parent.getHeight() - getHeight() - AndroidUtilities.dp(60), y));
        }

        @Override
        protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
            super.onLayout(changed, left, top, right, bottom);
            place();
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            ViewGroup parent = (ViewGroup) getParent();
            if (parent == null) {
                return false;
            }
            if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
                if (velocity != null) {
                    velocity.recycle();
                }
                velocity = VelocityTracker.obtain();
            }
            if (velocity != null) {
                MotionEvent raw = MotionEvent.obtain(event); // the view moves with the finger
                raw.setLocation(event.getRawX(), event.getRawY());
                velocity.addMovement(raw);
                raw.recycle();
            }
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    flyX.cancel();
                    flyY.cancel();
                    downX = event.getRawX();
                    downY = event.getRawY();
                    startX = getX();
                    startY = getY();
                    parent.requestDisallowInterceptTouchEvent(true);
                    return true;
                case MotionEvent.ACTION_MOVE:
                    float dx = event.getRawX() - downX;
                    float dy = event.getRawY() - downY;
                    if (!dragging && Math.hypot(dx, dy) > ViewConfiguration.get(getContext()).getScaledTouchSlop()) {
                        dragging = true;
                        grow(1.12f);
                    }
                    if (dragging) {
                        setX(clampX(parent, startX + dx));
                        setY(clampY(parent, startY + dy));
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    if (dragging) {
                        drop(parent);
                    } else if (event.getActionMasked() == MotionEvent.ACTION_UP) {
                        performClick();
                    }
                    return true;
            }
            return super.onTouchEvent(event);
        }

        @Override
        public boolean performClick() {
            super.performClick();
            hop();
            AstraUI.haptic(this);
            fragment.presentFragment(new AstraStreakActivity.Pet(friend));
            return true;
        }
    }
}
