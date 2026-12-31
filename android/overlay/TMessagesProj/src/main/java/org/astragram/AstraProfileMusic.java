package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dpf2;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.os.SystemClock;

import androidx.core.graphics.ColorUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.LiteMode;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;

/** A profile moves with its own music: the colours change, the avatar and the gifts beat. The level comes from Telegram's player. */
public class AstraProfileMusic implements NotificationCenter.NotificationCenterDelegate {
    public interface Host {
        /** Whether the picture moves here; otherwise only the track is told about, the level is not asked for. */
        boolean canMove();

        /** The track, its place or its pause changed. */
        void onTrack(MessageObject track, boolean isPlaying);

        /** The mood came or is gone. */
        void onMood();

        void onFrame(boolean isNewColour);

        void onBeat(float strength);
    }

    private static final int BASE = 0xFF232524, GROOVES = 72;
    private static final float PERIOD = 32;
    private static final float[] TIMES = {0, 2, 5, 7.5f, 9, 10.5f, 12, 24.5f, 26, 29, 30.5f, 32};
    /** 0: the profile's own colour. */
    private static final int[] COLOURS = {0, 0x243D5E, 0x0F475A, 0x114A38, 0x4A4019, 0x533B0F, 0x1E2020, 0x1E2020, 0x6A2542, 0x0F4166, 0x333C74, 0};

    private static volatile AstraProfileMusic listening;
    private static MessagesController.PeerColor base;

    private final int account;
    private final long dialog;
    private final Host host;
    private final Runnable frame = this::frame;
    private boolean isResumed, isPlaying, isOn;
    private long last, beatStart;
    private float position, amount, average, previous, strength, kick, groove;
    private int edge = -1;
    private final float[] grooves = new float[GROOVES];
    private final Paint vignette = new Paint(), ring = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int vignetteWidth, vignetteHeight;

    public AstraProfileMusic(int account, long dialog, Host host) {
        this.account = account;
        this.dialog = dialog;
        this.host = host;
        ring.setStyle(Paint.Style.STROKE);
        ring.setColor(Color.WHITE);
        line.setColor(Color.WHITE);
        line.setStrokeCap(Paint.Cap.ROUND);
        line.setStrokeWidth(dpf2(1.5f));
    }

    /** The track of this profile's own music the player has, paused ones too; null for any other. */
    public static MessageObject now(int account, long dialog) {
        MediaController player = MediaController.getInstance();
        MessageObject track = player.getPlayingMessageObject();
        MessagesController.SavedMusicList list = player.currentSavedMusicList;
        return track != null && track.isMusic() && list != null && list.currentAccount == account && list.dialogId == dialog && track.getDialogId() == dialog ? track : null;
    }

    /** The colours of a profile without its own while it moves. */
    public static MessagesController.PeerColor base() {
        if (base == null) {
            TLRPC.TL_emojiStatusCollectible colours = new TLRPC.TL_emojiStatusCollectible();
            colours.edge_color = BASE;
            colours.center_color = 0x343736;
            colours.pattern_color = 0x5A5F5D;
            colours.text_color = 0xB9BDBB;
            base = MessagesController.PeerColor.fromCollectible(colours);
        }
        return base;
    }

    // The player.

    public static boolean isListening() {
        return listening != null;
    }

    public static void onLevel(float level) {
        AstraProfileMusic profile = listening;
        if (profile != null) {
            profile.heard(level);
        }
    }

    private void heard(float level) {
        long now = SystemClock.elapsedRealtime();
        average = average == 0 ? level : average * .93f + level * .07f;
        float usual = Math.max(average, .04f);
        groove = groove * .4f + Utilities.clamp01((level / usual - .6f) / 1.2f) * .6f;
        if (level > usual * 1.3f && level > previous * 1.08f && now - beatStart >= 220) {
            beatStart = now;
            strength = Utilities.clamp01((level / usual - 1.3f) / .9f);
            kick = Math.max(kick, .6f + .4f * strength);
            for (int i = 0; i < 3; i++) {
                grooves[i] = Math.max(grooves[i], .8f + .2f * strength);
            }
            host.onBeat(strength);
        }
        previous = level;
    }

    @Override
    public void didReceivedNotification(int id, int account, Object... args) {
        if (id == NotificationCenter.messagePlayingProgressDidChanged) {
            if (isPlaying) {
                host.onTrack(now(account, dialog), true);
            }
        } else {
            check();
        }
    }

    private static final int[] EVENTS = {NotificationCenter.messagePlayingDidStart, NotificationCenter.messagePlayingPlayStateChanged, NotificationCenter.messagePlayingDidReset, NotificationCenter.messagePlayingProgressDidChanged};

    public void resume() {
        if (isResumed) {
            return;
        }
        isResumed = true;
        for (int event : EVENTS) {
            NotificationCenter.getInstance(account).addObserver(this, event);
        }
        check();
    }

    public void pause() {
        if (!isResumed) {
            return;
        }
        isResumed = false;
        for (int event : EVENTS) {
            NotificationCenter.getInstance(account).removeObserver(this, event);
        }
        AndroidUtilities.cancelRunOnUIThread(frame);
        if (listening == this) {
            listening = null;
        }
    }

    /** The profile has another colour. */
    public void refresh() {
        if (isResumed) {
            check();
        }
    }

    private void check() {
        MessageObject track = now(account, dialog);
        isPlaying = track != null && !MediaController.getInstance().isMessagePaused();
        host.onTrack(track, isPlaying);
        boolean moves = isPlaying && host.canMove() && SharedConfig.animationsEnabled() && LiteMode.isEnabled(LiteMode.FLAG_PARTICLES);
        if (moves) {
            listening = this;
        } else if (listening == this) {
            listening = null;
        }
        if (moves && !isOn) {
            isOn = true;
            host.onMood();
        }
        if (isOn) {
            AndroidUtilities.cancelRunOnUIThread(frame);
            last = SystemClock.elapsedRealtime();
            AndroidUtilities.runOnUIThread(frame);
        }
    }

    // The picture.

    public boolean isOn() {
        return isOn;
    }

    /** How much of the mood there is, 0 to 1. */
    public float amount() {
        return amount;
    }

    private void frame() {
        if (!isResumed) {
            return;
        }
        long now = SystemClock.elapsedRealtime();
        float dt = Math.min(.1f, (now - last) / 1000f);
        last = now;
        boolean moves = listening == this;
        amount = Utilities.clamp01(amount + (moves ? dt : -dt));
        position = (position + dt) % PERIOD;
        kick *= (float) Math.exp(-7 * dt);
        System.arraycopy(grooves, 0, grooves, 1, GROOVES - 1);
        grooves[0] = moves ? groove : 0;
        if (!moves && amount <= 0) {
            isOn = false;
            kick = average = previous = groove = position = 0;
            java.util.Arrays.fill(grooves, 0);
            edge = -1;
            host.onFrame(true);
            host.onMood();
            return;
        }
        int next = colour(BASE, false);
        host.onFrame(next != edge);
        edge = next;
        AndroidUtilities.runOnUIThread(frame, 33);
    }

    /** The profile's colour in the mood of this moment; the middle of the gradient is lighter. */
    public int colour(int own, boolean isMiddle) {
        if (amount <= 0) {
            return own;
        }
        int i = 0;
        while (i < TIMES.length - 2 && position >= TIMES[i + 1]) {
            i++;
        }
        float part = Math.min(1, (position - TIMES[i]) / Math.min(TIMES[i + 1] - TIMES[i], 1.5f));
        part = part * part * (3 - 2 * part);
        return ColorUtils.blendARGB(own, ColorUtils.blendARGB(mood(i, own, isMiddle), mood(i + 1, own, isMiddle), part), amount);
    }

    private static int mood(int index, int own, boolean isMiddle) {
        return COLOURS[index] == 0 ? own : isMiddle ? ColorUtils.blendARGB(COLOURS[index] | 0xFF000000, Color.WHITE, .12f) : COLOURS[index] | 0xFF000000;
    }

    public void drawVignette(Canvas canvas, int width, int height, float alpha) {
        if (amount <= 0 || alpha <= 0 || width <= 0 || height <= 0) {
            return;
        }
        if (vignetteWidth != width || vignetteHeight != height) {
            vignetteWidth = width;
            vignetteHeight = height;
            RadialGradient shader = new RadialGradient(0, 0, 1, new int[]{0, 0x1F000000, 0x80000000, 0xC7000000}, new float[]{0, .32f, .7f, 1}, Shader.TileMode.CLAMP);
            android.graphics.Matrix matrix = new android.graphics.Matrix();
            matrix.setScale(width * 1.05f, height);
            matrix.postTranslate(width / 2f, dpf2(150));
            shader.setLocalMatrix(matrix);
            vignette.setShader(shader);
        }
        double time = SystemClock.elapsedRealtime() % 1_000_000 / 1000.0;
        float shown = amount * (.8f + .2f * kick + .025f * (float) Math.sin(23 * time) + .015f * (float) Math.sin(41 * time + 1));
        vignette.setAlpha((int) (255 * Utilities.clamp01(shown * alpha)));
        canvas.drawRect(0, 0, width, height, vignette);
    }

    /** The beat in the avatar's size. */
    public void pulse(Canvas canvas, float x, float y) {
        float time = (SystemClock.elapsedRealtime() - beatStart) / 320f;
        if (amount <= 0 || time >= 1) {
            return;
        }
        float part = time < .25f ? time / .25f : 1 - (time - .25f) / .75f;
        float scale = 1 + (.05f + .05f * strength) * part * amount;
        canvas.scale(scale, scale, x, y);
    }

    /** The ring round the avatar and the record's grooves round the ring. */
    public void drawRing(Canvas canvas, float x, float y, float radius, float alpha) {
        alpha *= amount;
        if (alpha <= 0) {
            return;
        }
        float beat = Math.max(0, 1 - (SystemClock.elapsedRealtime() - beatStart) / 320f);
        float width = dpf2(3 + (2 + 3 * strength) * beat);
        ring.setStrokeWidth(width * 2.4f);
        ring.setAlpha((int) (46 * alpha));
        canvas.drawCircle(x, y, radius + width / 2, ring);
        ring.setStrokeWidth(width);
        ring.setAlpha((int) (255 * alpha));
        canvas.drawCircle(x, y, radius + width / 2, ring);
        float from = radius + dpf2(6);
        for (int i = 0; i < GROOVES; i++) {
            double angle = 2 * Math.PI * i / GROOVES - Math.PI / 2;
            float cos = (float) Math.cos(angle), sin = (float) Math.sin(angle);
            // Shorter below, where the name is.
            float length = dpf2(1.5f + 10 * grooves[i]) * (1 - .7f * Math.max(0, sin));
            line.setAlpha((int) (255 * alpha * (1 - .88f * i / (GROOVES - 1))));
            canvas.drawLine(x + cos * from, y + sin * from, x + cos * (from + length), y + sin * (from + length), line);
        }
    }
}
