package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.SweepGradient;
import android.graphics.drawable.Drawable;

/** How a choice of AstraGram Plus looks, beside its name in a menu. */
class AstraPlusSample extends Drawable {
    private static final int SIZE = 26;
    private final int[] colors;
    private final boolean isRing;
    private final Bitmap picture;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);

    private AstraPlusSample(int[] colors, boolean isRing, Bitmap picture) {
        this.colors = colors;
        this.isRing = isRing;
        this.picture = picture;
    }

    /** A circle in these colours, from corner to corner. */
    static AstraPlusSample circle(int... colors) {
        return new AstraPlusSample(opaque(colors, colors.length == 1), false, null);
    }

    static AstraPlusSample ring(int[] colors) {
        return new AstraPlusSample(opaque(colors, true), true, null);
    }

    static AstraPlusSample effect(int effect) {
        return new AstraPlusSample(null, false, AstraParticles.sample(effect));
    }

    private static int[] opaque(int[] colors, boolean closes) {
        int[] result = java.util.Arrays.copyOf(colors, colors.length + (closes ? 1 : 0));
        if (closes) {
            result[colors.length] = colors[0];
        }
        for (int i = 0; i < result.length; i++) {
            result[i] |= 0xff000000;
        }
        return result;
    }

    @Override
    public void draw(Canvas canvas) {
        float cx = getBounds().exactCenterX(), cy = getBounds().exactCenterY(), radius = dpf2(SIZE) / 2;
        if (picture != null) {
            canvas.drawBitmap(picture, null, new RectF(cx - radius, cy - radius, cx + radius, cy + radius), paint);
        } else if (isRing) {
            paint.setShader(new SweepGradient(cx, cy, colors, null));
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(dpf2(4));
            canvas.drawCircle(cx, cy, radius - dpf2(2), paint);
        } else {
            paint.setShader(new LinearGradient(cx - radius, cy - radius, cx + radius, cy + radius, colors, null, Shader.TileMode.CLAMP));
            canvas.drawCircle(cx, cy, radius, paint);
        }
    }

    @Override
    public int getIntrinsicWidth() {
        return dp(SIZE);
    }

    @Override
    public int getIntrinsicHeight() {
        return dp(SIZE);
    }

    @Override
    public void setAlpha(int alpha) {
        paint.setAlpha(alpha);
    }

    @Override
    public void setColorFilter(ColorFilter filter) {
        paint.setColorFilter(filter);
    }

    @Override
    public int getOpacity() {
        return PixelFormat.TRANSLUCENT;
    }
}
