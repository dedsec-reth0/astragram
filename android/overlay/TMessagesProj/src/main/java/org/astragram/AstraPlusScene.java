package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RectF;
import android.graphics.Shader;
import android.media.MediaMetadataRetriever;
import android.os.SystemClock;
import android.view.View;

import org.json.JSONObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.ImageReceiver;
import org.telegram.messenger.LiteMode;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.ui.Components.AnimatedFileDrawable;

import java.io.File;

/** What stands behind a profile with Plus besides its colours: a photo or a silent clip, and an effect drifting over them. */
class AstraPlusScene {
    private static final long[] RETRIES = {3000, 10000, 30000, 60000};
    private final View view;
    /** A clip runs and redraws only for an image receiver that is on the screen. */
    private final ImageReceiver receiver;
    private String mediaId;
    private boolean isPhoto;
    /** The photo, or the first frame of the clip: it stands in until the clip runs and where animations are off. */
    private Bitmap picture, backdrop;
    private int tries;
    private boolean askedAgain;
    private AnimatedFileDrawable clip;
    private float zoom, x, y;
    private int effect;
    private final AstraParticles particles = new AstraParticles();
    private int shownEffect;
    private float shownWidth, shownHeight;
    private boolean onLight, shownOnLight, attached;
    private long last;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Paint shade = new Paint();
    private final Paint fade = new Paint();
    private float shadeHeight;
    private final RectF rect = new RectF();

    AstraPlusScene(View view) {
        this.view = view;
        receiver = new ImageReceiver(view);
        receiver.setInvalidateAll(true);
        fade.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.DST_IN));
    }

    boolean isEmpty() {
        return mediaId == null && effect == AstraParticles.OFF;
    }

    boolean hasMedia() {
        return mediaId != null;
    }

    /** `onLight`: the background is light, so white particles would not show on it. */
    void set(JSONObject look, boolean onLight) {
        this.onLight = onLight;
        effect = look == null ? AstraParticles.OFF : AstraParticles.byName(look.optString("effect"));
        JSONObject media = look == null ? null : look.optJSONObject("media");
        if (!AstraPlusMedia.isValid(media)) {
            clear();
            view.invalidate();
            return;
        }
        zoom = media.optInt("zoom", 1000) / 1000f;
        x = media.optInt("x", 500) / 1000f;
        y = media.optInt("y", 500) / 1000f;
        String id = media.optString("id");
        if (!id.equals(mediaId)) {
            clear();
            mediaId = id;
            isPhoto = "photo".equals(media.optString("kind"));
            waiting = media;
            tries = 0;
            askedAgain = false;
            if (attached) {
                load();
            }
        }
        view.invalidate();
    }

    /** What is not here yet, or a clip that was let go with its screen. */
    private JSONObject waiting;
    private final Runnable retry = this::load;

    void attach() {
        attached = true;
        receiver.onAttachedToWindow();
        tries = 0;
        load();
    }

    void detach() {
        attached = false;
        AndroidUtilities.cancelRunOnUIThread(retry);
        if (clip != null) {
            // Its threads must not outlive the screen; it is made again on a return.
            waiting = AstraBot.json("id", mediaId, "kind", "video");
            stopClip();
        }
        receiver.onDetachedFromWindow();
    }

    private void stopClip() {
        if (clip != null) {
            clip.removeParent(receiver);
            clip.recycle();
            clip = null;
        }
    }

    private void clear() {
        AndroidUtilities.cancelRunOnUIThread(retry);
        mediaId = null;
        waiting = null;
        picture = backdrop = null;
        stopClip();
    }

    private void load() {
        AndroidUtilities.cancelRunOnUIThread(retry);
        JSONObject media = waiting;
        if (media == null || !attached) {
            return;
        }
        String id = media.optString("id");
        boolean photo = isPhoto;
        Bitmap known = picture;
        AstraPlusMedia.load(media, file -> {
            if (file == null) {
                later(id);
                return;
            }
            Utilities.globalQueue.postRunnable(() -> {
                Bitmap still = known, behind = null;
                try {
                    if (still == null) {
                        still = photo ? BitmapFactory.decodeFile(file.getPath()) : firstFrame(file);
                    }
                    behind = still == null ? null : blurred(still);
                } catch (Throwable e) {
                    FileLog.e(e);
                }
                Bitmap shown = still, blurred = behind;
                AndroidUtilities.runOnUIThread(() -> show(id, media, file, shown, blurred));
            });
        });
    }

    /** No network, or the server did not answer: again while the profile is on the screen. */
    private void later(String id) {
        if (attached && waiting != null && id.equals(mediaId)) {
            AndroidUtilities.cancelRunOnUIThread(retry);
            AndroidUtilities.runOnUIThread(retry, RETRIES[Math.min(tries++, RETRIES.length - 1)]);
        }
    }

    private static Bitmap firstFrame(File file) {
        MediaMetadataRetriever retriever = new MediaMetadataRetriever();
        try {
            retriever.setDataSource(file.getPath());
            return retriever.getFrameAtTime(0);
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        } finally {
            try {
                retriever.release();
            } catch (Throwable ignore) {
            }
        }
    }

    private static Bitmap blurred(Bitmap picture) {
        Bitmap small = Bitmap.createScaledBitmap(picture, 48, Math.max(1, 48 * picture.getHeight() / picture.getWidth()), true);
        if (!small.isMutable()) {
            small = small.copy(Bitmap.Config.ARGB_8888, true);
        }
        Utilities.stackBlurBitmap(small, 4);
        return small;
    }

    private void show(String id, JSONObject media, File file, Bitmap still, Bitmap blurred) {
        if (!id.equals(mediaId)) {
            return;
        }
        if (still != null) {
            picture = still;
            backdrop = blurred;
        }
        if (isPhoto) {
            if (still != null) {
                waiting = null;
            }
        } else if (attached && clip == null) {
            boolean isStill = AstraPlusArt.isStill();
            if (still == null || !isStill) {
                clip = new AnimatedFileDrawable(file, true, 0, 0, null, null, null, 0, UserConfig.selectedAccount, false, null);
                clip.setIsWebmSticker(false);
                clip.addParent(receiver);
                if (isStill) {
                    clip.setAllowDecodeSingleFrame(true);
                } else {
                    clip.start();
                }
            }
            waiting = null;
        }
        if (!askedAgain && (isPhoto ? still == null : clip != null && clip.decoderFailed())) {
            // A broken file: a whole one comes in its place, if the server has it.
            askedAgain = true;
            AstraPlusMedia.reload(media, fresh -> {
                if (fresh != null && id.equals(mediaId)) {
                    stopClip();
                    waiting = media;
                    load();
                }
            });
        }
        view.invalidate();
    }

    private boolean runs() {
        return clip != null && clip.hasBitmap();
    }

    /** The size of the photo or the clip, 0 before its file is here. */
    int contentWidth() {
        return picture != null ? picture.getWidth() : runs() ? clip.getIntrinsicWidth() : 0;
    }

    int contentHeight() {
        return picture != null ? picture.getHeight() : runs() ? clip.getIntrinsicHeight() : 0;
    }

    /** The zoom that shows all of the picture. */
    float minZoom(float width, float height) {
        float a = width / Math.max(1, contentWidth()), b = height / Math.max(1, contentHeight());
        return Math.min(a, b) / Math.max(0.0001f, Math.max(a, b));
    }

    void crop(float zoom, float x, float y) {
        this.zoom = zoom;
        this.x = x;
        this.y = y;
        view.invalidate();
    }

    /** Draws over an area `width` × `height`; the media goes over into the colours under it at the bottom. */
    void draw(Canvas canvas, float width, float height, float alpha, boolean fades) {
        if (alpha <= 0 || width < 1 || height < 1) {
            return;
        }
        if (contentWidth() > 0 && contentHeight() > 0) {
            if (shadeHeight != height) {
                shadeHeight = height;
                shade.setShader(new LinearGradient(0, 0, 0, height, new int[]{0x47000000, 0x1f000000, 0x33000000}, new float[]{0, 0.35f, 1}, Shader.TileMode.CLAMP));
                fade.setShader(new LinearGradient(0, 0, 0, height, new int[]{0xffffffff, 0xffffffff, 0x73ffffff, 0}, new float[]{0, 0.45f, 0.78f, 1}, Shader.TileMode.CLAMP));
            }
            canvas.saveLayerAlpha(0, 0, width, height, (int) (255 * alpha));
            float shown = Math.max(minZoom(width, height), Math.min(4, zoom));
            float scale = Math.max(width / contentWidth(), height / contentHeight()) * shown;
            float w = contentWidth() * scale, h = contentHeight() * scale, left = (width - w) * x, top = (height - h) * y;
            if (backdrop != null && shown < 1) {
                rect.set(0, 0, width, height);
                canvas.drawBitmap(backdrop, null, rect, paint);
            }
            rect.set(left, top, left + w, top + h);
            if (picture != null) {
                canvas.drawBitmap(picture, null, rect, paint);
            }
            if (runs()) {
                clip.setBounds((int) left, (int) top, (int) Math.ceil(left + w), (int) Math.ceil(top + h));
                clip.draw(canvas);
                view.postInvalidateOnAnimation();
            }
            canvas.drawRect(0, 0, width, height, shade);
            if (fades) {
                canvas.drawRect(0, 0, width, height, fade);
            }
            canvas.restore();
        }
        if (effect == AstraParticles.OFF || AstraPlusArt.isStill() || !LiteMode.isEnabled(LiteMode.FLAG_PARTICLES)) {
            return;
        }
        float w = width / dpf2(1), h = height / dpf2(1);
        // Pulling the profile changes the height all the time: the particles start anew only for a really new size.
        if (shownEffect != effect || shownOnLight != onLight || shownWidth != w || Math.abs(shownHeight - h) > 100) {
            shownEffect = effect;
            shownOnLight = onLight;
            shownWidth = w;
            shownHeight = h;
            particles.configure(effect, 1.6f, 0.9f, w, h, onLight);
        }
        long now = SystemClock.elapsedRealtime();
        particles.step(last == 0 ? 0.016f : (now - last) / 1000f);
        last = now;
        particles.draw(canvas, alpha * 0.9f);
        view.postInvalidateOnAnimation();
    }
}
