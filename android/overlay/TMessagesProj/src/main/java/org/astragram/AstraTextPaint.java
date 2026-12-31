package org.astragram;

import android.graphics.Paint;
import android.text.TextPaint;

/** A paint for text that starts with the font of the chosen look; android/font.sh puts it in the place of TextPaint. */
public class AstraTextPaint extends TextPaint {
    public AstraTextPaint() {
        look();
    }

    public AstraTextPaint(int flags) {
        super(flags);
        look();
    }

    /** A copy keeps the font it is copied with. */
    public AstraTextPaint(Paint from) {
        super(from);
    }

    private void look() {
        if (AstraIOS.on()) {
            setTypeface(AstraIOS.regular());
        }
    }
}
