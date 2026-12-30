package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.content.Context;
import android.graphics.Canvas;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.View;

import org.json.JSONObject;
import org.telegram.messenger.LocaleController;
import org.telegram.ui.ActionBar.SimpleTextView;
import org.telegram.messenger.AndroidUtilities;

/**
 * A profile's header dressed in AstraGram Plus. As a view it draws the background's photo or clip and the effect, under
 * the header; the screen asks it for the rest: the frame, the places of the avatar, the name and the gifts, the font.
 */
public class AstraPlusProfile extends View {
    private final int account;
    private final long user;
    private final AstraPlusScene scene = new AstraPlusScene(this);
    private final AstraPlusArt.Frame ring = new AstraPlusArt.Frame();
    private JSONObject look = new JSONObject(), layout;
    private String shown = "", font, entrance, gifts, frame;
    private long entranceStart;
    private boolean entranceDone;
    private float height, bottom, alpha;
    private AstraPlusArt.Places places;
    private float placesWidth, placesName;
    private boolean placesGifts;

    public AstraPlusProfile(Context context, int account, long user) {
        super(context);
        this.account = account;
        this.user = user;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
    }

    /** Reads the look again; true if it is a new one. */
    public boolean update(boolean onLight) {
        JSONObject own = AstraPlus.look(account, user);
        look = own == null ? new JSONObject() : own;
        layout = look.optJSONObject("layout");
        frame = AstraPlusArt.string(look, "frame");
        font = AstraPlusArt.string(layout, "font");
        gifts = AstraPlusArt.string(layout, "gifts");
        String next = AstraPlusArt.string(layout, "entrance");
        if (!TextUtils.equals(next, entrance)) {
            entrance = next;
            entranceDone = false;
            entranceStart = 0;
        }
        placesWidth = 0;
        scene.set(look, onLight);
        String text = look.toString();
        boolean changed = !shown.equals(text);
        shown = text;
        setVisibility(scene.isEmpty() ? GONE : VISIBLE);
        invalidate();
        return changed;
    }

    public boolean hasMedia() {
        return scene.hasMedia();
    }

    // The background.

    /** The header's full height and how much of it is there now (px), and how strongly the scene shows. */
    public void show(float height, float bottom, float alpha) {
        if (this.height != height || this.bottom != bottom || this.alpha != alpha) {
            this.height = height;
            this.bottom = bottom;
            this.alpha = alpha;
            invalidate();
        }
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        scene.attach();
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        scene.detach();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        if (bottom <= 0 || alpha <= 0) {
            return;
        }
        canvas.save();
        canvas.clipRect(0, 0, getWidth(), bottom);
        scene.draw(canvas, getWidth(), Math.max(height, bottom), alpha, true);
        canvas.restore();
    }

    // The name.

    public void dressName(SimpleTextView view, int size) {
        view.setTypeface(AstraPlusArt.font(font));
        view.getPaint().setTextScaleX(AstraPlusArt.fontWidth(font));
        view.setTextSizePx((int) (size * AstraPlusArt.fontSize(font)));
    }

    /** Draws the name as it comes when the profile is opened; false when it is there already. */
    public boolean drawEntrance(Canvas canvas, SimpleTextView name, Runnable draw) {
        if (entranceDone || entrance == null) {
            return false;
        }
        long now = SystemClock.elapsedRealtime();
        if (entranceStart == 0) {
            entranceStart = now;
        }
        if (!AstraPlusArt.entrance(canvas, entrance, now - entranceStart, name.getTextWidth(), name.getHeight(), name.getText(), name.getPaint().getColor(), draw)) {
            entranceDone = true;
            return false;
        }
        name.postInvalidateOnAnimation();
        return true;
    }

    // The frame.

    public boolean hasFrame() {
        return frame != null && !isAvatarHidden();
    }

    public void drawFrame(Canvas canvas, float cx, float cy, float radius, float alpha) {
        ring.draw(canvas, frame, cx, cy, radius, alpha);
    }

    // The places.

    public boolean hasPlaces() {
        String avatar = AstraPlusArt.string(layout, "avatar");
        return AstraPlusArt.index(AstraPlusArt.layoutValues("avatar"), avatar) > 0;
    }

    public boolean isAvatarHidden() {
        return "none".equals(AstraPlusArt.string(layout, "avatar"));
    }

    /** All in px: the header's width and the usual width of the name. */
    public void place(float width, float nameWidth, boolean hasGifts) {
        hasGifts &= !"none".equals(gifts);
        if (places == null && placesWidth == 0 || placesWidth != width || placesName != nameWidth || placesGifts != hasGifts) {
            placesWidth = width;
            placesName = nameWidth;
            placesGifts = hasGifts;
            float density = dpf2(1);
            places = AstraPlusArt.Places.of(layout, width / density, nameWidth / density, hasGifts);
        }
    }

    public float avatarShiftX() {
        return places == null || places.isAvatarHidden ? 0 : dpf2(places.avatarX) - placesWidth / 2;
    }

    public float avatarShiftY() {
        return places == null || places.isAvatarHidden ? 0 : dpf2(places.avatarY);
    }

    public float nameScale() {
        return places == null ? 1 : places.nameScale;
    }

    /** The middle of a line `width` wide. */
    public float centerX(float width) {
        return places == null ? placesWidth / 2 : dpf2(places.centerX(width / dpf2(1)));
    }

    /** The middle of the name and of the line under it, from the usual middle of the avatar. */
    public float nameY() {
        return places == null ? 0 : dpf2(places.nameY);
    }

    public float textY() {
        return places == null ? 0 : dpf2(places.textY);
    }

    /** The middle and the radius of a gift, the height from the usual middle of the avatar; null: it goes round the avatar. */
    public float[] gift(int index, int count, float width) {
        float[] place = AstraPlusArt.gift(gifts, places, index, count, width / dpf2(1));
        if (place != null) {
            for (int i = 0; i < 3; i++) {
                place[i] = dpf2(place[i]);
            }
        }
        return place;
    }
}
