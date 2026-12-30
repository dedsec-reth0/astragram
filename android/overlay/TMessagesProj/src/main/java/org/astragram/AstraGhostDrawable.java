package org.astragram;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;

import org.telegram.messenger.AndroidUtilities;

/** A ghost for the chat list's header: filled while ghost mode is on, an outline while it is off. */
public class AstraGhostDrawable extends Drawable {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path body = new Path();
    private final Path eyes = new Path();

    public AstraGhostDrawable() {
        paint.setColor(0xffffffff);
        paint.setStrokeWidth(1.7f);
        paint.setStrokeJoin(Paint.Join.ROUND);
        body.moveTo(5, 21.5f);
        body.lineTo(5, 12);
        body.arcTo(new RectF(5, 4, 21, 20), 180, 180, false);
        body.lineTo(21, 21.5f);
        body.quadTo(18.33f, 17.5f, 15.67f, 21.5f);
        body.quadTo(13, 17.5f, 10.33f, 21.5f);
        body.quadTo(7.67f, 17.5f, 5, 21.5f);
        body.close();
        eyes.addOval(new RectF(8.6f, 10, 11.4f, 13.8f), Path.Direction.CW);
        eyes.addOval(new RectF(14.6f, 10, 17.4f, 13.8f), Path.Direction.CW);
    }

    @Override
    public void draw(Canvas canvas) {
        canvas.save();
        canvas.translate(getBounds().left, getBounds().top);
        canvas.scale(getBounds().width() / 26f, getBounds().height() / 26f);
        paint.setStyle(Paint.Style.FILL);
        if (AstraConfig.isGhostModeFullyEnabled()) {
            Path filled = new Path(body);
            filled.addPath(eyes);
            filled.setFillType(Path.FillType.EVEN_ODD);
            canvas.drawPath(filled, paint);
        } else {
            canvas.drawPath(eyes, paint);
            paint.setStyle(Paint.Style.STROKE);
            canvas.drawPath(body, paint);
        }
        canvas.restore();
    }

    @Override
    public int getIntrinsicWidth() {
        return AndroidUtilities.dp(26);
    }

    @Override
    public int getIntrinsicHeight() {
        return AndroidUtilities.dp(26);
    }

    @Override
    public void setAlpha(int alpha) {
        paint.setAlpha(alpha);
        invalidateSelf();
    }

    @Override
    public void setColorFilter(ColorFilter filter) {
        paint.setColorFilter(filter);
        invalidateSelf();
    }

    @Override
    public int getOpacity() {
        return PixelFormat.TRANSLUCENT;
    }
}
