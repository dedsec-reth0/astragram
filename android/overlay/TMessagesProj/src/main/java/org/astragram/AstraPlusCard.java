package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.content.Context;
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
import android.text.TextUtils;
import android.view.View;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ImageReceiver;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.AvatarDrawable;

/** The example of a profile dressed in Plus, on the screen of Plus. */
class AstraPlusCard extends View {
    private static final int AVATAR = 96, HEIGHT = 212;
    private final int account;
    private final ImageReceiver avatar = new ImageReceiver(this);
    private final AstraPlusScene scene = new AstraPlusScene(this);
    private final AstraPlusArt.Frame ring = new AstraPlusArt.Frame();
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final TextPaint text = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final Path clip = new Path();
    private final RectF rect = new RectF();
    private JSONObject look = new JSONObject();
    private int[] colors;
    private String entrance;
    private long entranceStart;

    AstraPlusCard(Context context, int account) {
        super(context);
        this.account = account;
        TLRPC.User user = UserConfig.getInstance(account).getCurrentUser();
        AvatarDrawable placeholder = new AvatarDrawable(user);
        avatar.setForUserOrChat(user, placeholder);
        avatar.setRoundRadius(dp(AVATAR));
    }

    void set(JSONObject look) {
        this.look = look;
        colors = AstraPlusArt.background(look);
        scene.set(look, !isOnDark());
        String next = AstraPlusArt.string(look.optJSONObject("layout"), "entrance");
        if (!TextUtils.equals(entrance, next)) {
            entrance = next;
            entranceStart = SystemClock.elapsedRealtime();
        }
        setContentDescription(AstraStrings.t("Пример профиля с Plus", "An example of a profile with Plus"));
        invalidate();
    }

    private boolean isOnDark() {
        return colors != null || Theme.isCurrentThemeDark();
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        avatar.onAttachedToWindow();
        scene.attach();
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        avatar.onDetachedFromWindow();
        scene.detach();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), dp(HEIGHT));
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float width = getWidth(), density = dpf2(1), w = width / density;
        boolean isStill = AstraPlusArt.isStill();
        clip.rewind();
        rect.set(0, 0, width, getHeight());
        clip.addRoundRect(rect, dp(16), dp(16), Path.Direction.CW);
        canvas.save();
        canvas.clipPath(clip);
        if (colors != null) {
            paint.setShader(new RadialGradient(width / 2, dp(72), Math.max(1, width * 0.6f), colors, null, Shader.TileMode.CLAMP));
        } else {
            paint.setShader(null);
            paint.setColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        }
        canvas.drawRect(rect, paint);
        paint.setShader(null);
        scene.draw(canvas, width, getHeight(), 1, true);

        JSONObject layout = look.optJSONObject("layout");
        String font = AstraPlusArt.string(layout, "font"), gifts = AstraPlusArt.string(layout, "gifts");
        TLRPC.User user = UserConfig.getInstance(account).getCurrentUser();
        text.setTypeface(AstraPlusArt.font(font));
        text.setTextScaleX(AstraPlusArt.fontWidth(font));
        text.setTextSize(dpf2(24) * AstraPlusArt.fontSize(font));
        text.setColor(isOnDark() ? 0xffffffff : Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
        String plain = user == null ? "AstraGram" : UserObject.getUserName(user);
        CharSequence name = AstraLooks.dressed(plain, look);
        float over = Layout.getDesiredWidth(name, text) - (width - dp(32));
        if (over > 0) {
            plain = TextUtils.ellipsize(plain, text, Math.max(0, text.measureText(plain) - over), TextUtils.TruncateAt.END).toString();
            name = AstraLooks.dressed(plain, look);
        }
        float nameWidth = Layout.getDesiredWidth(name, text) / density, avatarY = 24 + AVATAR / 2f;
        AstraPlusArt.Places places = AstraPlusArt.Places.of(layout, w, nameWidth, !"none".equals(gifts));
        float cx = places == null ? w / 2 : places.avatarX, cy = avatarY + (places == null ? 0 : places.avatarY), scale = places == null ? 1 : places.nameScale;

        if (places == null || !places.isAvatarHidden) {
            avatar.setImageCoords((cx - AVATAR / 2f) * density, (cy - AVATAR / 2f) * density, AVATAR * density, AVATAR * density);
            avatar.draw(canvas);
            String frame = AstraPlusArt.string(look, "frame");
            if (frame != null) {
                ring.draw(canvas, frame, cx * density, cy * density, AVATAR / 2f * density, 1);
                if (!isStill) {
                    postInvalidateOnAnimation();
                }
            }
        }

        // The gifts are only shown where they would stand.
        if (layout != null && layout.length() > 0) {
            for (int i = 0; i < 4; i++) {
                float[] place = AstraPlusArt.gift(gifts, places, i, 4, w);
                float x, y, radius;
                if (place == null) {
                    double angle = 2 * Math.PI * (i / 4.0 + (isStill ? 0 : SystemClock.elapsedRealtime() % 26000 / 26000.0));
                    x = cx + (float) Math.cos(angle) * 84;
                    y = cy + 4 + (float) Math.sin(angle) * 32;
                    radius = 14 + 4 * (float) Math.sin(angle);
                    if (Math.sin(angle) < 0 && Math.hypot(x - cx, y - cy) < 48 && (places == null || !places.isAvatarHidden)) {
                        continue;
                    }
                    if (!isStill) {
                        postInvalidateOnAnimation();
                    }
                } else {
                    x = place[0];
                    y = avatarY + place[1];
                    radius = place[2];
                }
                if (radius <= 0) {
                    continue;
                }
                paint.setColor(isOnDark() ? 0x2effffff : 0x12000000);
                canvas.drawCircle(x * density, y * density, radius * density, paint);
                text.setTypeface(null);
                text.setTextScaleX(1);
                text.setTextSize(radius * 1.1f * density);
                text.setTextAlign(Paint.Align.CENTER);
                canvas.drawText("🎁", x * density, (y + radius * 0.4f) * density, text);
                text.setTextAlign(Paint.Align.LEFT);
            }
        }

        text.setTypeface(AstraPlusArt.font(font));
        text.setTextScaleX(AstraPlusArt.fontWidth(font));
        text.setTextSize(dpf2(24) * scale * AstraPlusArt.fontSize(font));
        name = AstraLooks.dressed(plain, look);
        float shownWidth = Layout.getDesiredWidth(name, text);
        StaticLayout line = new StaticLayout(name, text, (int) Math.ceil(shownWidth) + dp(2), Layout.Alignment.ALIGN_NORMAL, 1, 0, false);
        float nameY = places == null ? avatarY + AVATAR / 2f + 31 : avatarY + places.nameY;
        float nameX = (places == null ? w / 2 : places.centerX(shownWidth / density)) * density - shownWidth / 2;
        canvas.save();
        canvas.translate(nameX, nameY * density - line.getHeight() / 2f);
        long passed = SystemClock.elapsedRealtime() - entranceStart;
        if (entranceStart != 0 && AstraPlusArt.entrance(canvas, entrance, passed, shownWidth, line.getHeight(), name, text.getColor(), () -> line.draw(canvas))) {
            postInvalidateOnAnimation();
        } else {
            line.draw(canvas);
        }
        canvas.restore();

        text.setTypeface(null);
        text.setTextScaleX(1);
        text.setTextSize(dp(16));
        text.setShader(null);
        text.setColor(colors != null ? 0xbfffffff : Theme.getColor(Theme.key_windowBackgroundWhiteGrayText));
        String number = look.optLong("number") > 0 ? "№" + look.optLong("number") : "AstraGram Plus";
        float numberWidth = text.measureText(number) / density;
        float numberX = places == null ? w / 2 : places.centerX(numberWidth);
        canvas.drawText(number, (numberX - numberWidth / 2) * density, ((places == null ? nameY + 28 : avatarY + places.textY) + 5) * density, text);
        canvas.restore();
    }
}
