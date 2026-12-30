package org.astragram;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;
import android.text.TextPaint;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;

/** The app's name as a white wordmark to be tinted: in the chat list's title, where the user may have a name of their own. */
public class AstraLogoDrawable extends Drawable {
    private final TextPaint paint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final String text;
    private final int width;
    private final int height;

    public static AstraLogoDrawable title() {
        String title = AstraConfig.chatListTitle.trim();
        return new AstraLogoDrawable(title.isEmpty() ? "AstraGram" : title, 20, 20.4f, 220);
    }

    public AstraLogoDrawable(String text, float size, float height, int maxWidth) {
        paint.setColor(0xffffffff);
        paint.setTypeface(AndroidUtilities.bold());
        paint.setTextSize(AndroidUtilities.dp(size));
        this.text = TextUtils.ellipsize(text, paint, AndroidUtilities.dp(maxWidth), TextUtils.TruncateAt.END).toString();
        this.width = (int) Math.ceil(paint.measureText(this.text));
        this.height = AndroidUtilities.dp(height);
    }

    @Override
    public void draw(Canvas canvas) {
        Rect bounds = getBounds();
        canvas.drawText(text, bounds.left, bounds.centerY() - (paint.ascent() + paint.descent()) / 2f, paint);
    }

    @Override
    public int getIntrinsicWidth() {
        return width;
    }

    @Override
    public int getIntrinsicHeight() {
        return height;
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
