package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.content.Context;
import android.graphics.Canvas;
import android.os.SystemClock;
import android.text.Layout;
import android.text.Spanned;
import android.text.TextUtils;
import android.view.MotionEvent;
import android.view.View;

import org.json.JSONObject;
import org.telegram.messenger.LocaleController;
import org.telegram.ui.ActionBar.BaseFragment;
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
        JSONObject own = AstraPlus.shownLook(account, user);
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

    /** The own header as it was last shown, px: its size, the avatar's middle and radius (0 without one). */
    static float shownWidth, shownHeight, shownX, shownY, shownRadius;

    public void keepPlace(View avatar) {
        if (user != AstraBot.userId(account) || !isOpened || alpha < 1 || bottom < height - dp(4) || getWidth() == 0 || avatar == null) {
            return;
        }
        float radius = avatar.getWidth() * avatar.getScaleX() / 2;
        // Not while the photo is opened over the whole header.
        if (radius * 3 < getWidth()) {
            shownWidth = getWidth();
            shownHeight = Math.max(height, bottom);
            shownX = avatar.getX() + radius;
            shownY = avatar.getY() + radius;
            shownRadius = isAvatarHidden() ? 0 : radius;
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

    private boolean isOpened, isWaiting;
    private long pulseStart, pulseNext;

    /** The screen has come: the name may come too. */
    public void opened() {
        isOpened = true;
        if (nameView != null) {
            nameView.invalidate();
        }
    }

    private SimpleTextView nameView;

    /** Draws the name as it comes when the profile is opened; false when it is there already. */
    public boolean drawEntrance(Canvas canvas, SimpleTextView name, Runnable draw) {
        nameView = name;
        pulse(name);
        if (entranceDone || entrance == null) {
            return false;
        }
        if (AstraPlusArt.isStill()) {
            entranceDone = true;
            return false;
        }
        long now = SystemClock.elapsedRealtime();
        if (entranceStart == 0) {
            if (!isOpened) {
                // Not under the slide of the screen, where nobody sees it. Should the screen not say that it has come, the name comes anyway.
                if (!isWaiting) {
                    isWaiting = true;
                    AndroidUtilities.runOnUIThread(this::opened, 1200);
                }
                return true;
            }
            entranceStart = now;
        }
        if (!AstraPlusArt.entrance(canvas, entrance, now - entranceStart, name.getTextWidth(), name.getHeight(), name.getText(), name.getPaint().getColor(), draw)) {
            entranceDone = true;
            return false;
        }
        name.postInvalidateOnAnimation();
        return true;
    }

    // The badge.

    private static AstraLooks.Badge badge(SimpleTextView name) {
        CharSequence text = name.getText();
        if (!(text instanceof Spanned)) {
            return null;
        }
        for (AstraLooks.Badge each : ((Spanned) text).getSpans(0, text.length(), AstraLooks.Badge.class)) {
            if (each.plus) {
                return each;
            }
        }
        return null;
    }

    /** The badge of Plus swells a little every four seconds. */
    private void pulse(SimpleTextView name) {
        AstraLooks.Badge badge = badge(name);
        if (badge == null) {
            return;
        }
        if (AstraPlusArt.isStill()) {
            badge.scale = 1;
            return;
        }
        long now = SystemClock.elapsedRealtime();
        if (pulseStart == 0) {
            pulseStart = now;
        }
        long passed = (now - pulseStart) % 4000;
        badge.scale = AstraLooks.Badge.pulse(passed);
        if (passed < 600) {
            name.postInvalidateOnAnimation();
        } else if (now >= pulseNext) {
            pulseNext = now + 4000 - passed;
            name.postInvalidateDelayed(4000 - passed);
        }
    }

    private boolean isBadgeDown;

    private boolean isOnBadge(SimpleTextView name, float x, float y) {
        Layout layout = name.getLayout();
        CharSequence text = layout == null ? null : layout.getText();
        // Another layout draws the name away from its view, where the touches do not come.
        if (!(text instanceof Spanned) || hasPlaces() || y < 0 || y > name.getHeight()) {
            return false;
        }
        for (AstraLooks.Badge each : ((Spanned) text).getSpans(0, text.length(), AstraLooks.Badge.class)) {
            if (each.plus) {
                float left = name.getLayoutX() + layout.getPrimaryHorizontal(((Spanned) text).getSpanStart(each));
                return x > left - dp(8) && x < left + name.getPaint().getTextSize() + dp(8);
            }
        }
        return false;
    }

    /** A tap on the badge opens Plus where it can be bought and says what it is elsewhere. */
    public boolean onNameTouch(BaseFragment fragment, SimpleTextView name, MotionEvent event) {
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_DOWN) {
            isBadgeDown = isOnBadge(name, event.getX(), event.getY());
            return isBadgeDown;
        } else if (!isBadgeDown) {
            return false;
        }
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            isBadgeDown = false;
            if (action == MotionEvent.ACTION_UP && isOnBadge(name, event.getX(), event.getY())) {
                if (AstraPlus.isOffered(account)) {
                    fragment.presentFragment(new AstraPlusPage());
                } else {
                    AstraUI.toast(fragment, AstraStrings.plusHas());
                }
            }
        }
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
