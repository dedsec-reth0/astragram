package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.LiteMode;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;
import java.util.Arrays;

/** Snow, petals, leaves and the rest over the messages of a chat, and the page that picks them. */
public class AstraEffects {
    private static final float[] DENSITY = {0.5f, 1, 1.9f};
    private static final String[] PRESETS = {"❄️", "🌸", "🍁", "💜", "⭐️", "✨", "🎃", "🎄", "🔥", "💸", "🦋", "🫧", "❤️‍🔥", "🍀", "👻", "🌙"};

    interface Inset {
        /** Where the particles come to rest, px from the bottom. */
        float get();
    }

    /** The layer of the particles. It takes no touches: `touched` tells it of them. */
    public static class Overlay extends View implements SensorEventListener {
        private final AstraParticles particles = new AstraParticles();
        private final Runnable reload = this::reload;
        private final Inset inset;
        private final boolean isPreview;
        private int shown = -1;
        private float shownWidth, shownHeight, gravityX, gravityY = 1;
        private long last;
        private boolean listening;

        Overlay(Context context, Inset inset, boolean isPreview) {
            super(context);
            this.inset = inset;
            this.isPreview = isPreview;
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        }

        private void reload() {
            shown = -1;
            invalidate();
            listen();
        }

        private boolean isOn() {
            return AstraConfig.screenEffect != AstraParticles.OFF && LiteMode.isEnabled(LiteMode.FLAG_PARTICLES) && !LiteMode.isPowerSaverApplied();
        }

        private void listen() {
            boolean needed = !isPreview && isAttachedToWindow() && getWindowVisibility() == VISIBLE && isOn();
            if (needed == listening) {
                return;
            }
            SensorManager manager = (SensorManager) getContext().getSystemService(Context.SENSOR_SERVICE);
            Sensor sensor = manager == null ? null : manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
            if (sensor == null) {
                return;
            }
            listening = needed;
            if (needed) {
                manager.registerListener(this, sensor, 33_000);
            } else {
                manager.unregisterListener(this);
            }
        }

        @Override
        protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            AstraConfig.addListener(reload);
            reload();
        }

        @Override
        protected void onDetachedFromWindow() {
            super.onDetachedFromWindow();
            AstraConfig.removeListener(reload);
            // Android still calls the view attached and visible here, so listen() would keep the sensor on for good.
            if (listening) {
                listening = false;
                ((SensorManager) getContext().getSystemService(Context.SENSOR_SERVICE)).unregisterListener(this);
            }
        }

        @Override
        protected void onWindowVisibilityChanged(int visibility) {
            super.onWindowVisibilityChanged(visibility);
            last = 0;
            listen();
            invalidate();
        }

        @Override
        public void onSensorChanged(SensorEvent event) {
            // What stands still is gravity, the rest is the hand.
            float x = -event.values[0] / SensorManager.GRAVITY_EARTH, y = event.values[1] / SensorManager.GRAVITY_EARTH;
            gravityX += (x - gravityX) * 0.1f;
            gravityY += (y - gravityY) * 0.1f;
            particles.tilt(gravityX, gravityY);
            particles.shake(x - gravityX, y - gravityY);
        }

        @Override
        public void onAccuracyChanged(Sensor sensor, int accuracy) {
        }

        /** A tap at `x`, `y` of the window. */
        public void touched(MotionEvent event) {
            if (event.getActionMasked() == MotionEvent.ACTION_DOWN && isOn()) {
                particles.push(event.getX() / dpf2(1), event.getY() / dpf2(1));
            }
        }

        @Override
        protected void onDraw(Canvas canvas) {
            if (!isOn()) {
                return;
            }
            float density = dpf2(1), width = getWidth() / density, height = getHeight() / density;
            int effect = AstraConfig.screenEffect;
            if (shown != effect || shownWidth != width || Math.abs(shownHeight - height) > 1) {
                boolean isNew = shown != effect || shownWidth != width || Math.abs(shownHeight - height) > 400;
                shown = effect;
                shownWidth = width;
                shownHeight = height;
                if (isNew) {
                    float amount = DENSITY[Math.max(0, Math.min(2, AstraConfig.screenEffectIntensity))];
                    particles.configure(effect, amount * (isPreview ? 1.5f : 1), Math.max(30, Math.min(300, AstraConfig.screenEffectSize)) / 100f, width, height, !Theme.isCurrentThemeDark());
                }
            }
            particles.groundInset = inset == null ? 0 : inset.get() / density;
            long now = SystemClock.elapsedRealtime();
            particles.step(last == 0 ? 0.016f : Math.min(0.05f, (now - last) / 1000f));
            last = now;
            particles.draw(canvas, 1);
            if (!particles.isEmpty()) {
                postInvalidateOnAnimation();
            }
        }
    }

    /** Puts the layer right over a chat's messages. */
    public static Overlay attach(ViewGroup chat, View messages) {
        Overlay overlay = new Overlay(chat.getContext(), messages::getPaddingBottom, false);
        chat.addView(overlay, chat.indexOfChild(messages) + 1, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        return overlay;
    }

    // The page.

    private static FrameLayout preview(Context context) {
        FrameLayout layout = new FrameLayout(context) {
            private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final android.text.TextPaint text = new android.text.TextPaint(Paint.ANTI_ALIAS_FLAG);

            private void bubble(Canvas canvas, String line, boolean out, float top) {
                text.setTextSize(dp(15));
                text.setColor(Theme.getColor(out ? Theme.key_chat_messageTextOut : Theme.key_chat_messageTextIn));
                paint.setColor(Theme.getColor(out ? Theme.key_chat_outBubble : Theme.key_chat_inBubble));
                float width = text.measureText(line) + dp(28), left = out ? getWidth() - width - dp(14) : dp(14);
                canvas.drawRoundRect(left, top, left + width, top + dp(38), dp(17), dp(17), paint);
                canvas.drawText(line, left + dp(14), top + dp(24), text);
            }

            @Override
            protected void onDraw(Canvas canvas) {
                canvas.drawColor(Theme.isCurrentThemeDark() ? 0xff101823 : 0xffcfdde9);
                bubble(canvas, AstraStrings.t("Смотри, как красиво ✨", "Look how pretty ✨"), false, dp(34));
                bubble(canvas, AstraStrings.t("Это мой эффект!", "That's my effect!"), true, dp(92));
            }
        };
        layout.setWillNotDraw(false);
        Overlay overlay = new Overlay(context, null, true);
        layout.addView(overlay, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, dp(190)));
        layout.setOnTouchListener((v, event) -> {
            overlay.touched(event);
            return false;
        });
        layout.setMinimumHeight(dp(190));
        return layout;
    }

    static String valueTitle() {
        return AstraParticles.title(AstraConfig.screenEffect);
    }

    static class Picker extends AstraPage {
        private FrameLayout preview;

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.screenEffects();
        }

        private void slider(int id, String title, int min, int value, int max, String unit, String setting) {
            header(title);
            UItem item = UItem.asIntSlideView(0, min, Math.max(min, Math.min(max, value)), max, shown -> shown + unit, next -> AstraConfig.set(setting, next));
            item.id = id;
            items.add(item);
        }

        @Override
        protected void rows() {
            if (preview == null) {
                preview = preview(getContext());
                preview.setOutlineProvider(new android.view.ViewOutlineProvider() {
                    @Override
                    public void getOutline(View view, android.graphics.Outline outline) {
                        outline.setRoundRect(0, 0, view.getWidth(), view.getHeight(), dp(16));
                    }
                });
                preview.setClipToOutline(true);
            }
            items.add(UItem.asCustom(1, preview));
            footer(AstraStrings.t("Падают в чатах, поверх сообщений, и не мешают нажатиям. Наклоните или встряхните телефон, нажмите на экран: они это чувствуют. В режиме энергосбережения отключаются сами.", "They drift over the messages in chats and never get in the way of taps. Tilt or shake the phone, tap the screen: they feel it. Power saving pauses them."));
            int effect = AstraConfig.screenEffect;
            String[] names = new String[AstraParticles.CUSTOM + 1];
            for (int i = 0; i < names.length; i++) {
                names[i] = AstraParticles.title(i);
            }
            button(AstraStrings.t("Эффект", "Effect"), names[Math.max(0, Math.min(names.length - 1, effect))], () -> AstraUI.choose(getParentActivity(), AstraStrings.screenEffects(), names, effect, index -> AstraConfig.set("screenEffect", index)));
            footer(null);
            if (effect == AstraParticles.OFF) {
                return;
            }
            header(AstraStrings.t("Сколько", "Amount"));
            items.add(UItem.asSlideView(new String[]{AstraStrings.t("Тихо", "Light"), AstraStrings.t("Средне", "Medium"), AstraStrings.t("Много", "Heavy")}, Math.max(0, Math.min(2, AstraConfig.screenEffectIntensity)), index -> AstraConfig.set("screenEffectIntensity", index)));
            footer(null);
            slider(2, AstraStrings.t("Размер", "Size"), 30, AstraConfig.screenEffectSize, 300, " %", "screenEffectSize");
            footer(null);
            if (effect != AstraParticles.CUSTOM) {
                return;
            }
            header(AstraStrings.t("Свой эффект", "Custom Effect"));
            button(AstraStrings.t("Что падает (до 3 эмодзи или символов)", "What falls (up to 3 emoji or characters)"), AstraConfig.customEffectSymbols, () -> AstraUI.input(getParentActivity(), AstraStrings.t("Что падает", "What Falls"), AstraStrings.t("До 3 эмодзи или символов", "Up to 3 emoji or characters"), "❄️", AstraConfig.customEffectSymbols, this::setSymbols));
            button(AstraStrings.t("Готовые", "Presets"), () -> AstraUI.choose(getParentActivity(), AstraStrings.t("Готовые", "Presets"), PRESETS, Arrays.asList(PRESETS).indexOf(AstraConfig.customEffectSymbols), index -> setSymbols(PRESETS[index])));
            flag(AstraStrings.t("Летят вверх", "Float Up"), "customEffectRise");
            flag(AstraStrings.t("Вращаются", "Spin"), "customEffectSpin");
            footer(null);
            slider(3, AstraStrings.t("Размер символов", "Size of the Symbols"), 30, AstraConfig.customEffectSize, 300, " %", "customEffectSize");
            slider(4, AstraStrings.t("Скорость", "Speed"), 20, AstraConfig.customEffectSpeed, 300, " %", "customEffectSpeed");
            slider(5, AstraStrings.t("Ветер ← →", "Wind ← →"), -100, AstraConfig.customEffectWind, 100, "", "customEffectWind");
            footer(null);
        }

        private void setSymbols(String text) {
            ArrayList<String> symbols = AstraParticles.symbols(text);
            if (!symbols.isEmpty()) {
                AstraConfig.set("customEffectSymbols", android.text.TextUtils.join("", symbols.subList(0, Math.min(3, symbols.size()))));
            }
        }
    }
}
