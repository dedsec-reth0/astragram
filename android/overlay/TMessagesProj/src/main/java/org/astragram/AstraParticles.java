package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;


import java.text.BreakIterator;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.HashMap;
import java.util.Random;

/**
 * Snow, petals, leaves, stars, hearts, fireflies or the user's own symbols: each particle is moved every frame by gravity,
 * air drag and a sway of its own. Gravity follows the phone's tilt, a shake throws everything about, a tap pushes the
 * particles away, and what falls comes to rest on the ground for a few seconds. Lengths here are in dp.
 */
class AstraParticles {
    static final int OFF = 0, AUTO = 1, SNOW = 2, SAKURA = 3, LEAVES = 4, STARS = 5, HEARTS = 6, FIREFLIES = 7, CUSTOM = 8;
    private static final int FALL = 0, RISE = 1, TWINKLE = 2, WANDER = 3;
    /** The server's names of the effects behind a profile, from SNOW on. */
    static final String[] NAMES = {"snow", "sakura", "leaves", "stars", "hearts", "fireflies"};

    static String title(int effect) {
        switch (effect) {
            case AUTO: return AstraStrings.t("По сезону", "By Season");
            case SNOW: return AstraStrings.t("Снег", "Snow");
            case SAKURA: return AstraStrings.t("Сакура", "Sakura");
            case LEAVES: return AstraStrings.t("Листопад", "Falling Leaves");
            case STARS: return AstraStrings.t("Звёзды", "Stars");
            case HEARTS: return AstraStrings.t("Сердечки", "Hearts");
            case FIREFLIES: return AstraStrings.t("Светлячки", "Fireflies");
            case CUSTOM: return AstraStrings.t("Своё", "Custom");
            default: return AstraStrings.t("Выключено", "Off");
        }
    }

    /** Snow in winter, sakura in spring, fireflies in summer, leaves in autumn. */
    static int resolved(int effect) {
        if (effect != AUTO) {
            return effect;
        }
        int month = Calendar.getInstance().get(Calendar.MONTH) + 1;
        return month >= 3 && month <= 5 ? SAKURA : month >= 6 && month <= 8 ? FIREFLIES : month >= 9 && month <= 11 ? LEAVES : SNOW;
    }

    static int byName(String name) {
        for (int i = 0; i < NAMES.length; i++) {
            if (NAMES[i].equals(name)) {
                return SNOW + i;
            }
        }
        return OFF;
    }

    // Pictures: white, tinted once per colour.

    private static final HashMap<String, Bitmap> pictures = new HashMap<>();
    private static final int CRYSTAL = 0, FLAKE = 1, PETAL = 2, LEAF = 3, SPARKLE = 4, HEART = 5, GLOW = 6;
    /** The width of each picture, dp. */
    private static final float[] WIDTHS = {40, 24, 26, 28, 22, 26, 30};

    private static Bitmap picture(int shape, int color) {
        String key = shape + ":" + color;
        Bitmap result = pictures.get(key);
        if (result == null) {
            int side = 96;
            result = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(result);
            canvas.scale(side, side);
            drawShape(canvas, shape, 0xff000000 | color);
            pictures.put(key, result);
        }
        return result;
    }

    /** One piece of an effect, for its row in a menu. */
    static Bitmap sample(int effect) {
        switch (effect) {
            case SAKURA: return picture(PETAL, 0xff9ebb);
            case LEAVES: return picture(LEAF, 0xe5622a);
            case STARS: return picture(SPARKLE, 0xf2b93b);
            case HEARTS: return picture(HEART, 0xff4f81);
            case FIREFLIES: return picture(GLOW, 0xe8b62e);
            default: return picture(CRYSTAL, 0x6cb4f5);
        }
    }

    private static void drawShape(Canvas canvas, int shape, int color) {
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setColor(color);
        Path path = new Path();
        switch (shape) {
            case FLAKE:
                paint.setShader(new RadialGradient(0.5f, 0.5f, 0.5f, new int[]{color, color & 0x8cffffff, color & 0xffffff}, new float[]{0, 0.45f, 1}, Shader.TileMode.CLAMP));
                canvas.drawCircle(0.5f, 0.5f, 0.5f, paint);
                return;
            case GLOW:
                paint.setShader(new RadialGradient(0.5f, 0.5f, 0.5f, new int[]{color, color & 0x59ffffff, color & 0xffffff}, new float[]{0, 0.18f, 1}, Shader.TileMode.CLAMP));
                canvas.drawCircle(0.5f, 0.5f, 0.5f, paint);
                return;
            case CRYSTAL:
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeCap(Paint.Cap.ROUND);
                for (int i = 0; i < 6; i++) {
                    double angle = i * Math.PI / 3;
                    float dx = (float) Math.cos(angle), dy = (float) Math.sin(angle), r = 0.45f;
                    paint.setStrokeWidth(0.055f);
                    canvas.drawLine(0.5f, 0.5f, 0.5f + dx * r, 0.5f + dy * r, paint);
                    paint.setStrokeWidth(0.04f);
                    for (float[] branch : new float[][]{{0.45f, 0.28f}, {0.72f, 0.2f}}) {
                        float x = 0.5f + dx * r * branch[0], y = 0.5f + dy * r * branch[0];
                        for (int side = -1; side <= 1; side += 2) {
                            double turn = angle + side * Math.PI / 4;
                            canvas.drawLine(x, y, x + (float) Math.cos(turn) * r * branch[1], y + (float) Math.sin(turn) * r * branch[1], paint);
                        }
                    }
                }
                return;
            case PETAL:
                canvas.translate(0.07f, 0);
                canvas.scale(0.87f, 1);
                path.moveTo(0.5f, 1);
                path.cubicTo(0.18f, 0.86f, 0, 0.6f, 0.04f, 0.34f);
                path.cubicTo(0.08f, 0.12f, 0.24f, 0, 0.38f, 0.02f);
                path.lineTo(0.5f, 0.16f);
                path.lineTo(0.62f, 0.02f);
                path.cubicTo(0.76f, 0, 0.92f, 0.12f, 0.96f, 0.34f);
                path.cubicTo(1, 0.6f, 0.82f, 0.86f, 0.5f, 1);
                break;
            case LEAF:
                path.moveTo(0.5f, 0.02f);
                path.cubicTo(0.82f, 0.12f, 1, 0.34f, 0.96f, 0.55f);
                path.cubicTo(0.9f, 0.76f, 0.68f, 0.88f, 0.5f, 0.9f);
                path.cubicTo(0.32f, 0.88f, 0.1f, 0.76f, 0.04f, 0.55f);
                path.cubicTo(0, 0.34f, 0.18f, 0.12f, 0.5f, 0.02f);
                break;
            case HEART:
                path.moveTo(0.5f, 0.96f);
                path.cubicTo(0.2f, 0.74f, 0.02f, 0.56f, 0.02f, 0.32f);
                path.cubicTo(0.02f, 0.02f, 0.4f, 0, 0.5f, 0.18f);
                path.cubicTo(0.6f, 0, 0.98f, 0.02f, 0.98f, 0.32f);
                path.cubicTo(0.98f, 0.56f, 0.8f, 0.74f, 0.5f, 0.96f);
                break;
            default:
                path.moveTo(0.5f, 0);
                path.quadTo(0.5f, 0.5f, 1, 0.5f);
                path.quadTo(0.5f, 0.5f, 0.5f, 1);
                path.quadTo(0.5f, 0.5f, 0, 0.5f);
                path.quadTo(0.5f, 0.5f, 0.5f, 0);
        }
        path.close();
        canvas.drawPath(path, paint);
        if (shape == LEAF) {
            // The veins and the stem, cut out of the leaf.
            paint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.CLEAR));
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(0.05f);
            canvas.drawLine(0.5f, 0.14f, 0.5f, 0.98f, paint);
            paint.setStrokeWidth(0.032f);
            for (float y : new float[]{0.36f, 0.52f, 0.68f}) {
                canvas.drawLine(0.5f, y, 0.24f, y - 0.12f, paint);
                canvas.drawLine(0.5f, y, 0.76f, y - 0.12f, paint);
            }
        }
    }

    /** Up to three symbols (emoji or characters) of the user's own effect. */
    static ArrayList<String> symbols(String text) {
        ArrayList<String> result = new ArrayList<>();
        BreakIterator letters = BreakIterator.getCharacterInstance();
        letters.setText(text);
        for (int start = 0, end = letters.next(); end != BreakIterator.DONE && result.size() < 3; start = end, end = letters.next()) {
            String symbol = text.substring(start, end);
            if (!symbol.trim().isEmpty()) {
                result.add(symbol);
            }
        }
        if (result.isEmpty()) {
            result.add("❄️");
        }
        return result;
    }

    private static Bitmap symbol(String symbol) {
        Bitmap result = pictures.get(symbol);
        if (result == null) {
            result = Bitmap.createBitmap(128, 128, Bitmap.Config.ARGB_8888);
            Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
            paint.setTextSize(96);
            paint.setColor(0xffffffff);
            paint.setTextAlign(Paint.Align.CENTER);
            new Canvas(result).drawText(symbol, 64, 98, paint);
            pictures.put(symbol, result);
        }
        return result;
    }

    // What an effect is made of.

    private static class Style {
        Bitmap[] pictures;
        float size, sizeRange, terminal, flutter, spin, spinRange, alpha;
        int weight;
    }

    private static Style style(int shape, int[] colors, float scale, float range, int weight, float terminal, float flutter, float spin, float spinRange, float alpha) {
        Style result = new Style();
        result.pictures = new Bitmap[colors.length];
        for (int i = 0; i < colors.length; i++) {
            result.pictures[i] = picture(shape, colors[i]);
        }
        // As on the iPhone, where a picture is three times its size in pixels.
        result.size = WIDTHS[shape] * 3 * scale;
        result.sizeRange = WIDTHS[shape] * 3 * range;
        result.weight = weight;
        result.terminal = terminal;
        result.flutter = flutter;
        result.spin = spin;
        result.spinRange = spinRange;
        result.alpha = alpha;
        return result;
    }

    private static class Particle {
        Style style;
        Bitmap picture;
        float x, y, vx, vy, angle, spin, size, phase, sway, terminal, flutter, alpha, age, life, settledTime, rest;
        boolean settled;
    }

    private final Random random = new Random();
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final RectF rect = new RectF();
    private final ArrayList<Particle> particles = new ArrayList<>();
    private int kind;
    private boolean settles;
    private float wind, width, height, time;
    /** The unit vector gravity pulls along on the screen, down is +y. */
    private float gravityX, gravityY = 1;
    private float shakeX, shakeY;
    float groundInset;

    /** Sets the effect and the area, and fills the area at once. `onLight`: white particles would not show. */
    void configure(int effect, float density, float sizeScale, float width, float height, boolean onLight) {
        particles.clear();
        this.width = width;
        this.height = height;
        effect = resolved(effect);
        if (effect == OFF || width < 1 || height < 1) {
            return;
        }
        ArrayList<Style> styles = new ArrayList<>();
        int count;
        settles = false;
        wind = 0;
        kind = FALL;
        int white = onLight ? 0x8fb4e6 : 0xffffff;
        switch (effect) {
            case SNOW:
                styles.add(style(FLAKE, new int[]{white}, 0.15f, 0.06f, 5, 28, 8, 0, 0, 0.5f));
                styles.add(style(FLAKE, new int[]{white}, 0.3f, 0.12f, 4, 44, 12, 0, 0, 0.9f));
                styles.add(style(CRYSTAL, new int[]{white}, 0.42f, 0.12f, 2, 56, 16, 0.25f, 0.9f, 0.95f));
                count = 90;
                settles = true;
                wind = 4;
                break;
            case SAKURA:
                styles.add(style(PETAL, new int[]{0xffc4d6, 0xff9ebb, 0xffe0ea, 0xffb3c9}, 0.36f, 0.12f, 1, 50, 34, 1.1f, 2.6f, 0.95f));
                count = 38;
                settles = true;
                wind = 12;
                break;
            case LEAVES:
                styles.add(style(LEAF, new int[]{0xe5622a, 0xf2a93b, 0xc1392b, 0xd98e32}, 0.4f, 0.12f, 1, 58, 40, 1, 3, 0.97f));
                count = 28;
                settles = true;
                wind = -14;
                break;
            case STARS:
                styles.add(style(SPARKLE, onLight ? new int[]{0x8fb4e6} : new int[]{0xffffff, 0xfff2c4, 0xcfe3ff}, 0.38f, 0.16f, 1, 0, 0, 0.4f, 0.8f, 0.95f));
                kind = TWINKLE;
                count = 18;
                break;
            case HEARTS:
                styles.add(style(HEART, new int[]{0xff4f81, 0xff8fb1, 0xe0245e}, 0.38f, 0.14f, 1, 46, 14, 0, 0.8f, 0.9f));
                kind = RISE;
                count = 24;
                break;
            case FIREFLIES:
                styles.add(style(GLOW, onLight ? new int[]{0xe0a020} : new int[]{0xfff3a3, 0xd9ff8a, 0xffd36e}, 0.4f, 0.18f, 1, 18, 22, 0, 0, 0.95f));
                kind = WANDER;
                count = 22;
                break;
            default: {
                Style own = new Style();
                ArrayList<String> symbols = symbols(AstraConfig.customEffectSymbols);
                own.pictures = new Bitmap[symbols.size()];
                for (int i = 0; i < own.pictures.length; i++) {
                    own.pictures[i] = symbol(symbols.get(i));
                }
                float size = Math.max(30, Math.min(300, AstraConfig.customEffectSize)) / 100f;
                float speed = Math.max(20, Math.min(300, AstraConfig.customEffectSpeed)) / 100f;
                own.size = 38 * size;
                own.sizeRange = 13 * size;
                own.weight = 1;
                own.terminal = 50 * speed;
                own.flutter = 14 * speed;
                own.spin = AstraConfig.customEffectSpin ? 0.8f : 0;
                own.spinRange = AstraConfig.customEffectSpin ? 2 : 0;
                own.alpha = 1;
                styles.add(own);
                kind = AstraConfig.customEffectRise ? RISE : FALL;
                settles = !AstraConfig.customEffectRise;
                wind = 0.6f * Math.max(-100, Math.min(100, AstraConfig.customEffectWind));
                count = 34;
            }
        }
        float area = width * height / (393 * 852);
        int total = Math.max(4, Math.min(220, Math.round(count * density * Math.max(0.3f, area))));
        int weights = 0;
        for (Style style : styles) {
            style.size *= sizeScale;
            style.sizeRange *= sizeScale;
            weights += style.weight;
        }
        // Smaller (farther) particles come first, so that bigger ones are drawn in front.
        for (Style style : styles) {
            for (int i = Math.max(1, Math.round(total * style.weight / (float) weights)); i > 0; i--) {
                Particle particle = new Particle();
                particle.style = style;
                reset(particle, true);
                particles.add(particle);
            }
        }
    }

    boolean isEmpty() {
        return particles.isEmpty();
    }

    private float random(float from, float to) {
        return from + random.nextFloat() * (to - from);
    }

    private void reset(Particle p, boolean anywhere) {
        Style style = p.style;
        p.size = Math.max(3, style.size + random(-1, 1) * style.sizeRange);
        p.picture = style.pictures[random.nextInt(style.pictures.length)];
        // Smaller particles are farther away: they fall slower and sway less.
        float depth = Math.max(0.55f, Math.min(1.2f, p.size / Math.max(1, style.size)));
        p.terminal = style.terminal * depth * random(0.8f, 1.2f);
        p.flutter = style.flutter * random(0.6f, 1.3f);
        p.sway = random(0.5f, 1.3f);
        p.phase = random(0, 6.28f);
        p.spin = style.spin + random(-0.5f, 0.5f) * style.spinRange;
        p.angle = random(0, 6.28f);
        p.alpha = style.alpha * random(0.75f, 1);
        p.age = 0;
        p.settled = false;
        p.settledTime = 0;
        p.rest = random(0.15f, 0.45f) * p.size;
        p.x = random(0, width);
        p.y = random(0, height);
        if (kind == TWINKLE) {
            p.life = random(2.6f, 4.4f);
            p.age = anywhere ? random(0, p.life) : 0;
            p.vx = p.vy = 0;
            return;
        }
        float sign = kind == FALL ? 1 : -1, pullX = gravityX * sign, pullY = gravityY * sign, margin = p.size + 8;
        if (!anywhere) {
            // From the edge the particles drift away from.
            if (random.nextFloat() * (Math.abs(pullX) + Math.abs(pullY)) <= Math.abs(pullY)) {
                p.y = pullY > 0 ? -margin : height + margin;
            } else {
                p.x = pullX > 0 ? -margin : width + margin;
            }
        }
        p.vx = pullX * p.terminal;
        p.vy = pullY * p.terminal;
    }

    /** `x`, `y`: what the phone feels as gravity, right and down on the screen, in g. */
    void tilt(float x, float y) {
        float length = (float) Math.hypot(x, y);
        if (width > height) {
            x = 0;
            y = 1;
        } else if (length < 0.3f) {
            // Lying flat: gently back to the bottom of the screen.
            float blend = (0.3f - length) / 0.3f;
            x *= 1 - blend;
            y = y * (1 - blend) + blend;
        }
        float norm = Math.max(0.001f, (float) Math.hypot(x, y));
        gravityX += (x / norm - gravityX) * 0.2f;
        gravityY += (y / norm - gravityY) * 0.2f;
        norm = Math.max(0.001f, (float) Math.hypot(gravityX, gravityY));
        gravityX /= norm;
        gravityY /= norm;
    }

    /** The phone moves one way, the particles keep going the other. */
    void shake(float x, float y) {
        if (Math.hypot(x, y) > 0.5 && width <= height) {
            shakeX -= x * 520;
            shakeY -= y * 520;
        }
    }

    /** A tap: the particles near it are blown away. */
    void push(float x, float y) {
        for (Particle p : particles) {
            float dx = p.x - x, dy = p.y - y, distance = (float) Math.hypot(dx, dy);
            if (distance >= 120) {
                continue;
            }
            float strength = 1 - distance / 120;
            p.vx += (distance > 0.5f ? dx / distance : random(-1, 1)) * strength * 520;
            p.vy += (distance > 0.5f ? dy / distance : -1) * strength * 520 - strength * 120;
            p.spin += random(-3, 3) * strength;
            p.settled = false;
            p.settledTime = 0;
        }
    }

    void step(float dt) {
        dt = Math.min(0.05f, Math.max(0, dt));
        time += dt;
        float sx = shakeX, sy = shakeY, shake = (float) Math.hypot(sx, sy);
        shakeX = shakeY = 0;
        if (shake > 900) {
            sx *= 900 / shake;
            sy *= 900 / shake;
        }
        float ground = height - Math.max(0, groundInset);
        float drag = 1 - (float) Math.exp(-1.8 * dt), sign = kind == FALL ? 1 : -1;
        int settled = 0;
        for (Particle p : particles) {
            settled += p.settled ? 1 : 0;
        }
        for (Particle p : particles) {
            if (shake > 0) {
                p.vx += sx * random(0.6f, 1.2f);
                p.vy += sy * random(0.6f, 1.2f);
                if (p.settled) {
                    p.settled = false;
                    p.settledTime = 0;
                    settled--;
                }
            }
            p.angle += p.spin * dt;
            p.spin += (p.style.spin - p.spin) * (1 - (float) Math.exp(-0.8 * dt));
            if (kind == TWINKLE) {
                p.age += dt;
                p.vx *= (float) Math.exp(-2.5 * dt);
                p.vy *= (float) Math.exp(-2.5 * dt);
                p.x += (p.vx - gravityX * 6) * dt;
                p.y += (p.vy - (gravityY - 1) * 6) * dt;
                if (p.age >= p.life || p.x < -40 || p.x > width + 40 || p.y < -40 || p.y > height + 40) {
                    reset(p, false);
                }
                continue;
            }
            if (p.settled) {
                // It slides along the ground when the phone tilts, and melts.
                p.settledTime += dt;
                p.vx = (p.vx + gravityX * 260 * dt) * (float) Math.exp(-5 * dt);
                p.x += p.vx * dt;
                p.y = ground - p.size / 2 + p.rest;
                if (p.settledTime > 6 || p.x < -p.size || p.x > width + p.size || gravityY < 0.2f) {
                    reset(p, false);
                    settled--;
                }
                continue;
            }
            float pullX = gravityX * sign, pullY = gravityY * sign;
            double sway = Math.sin(time * p.sway + p.phase) * p.flutter;
            if (kind == WANDER) {
                sway += Math.sin(time * p.sway * 2.3 + p.phase * 1.7) * p.flutter * 0.7;
                p.age += dt;
            }
            p.vx += (pullX * p.terminal - pullY * (float) sway + wind - p.vx) * drag;
            p.vy += (pullY * p.terminal + pullX * (float) sway - p.vy) * drag;
            float speed = (float) Math.hypot(p.vx, p.vy);
            if (speed > 1400) {
                p.vx *= 1400 / speed;
                p.vy *= 1400 / speed;
            }
            p.x += p.vx * dt;
            p.y += p.vy * dt;
            if (p.style.flutter > 25) {
                p.angle += (float) Math.cos(time * p.sway + p.phase) * 0.9f * dt;
            }
            if (settles && gravityY > 0.55f && settled < particles.size() * 0.35f && p.vy > 0 && p.y + p.size / 2 - p.rest >= ground && p.y < ground + p.size && p.x > 0 && p.x < width) {
                p.settled = true;
                p.settledTime = 0;
                p.vx *= 0.2f;
                p.vy = 0;
                p.spin = 0;
                settled++;
                continue;
            }
            float margin = p.size + 60;
            if (p.x < -margin || p.x > width + margin || p.y < -margin || p.y > height + margin) {
                reset(p, false);
            }
        }
    }

    void draw(Canvas canvas, float alpha) {
        float density = dpf2(1);
        for (Particle p : particles) {
            float shown = p.alpha * alpha;
            if (kind == TWINKLE) {
                shown *= Math.max(0, (float) Math.sin(Math.PI * p.age / p.life));
            } else if (kind == WANDER) {
                shown *= 0.55f + 0.45f * (float) Math.sin(p.age * 2.2 + p.phase);
            } else if (p.settled && p.settledTime > 4.5f) {
                shown *= Math.max(0, 1 - (p.settledTime - 4.5f) / 1.5f);
            }
            if (shown <= 0.01f) {
                continue;
            }
            paint.setAlpha((int) (255 * Math.min(1, shown)));
            canvas.save();
            canvas.translate(p.x * density, p.y * density);
            canvas.rotate((float) Math.toDegrees(p.angle));
            float half = p.size * density / 2;
            rect.set(-half, -half, half, half);
            canvas.drawBitmap(p.picture, null, rect, paint);
            canvas.restore();
        }
    }
}
