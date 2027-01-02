package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.Utilities;

/** The masks on the face in a round video: their names in the order RoundVideoFaceMask counts them, the button's icon
 *  and the bar they are chosen in. */
public final class AstraRoundMasks {

    private AstraRoundMasks() {}

    private static String[] names() {
        return new String[]{
                AstraStrings.t("Нет", "None"),
                AstraStrings.t("Макияж", "Makeup"),
                AstraStrings.t("Скрыть", "Hide"),
                AstraStrings.t("Размыть", "Blur"),
                AstraStrings.t("Мем", "Meme")
        };
    }

    public static String title() {
        return AstraStrings.t("Маска на лицо", "Face mask");
    }

    public static int last() {
        final int mask = MessagesController.getGlobalMainSettings().getInt("vm_last_mask", 0);
        return mask < 0 || mask >= names().length ? 0 : mask;
    }

    private static void remember(int mask) {
        MessagesController.getGlobalMainSettings().edit().putInt("vm_last_mask", mask).apply();
    }

    /** A face; blue while a mask is on. */
    public static final class Icon extends Drawable {
        private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG), fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF mouth = new RectF();
        private final int plain;

        public Icon(boolean dark) {
            plain = dark ? 0xFFD0D0D0 : 0xFF404040;
            line.setStyle(Paint.Style.STROKE);
            line.setStrokeCap(Paint.Cap.ROUND);
            setOn(false);
        }

        public void setOn(boolean on) {
            line.setColor(on ? 0xFF2C9BF0 : plain);
            fill.setColor(line.getColor());
            invalidateSelf();
        }

        @Override
        public void draw(Canvas canvas) {
            final float x = getBounds().exactCenterX(), y = getBounds().exactCenterY();
            line.setStrokeWidth(dpf2(1.8f));
            canvas.drawCircle(x, y, dpf2(9.6f), line);
            canvas.drawCircle(x - dpf2(3.4f), y - dpf2(2.2f), dpf2(1.4f), fill);
            canvas.drawCircle(x + dpf2(3.4f), y - dpf2(2.2f), dpf2(1.4f), fill);
            mouth.set(x - dpf2(4.6f), y - dpf2(4.2f), x + dpf2(4.6f), y + dpf2(5f));
            canvas.drawArc(mouth, 30, 120, false, line);
        }

        @Override public void setAlpha(int alpha) { line.setAlpha(alpha); fill.setAlpha(alpha); }
        @Override public void setColorFilter(ColorFilter filter) { line.setColorFilter(filter); fill.setColorFilter(filter); }
        @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
        @Override public int getIntrinsicWidth() { return dp(24); }
        @Override public int getIntrinsicHeight() { return dp(24); }
    }

    public static final class Bar extends LinearLayout {
        private static final long OPEN_MS = 7000;
        private final TextView[] items;
        private final Utilities.Callback<Integer> chosen;
        private final Runnable close = () -> setOpen(false);
        private boolean open;
        private int selected;

        public Bar(Context context, Utilities.Callback<Integer> chosen) {
            super(context);
            this.chosen = chosen;
            setOrientation(HORIZONTAL);
            setPadding(dp(4), dp(4), dp(4), dp(4));
            final GradientDrawable back = new GradientDrawable();
            back.setColor(0xE6202124);
            back.setCornerRadius(dp(20));
            setBackground(back);
            // the play-once button stands on the right at the same height
            final boolean narrow = Math.min(AndroidUtilities.displaySize.x, AndroidUtilities.displaySize.y) < dp(385);
            final String[] names = names();
            items = new TextView[names.length];
            for (int i = 0; i < names.length; i++) {
                final int mask = i;
                final TextView item = items[i] = new TextView(context);
                item.setText(names[i]);
                item.setSingleLine();
                item.setGravity(Gravity.CENTER);
                item.setTypeface(AndroidUtilities.bold());
                item.setTextSize(TypedValue.COMPLEX_UNIT_DIP, narrow ? 12 : 13);
                item.setPadding(dp(narrow ? 7 : 9), 0, dp(narrow ? 7 : 9), 0);
                item.setOnClickListener(v -> {
                    v.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
                    setSelected(mask);
                    remember(mask);
                    this.chosen.run(mask);
                    stayOpen();
                });
                addView(item, new LayoutParams(LayoutParams.WRAP_CONTENT, dp(32)));
            }
            setVisibility(GONE);
        }

        public void setSelected(int mask) {
            selected = mask;
            for (int i = 0; i < items.length; i++) {
                final GradientDrawable back = new GradientDrawable();
                back.setCornerRadius(dp(16));
                back.setColor(i == mask ? 0xFF2C9BF0 : 0);
                items[i].setBackground(back);
                items[i].setTextColor(i == mask ? 0xFFFFFFFF : 0xFFD6D6D6);
                items[i].setSelected(i == mask);
            }
        }

        public int selected() {
            return selected;
        }

        public boolean isOpen() {
            return open;
        }

        private void stayOpen() {
            removeCallbacks(close);
            postDelayed(close, OPEN_MS);
        }

        public void setOpen(boolean open) {
            removeCallbacks(close);
            if (open) postDelayed(close, OPEN_MS);
            if (this.open == open) return;
            this.open = open;
            animate().cancel();
            if (open) {
                if (getVisibility() != VISIBLE) {
                    setAlpha(0f);
                    setScaleX(0.9f);
                    setScaleY(0.9f);
                }
                setVisibility(VISIBLE);
                animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(200).withEndAction(null).start();
            } else {
                animate().alpha(0f).scaleX(0.9f).scaleY(0.9f).setDuration(150).withEndAction(() -> setVisibility(GONE)).start();
            }
        }

        @Override
        protected void onDetachedFromWindow() {
            super.onDetachedFromWindow();
            removeCallbacks(close);
        }
    }
}
