package org.astragram;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.graphics.drawable.Drawable;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.ReplacementSpan;

import androidx.core.graphics.PathParser;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.Theme;

/** The sign a person put beside their name themselves, in the shape of Telegram's badge: blue on the own name, violet on other people's. */
class AstraCheckBadge extends ReplacementSpan {
    private static final int OTHERS = 0xff8e5cf7;
    /** In a square of 24, in the order of {@link AstraOwn#CHECK_STYLES}. */
    private static final String[] SHAPES = {
        "M9,16.2L4.8,12l-1.9,1.9L9,20 21.1,7.9l-1.9,-1.9z",
        "M12,17.27L18.18,21l-1.64,-7.03L22,9.24l-7.19,-0.61L12,2 9.19,8.63 2,9.24l5.46,4.73L5.82,21z",
        "M3,7l4.5,4L12,4l4.5,7L21,7l-2,12H5z",
        "M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z",
        "M7,2v11h3v9l7,-12h-4l4,-8z",
        "M13.5,0.67s0.74,2.65 0.74,4.8c0,2.06 -1.35,3.73 -3.41,3.73 -2.07,0 -3.63,-1.67 -3.63,-3.73l0.03,-0.36C5.21,7.51 4,10.62 4,14c0,4.42 3.58,8 8,8s8,-3.58 8,-8C20,8.61 17.41,3.8 13.5,0.67z",
        "M12,2L19,12 12,22 5,12z",
        "M12,3c-4.97,0 -9,4.03 -9,9s4.03,9 9,9 9,-4.03 9,-9c0,-0.46 -0.04,-0.92 -0.1,-1.36 -0.98,1.37 -2.58,2.26 -4.4,2.26 -2.98,0 -5.4,-2.42 -5.4,-5.4 0,-1.81 0.89,-3.42 2.26,-4.4C12.92,3.04 12.46,3 12,3z",
        "M12,3v10.55c-0.59,-0.34 -1.27,-0.55 -2,-0.55 -2.21,0 -4,1.79 -4,4s1.79,4 4,4 4,-1.79 4,-4V7h4V3h-6z"
    };
    private static final Path[] paths = new Path[SHAPES.length];
    private static Drawable shape;

    private final int style;
    private final boolean own;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    private AstraCheckBadge(int style, boolean own) {
        this.style = style;
        this.own = own;
    }

    static void append(SpannableStringBuilder text, int account, long userId, int style) {
        text.append(" \u2713");
        text.setSpan(new AstraCheckBadge(style, userId == AstraOwn.user(account)), text.length() - 1, text.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        text.append(AstraOwn.mark(account, userId));
    }

    @Override
    public int getSize(Paint paint, CharSequence text, int start, int end, Paint.FontMetricsInt metrics) {
        return Math.round(paint.getTextSize() * 1.05f);
    }

    @Override
    public void draw(Canvas canvas, CharSequence text, int start, int end, float x, int top, int y, int bottom, Paint textPaint) {
        float size = textPaint.getTextSize() * 1.05f;
        float center = y - textPaint.getTextSize() * 0.36f;
        if (shape == null) {
            shape = ApplicationLoader.applicationContext.getResources().getDrawable(R.drawable.verified_area).mutate();
        }
        if (paths[style] == null) {
            paths[style] = PathParser.createPathFromPathData(SHAPES[style]);
        }
        shape.setColorFilter(new PorterDuffColorFilter(own ? Theme.getColor(Theme.key_chats_verifiedBackground) : OTHERS, PorterDuff.Mode.SRC_IN));
        shape.setAlpha(textPaint.getAlpha());
        shape.setBounds(Math.round(x), Math.round(center - size / 2), Math.round(x + size), Math.round(center + size / 2));
        shape.draw(canvas);
        paint.setColor(own ? Theme.getColor(Theme.key_chats_verifiedCheck) : 0xffffffff);
        paint.setAlpha(textPaint.getAlpha());
        float scale = size * 0.52f / 24;
        canvas.save();
        canvas.translate(x + size / 2 - 12 * scale, center - 12 * scale);
        canvas.scale(scale, scale);
        canvas.drawPath(paths[style], paint);
        canvas.restore();
    }
}
