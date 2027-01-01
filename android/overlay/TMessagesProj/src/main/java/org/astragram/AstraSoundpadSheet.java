package org.astragram;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.os.SystemClock;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.animation.LinearInterpolator;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.BotWebViewVibrationEffect;
import org.telegram.messenger.voip.VoIPService;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BottomSheet;
import org.telegram.ui.Components.LayoutHelper;

import java.util.HashMap;

/** The soundpad over a call: a tap on a button plays its sound to everyone in the call. Dark, as calls are. */
public class AstraSoundpadSheet extends BottomSheet {
    private final LinearLayout grid;
    private final TextView hint;
    private final HashMap<String, FrameLayout> buttons = new HashMap<>();
    private String playing;
    private long playingSince;
    private long playingFor;
    private boolean muted;
    /** Opened from the settings: there is no call, the sounds play on this phone only. */
    private final boolean preview;
    private final Runnable finished = () -> setPlaying(null, 0);
    private final Runnable watch = new Runnable() {
        @Override
        public void run() {
            VoIPService service = VoIPService.getSharedInstance();
            if (service == null) {
                AstraSoundpad.stop();
                dismiss();
                return;
            }
            update(service.isMicMute());
            AndroidUtilities.runOnUIThread(this, 500);
        }
    };

    public static void open(Context context) {
        new AstraSoundpadSheet(context).show();
    }

    private AstraSoundpadSheet(Context context) {
        super(context, false);
        setBackgroundColor(0xff1c1c1e);
        fixNavigationBar(0xff1c1c1e);
        behindKeyboardColorKey = -1;
        behindKeyboardColor = 0xff1c1c1e;
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        TextView title = text(context, 20, 0xffffffff);
        title.setTypeface(AndroidUtilities.bold());
        title.setText(AstraStrings.soundpad());
        layout.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 20, 16, 20, 4));
        hint = text(context, 14, 0x99ffffff);
        layout.addView(hint, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 20, 0, 20, 10));
        ScrollView scroll = new ScrollView(context);
        grid = new LinearLayout(context);
        grid.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(grid);
        layout.addView(scroll, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 0, 1f, 11, 0, 11, 0));
        SeekBar volume = new SeekBar(context);
        volume.setMax(100);
        volume.setProgress(Math.round(AstraSoundpad.volume() * 100));
        volume.setContentDescription(AstraStrings.soundpadVolume());
        volume.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
                if (fromUser) {
                    AstraSoundpad.setVolume(progress / 100f);
                }
            }

            @Override
            public void onStartTrackingTouch(SeekBar seekBar) {
            }

            @Override
            public void onStopTrackingTouch(SeekBar seekBar) {
            }
        });
        layout.addView(volume, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 44, 16, 8, 16, 12));
        setCustomView(layout);
        fill();
        VoIPService service = VoIPService.getSharedInstance();
        preview = service == null;
        if (preview) {
            updateHint();
            return;
        }
        muted = !service.isMicMute();
        watch.run();
    }

    private static TextView text(Context context, int size, int color) {
        TextView view = new TextView(context);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(color);
        view.setGravity(Gravity.CENTER);
        return view;
    }

    private void update(boolean value) {
        if (muted == value) {
            return;
        }
        muted = value;
        if (muted) {
            // A muted call sends nothing: the user alone would hear the rest.
            AstraSoundpad.stop();
            setPlaying(null, 0);
        }
        updateHint();
        for (FrameLayout button : buttons.values()) {
            button.setAlpha(muted ? 0.4f : 1f);
        }
    }

    private void updateHint() {
        hint.setText(muted ? AstraStrings.soundpadMuted() : preview ? AstraStrings.t("Сейчас звуки слышите только вы. Во время звонка их слышат все.", "Only you hear the sounds now. In a call, everyone does.") : AstraSoundpad.sounds().get(0).isOwn() ? AstraStrings.soundpadHint() : AstraStrings.soundpadHintOwn());
        hint.setTextColor(muted ? 0xffff9f0a : 0x99ffffff);
    }

    private void setPlaying(String key, double duration) {
        AndroidUtilities.cancelRunOnUIThread(finished);
        playing = key;
        playingSince = SystemClock.elapsedRealtime();
        playingFor = (long) (duration * 1000);
        showProgress();
        if (key != null) {
            AndroidUtilities.runOnUIThread(finished, playingFor);
        }
    }

    /** The button of the sound that plays fills up to its end. */
    private void showProgress() {
        for (HashMap.Entry<String, FrameLayout> entry : buttons.entrySet()) {
            View progress = entry.getValue().getChildAt(0);
            progress.animate().cancel();
            long passed = SystemClock.elapsedRealtime() - playingSince;
            boolean shown = entry.getKey().equals(playing) && passed < playingFor;
            progress.setVisibility(shown ? View.VISIBLE : View.INVISIBLE);
            if (shown) {
                progress.setPivotX(0);
                progress.setScaleX((float) passed / playingFor);
                progress.animate().scaleX(1f).setDuration(playingFor - passed).setInterpolator(new LinearInterpolator()).start();
            }
        }
    }

    private void fill() {
        grid.removeAllViews();
        buttons.clear();
        LinearLayout row = null;
        int column = 0;
        for (AstraSoundpad.Sound sound : AstraSoundpad.sounds()) {
            if (row == null || column == 3) {
                row = new LinearLayout(getContext());
                row.setWeightSum(3);
                grid.addView(row, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 98));
                column = 0;
            }
            FrameLayout button = new FrameLayout(getContext());
            GradientDrawable background = new GradientDrawable();
            background.setCornerRadius(AndroidUtilities.dp(20));
            background.setColor(0x1affffff);
            button.setBackground(background);
            button.setClipToOutline(true);
            View progress = new View(getContext());
            progress.setBackgroundColor(0x40ffffff);
            progress.setVisibility(View.INVISIBLE);
            button.addView(progress, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
            button.setContentDescription(sound.name.isEmpty() ? sound.emoji : sound.name);
            TextView emoji = text(getContext(), 32, 0xffffffff);
            emoji.setText(sound.emoji);
            button.addView(emoji, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 46, Gravity.TOP, 0, 8, 0, 0));
            TextView name = text(getContext(), 13, 0xffffffff);
            name.setText(sound.name);
            name.setSingleLine();
            name.setEllipsize(TextUtils.TruncateAt.END);
            button.addView(name, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 20, Gravity.TOP, 6, 58, 6, 0));
            button.setOnClickListener(v -> tap(sound));
            if (sound.isOwn()) {
                button.setOnLongClickListener(v -> {
                    edit(sound);
                    return true;
                });
            }
            row.addView(button, LayoutHelper.createLinear(0, 88, 1f, 5, 5, 5, 5));
            buttons.put(sound.key(), button);
            column++;
        }
        showProgress();
    }

    private void tap(AstraSoundpad.Sound sound) {
        if (muted) {
            return;
        }
        if (AstraConfig.hapticFeedback) {
            grid.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
        }
        if (sound.key().equals(playing)) {
            AstraSoundpad.stop();
            setPlaying(null, 0);
            return;
        }
        AstraSoundpad.play(sound, started -> {
            setPlaying(started ? sound.key() : null, sound.duration);
            if (started || muted) {
                updateHint();
                return;
            }
            hint.setText(AstraStrings.t("Не получилось включить этот звук.", "Could not play this sound."));
            hint.setTextColor(0xffff9f0a);
            if (AstraConfig.hapticFeedback) {
                BotWebViewVibrationEffect.NOTIFICATION_WARNING.vibrate();
            }
            AndroidUtilities.runOnUIThread(this::updateHint, 3000);
        });
    }

    private void edit(AstraSoundpad.Sound sound) {
        new AlertDialog.Builder(getContext()).setItems(new CharSequence[]{AstraStrings.soundpadRename(), AstraStrings.soundpadDelete()}, (dialog, which) -> {
            if (which == 0) {
                AstraUI.input(getContext(), AstraStrings.soundpadName(), AstraStrings.soundpadNameHint(), AstraStrings.soundpadNamePlaceholder(), sound.emoji + " " + sound.name, name -> {
                    if (!name.trim().isEmpty()) {
                        AstraSoundpad.rename(sound, name.trim());
                        fill();
                    }
                });
            } else {
                if (sound.key().equals(playing)) {
                    AstraSoundpad.stop();
                }
                AstraSoundpad.delete(sound);
                fill();
            }
        }).show();
    }

    @Override
    public void dismiss() {
        AndroidUtilities.cancelRunOnUIThread(watch);
        AndroidUtilities.cancelRunOnUIThread(finished);
        if (preview) {
            AstraSoundpad.stop();
        }
        super.dismiss();
    }
}
