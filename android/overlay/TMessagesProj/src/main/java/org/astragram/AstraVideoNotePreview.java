package org.astragram;

import android.content.Context;
import android.graphics.Outline;
import android.net.Uri;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.TextureView;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.media3.exoplayer.ExoPlayer;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.VideoEditedInfo;
import org.telegram.ui.ActionBar.BottomSheet;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.VideoPlayer;
import org.telegram.ui.Components.VideoTimelinePlayView;
import org.telegram.ui.Stories.DarkThemeResourceProvider;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

import java.io.File;
import java.util.Locale;

/** A video of the gallery as the video note it becomes, and the part of it to send. Nothing goes out before "Send". */
class AstraVideoNotePreview extends BottomSheet implements VideoPlayer.VideoPlayerDelegate, VideoTimelinePlayView.VideoTimelineViewDelegate {
    private static final int BACKGROUND = 0xff1c1c1e;

    private final String path;
    private final VideoEditedInfo info;
    private final long duration;
    private final VideoPlayer player = new VideoPlayer();
    private final VideoTimelinePlayView timeline;
    private final ButtonWithCounterView play;
    private boolean playing;
    private boolean sent;
    private boolean closed;
    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!playing || closed) {
                return;
            }
            long position = player.getCurrentPosition();
            if (position >= end()) {
                rewind();
                return;
            }
            timeline.setProgress(Math.max(timeline.getLeftProgress(), position / (float) duration));
            AndroidUtilities.runOnUIThread(this, 16);
        }
    };

    AstraVideoNotePreview(Context context, String path, VideoEditedInfo info, Runnable send) {
        super(context, false, new DarkThemeResourceProvider());
        this.path = path;
        this.info = info;
        duration = Math.max(1, info.originalDuration / 1000);
        setBackgroundColor(BACKGROUND);
        fixNavigationBar(BACKGROUND);

        LinearLayout layout = new LinearLayout(context) {
            @Override
            protected void onWindowVisibilityChanged(int visibility) {
                super.onWindowVisibilityChanged(visibility);
                if (visibility != VISIBLE) {
                    pause();
                }
            }
        };
        layout.setOrientation(LinearLayout.VERTICAL);
        TextView title = new TextView(context);
        title.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 20);
        title.setTextColor(0xffffffff);
        title.setTypeface(AndroidUtilities.bold());
        title.setGravity(Gravity.CENTER);
        title.setText(AstraStrings.t("Видеосообщение", "Video Message"));
        layout.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 20, 16, 20, 12));

        int side = Math.min(AndroidUtilities.dp(280), Math.min(AndroidUtilities.displaySize.x - AndroidUtilities.dp(48), (int) (AndroidUtilities.displaySize.y * 0.42f)));
        // On its side the phone has room for the buttons and little more.
        side = Math.max(AndroidUtilities.dp(80), Math.min(side, AndroidUtilities.displaySize.y - AndroidUtilities.dp(270)));
        boolean turned = info.rotationValue == 90 || info.rotationValue == 270;
        float width = turned ? info.originalHeight : info.originalWidth;
        float height = turned ? info.originalWidth : info.originalHeight;
        float scale = side / Math.min(width, height);
        FrameLayout circle = new FrameLayout(context);
        circle.setBackgroundColor(0xff000000);
        circle.setOutlineProvider(new ViewOutlineProvider() {
            @Override
            public void getOutline(View view, Outline outline) {
                outline.setOval(0, 0, view.getWidth(), view.getHeight());
            }
        });
        circle.setClipToOutline(true);
        circle.setContentDescription(AstraStrings.t("Видеосообщение", "Video Message"));
        circle.setOnClickListener(v -> toggle());
        TextureView video = new TextureView(context);
        circle.addView(video, new FrameLayout.LayoutParams(Math.round(width * scale), Math.round(height * scale), Gravity.CENTER));
        LinearLayout.LayoutParams circleParams = new LinearLayout.LayoutParams(side, side);
        circleParams.gravity = Gravity.CENTER_HORIZONTAL;
        layout.addView(circle, circleParams);

        timeline = new VideoTimelinePlayView(context);
        timeline.setVideoPath(path, 0, 0f, 1f, 0);
        timeline.setMinProgressDiff(Math.min(1f, AstraVideoNote.SHORTEST / (float) duration));
        if (duration > AstraVideoNote.LONGEST) {
            timeline.setMaxProgressDiff(AstraVideoNote.LONGEST / (float) duration);
        }
        timeline.setProgress(0);
        timeline.setDelegate(this);
        layout.addView(timeline, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 54, 4, 16, 4, 0));

        play = new ButtonWithCounterView(context, false, resourcesProvider).setRound();
        play.setOnClickListener(v -> toggle());
        layout.addView(play, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 44, 16, 6, 16, 0));
        ButtonWithCounterView button = new ButtonWithCounterView(context, resourcesProvider).setRound();
        button.setText(AstraStrings.t("Отправить", "Send"), false);
        button.setOnClickListener(v -> {
            if (closed) {
                return;
            }
            AstraVideoNote.trim(info, start(), end());
            sent = true;
            dismiss();
            send.run();
        });
        layout.addView(button, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 16, 6, 16, 12));
        setCustomView(layout);
        update();

        player.setTextureView(video);
        player.setDelegate(this);
        player.preparePlayer(Uri.fromFile(new File(path)), "other");
        player.setPlayWhenReady(false);
    }

    private long start() {
        return (long) (timeline.getLeftProgress() * duration);
    }

    private long end() {
        return timeline.getRightProgress() >= 1f ? duration : (long) (timeline.getRightProgress() * duration);
    }

    private void update() {
        int seconds = (int) Math.ceil((end() - start()) / 1000.0);
        play.setText((playing ? AstraStrings.t("Пауза", "Pause") : AstraStrings.t("Смотреть", "Play")) + String.format(Locale.US, " · %d:%02d", seconds / 60, seconds % 60), false);
    }

    private void toggle() {
        if (closed) {
            return;
        }
        if (playing) {
            pause();
            return;
        }
        long position = (long) (timeline.getProgress() * duration);
        player.seekTo(position < start() || position >= end() - 50 ? start() : position);
        playing = true;
        player.play();
        update();
        AndroidUtilities.runOnUIThread(tick);
    }

    private void pause() {
        if (!playing) {
            return;
        }
        playing = false;
        AndroidUtilities.cancelRunOnUIThread(tick);
        player.pause();
        update();
    }

    /** The chosen part is over: back to its first frame. */
    private void rewind() {
        pause();
        player.seekTo(start());
        timeline.setProgress(timeline.getLeftProgress());
    }

    private void show(float progress) {
        pause();
        player.seekTo((long) (progress * duration));
    }

    @Override
    public void onLeftProgressChanged(float progress) {
        show(progress);
        timeline.setProgress(progress);
        update();
    }

    @Override
    public void onRightProgressChanged(float progress) {
        show(progress);
        timeline.setProgress(progress);
        update();
    }

    @Override
    public void onPlayProgressChanged(float progress) {
        show(progress);
    }

    @Override
    public void didStartDragging(int type) {
        pause();
    }

    @Override
    public void didStopDragging(int type) {
        if (type != VideoTimelinePlayView.TYPE_PROGRESS) {
            show(timeline.getLeftProgress());
            timeline.setProgress(timeline.getLeftProgress());
        }
    }

    @Override
    public void onStateChanged(boolean playWhenReady, int playbackState) {
        if (playbackState == ExoPlayer.STATE_ENDED && playing) {
            rewind();
        }
    }

    @Override
    public void onError(VideoPlayer player, Exception e) {
        FileLog.e(e);
    }

    @Override
    public void onVideoSizeChanged(int width, int height, int unappliedRotationDegrees, float pixelWidthHeightRatio) {
    }

    @Override
    public void onRenderedFirstFrame() {
    }

    @Override
    public void dismiss() {
        if (!closed) {
            pause();
            closed = true;
            player.releasePlayer(true);
            // The frames stay while the sheet slides away.
            AndroidUtilities.runOnUIThread(timeline::destroy, 400);
            if (!sent) {
                new File(path).delete();
            }
        }
        super.dismiss();
    }
}
