package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.Drawable;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.messenger.browser.Browser;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.SeekBarView;
import org.telegram.ui.Components.Paint.ColorPickerBottomSheet;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

import java.util.ArrayList;
import java.util.Arrays;

/** AstraGram Plus: an example of the look to try on, how to get it, and every part of it. */
class AstraPlusPage extends AstraPage {
    private static final int REQUEST_MEDIA = 7401;
    private static final int[] THOUSAND = {1000, 500, 500};

    private AstraPlus.State state;
    private JSONObject draft;
    /** A photo or a clip only this device has so far. */
    private JSONObject ownMedia;
    /** What was chosen before the server's first answer: put over the look it has. */
    private final ArrayList<Change> early = new ArrayList<>();
    private boolean isLoading, isSaving, isSaveWaiting, isUploading, isBusy, isGone;
    /** Ends the wait for a payment when another one starts or the screen goes. */
    private int paymentWait;
    private LinearLayout top;
    private AstraPlusCard card;
    private ButtonWithCounterView month, year;

    private static JSONObject showcase() {
        return AstraBot.json("name", AstraPlusArt.array(AstraPlusArt.NAME_COLORS[1]), "badge", "plus", "frame", "neon", "background", "night", "effect", "stars");
    }

    @Override
    public boolean onFragmentCreate() {
        // Before the first purchase the screen shows what there is to buy.
        JSONObject own = AstraPlus.look(currentAccount, AstraBot.userId(currentAccount));
        draft = own == null ? showcase() : AstraPlusArt.copy(own);
        load();
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        isGone = true;
        paymentWait++;
        super.onFragmentDestroy();
    }

    @Override
    protected CharSequence getTitle() {
        return "AstraGram Plus";
    }

    private void load() {
        if (AstraBot.isLinked(currentAccount) && !isLoading) {
            isLoading = true;
            request(new JSONObject(), (state, object, status) -> {
                isLoading = false;
                if (state != null) {
                    accept(state);
                } else if (this.state == null) {
                    AstraUI.toast(this, AstraStrings.plusFailed());
                }
            });
        }
    }

    private void request(JSONObject body, AstraPlus.StateCallback callback) {
        AstraPlus.request(currentAccount, body, (state, object, status) -> {
            if (!isGone) {
                callback.run(state, object, status);
            }
        });
    }

    private void accept(AstraPlus.State next) {
        boolean isFirst = state == null, wasActive = isActive();
        state = next;
        JSONObject worn = next.look();
        if (isFirst && (ownMedia == null || next.isActive)) {
            // What the account really wears, also after Plus has ended; the showcase only for one that never had a look.
            if (next.isActive || worn.length() > 0) {
                draft = worn;
                for (Change change : early) {
                    tryOn(change);
                }
            }
            if (next.isActive && !early.isEmpty()) {
                save();
                upload();
            }
            early.clear();
        } else if (next.isActive && !wasActive) {
            // What was tried on before is worn now.
            if (worn.has("number")) {
                try {
                    draft.put("number", worn.get("number"));
                } catch (JSONException e) {
                    FileLog.e(e);
                }
            }
            save();
            upload();
        }
        update();
    }

    private boolean isActive() {
        return state != null && state.isActive;
    }

    // Changes.

    private interface Change {
        void run(JSONObject look) throws JSONException;
    }

    private void tryOn(Change change) {
        if (state == null) {
            early.add(change);
        }
        try {
            change.run(draft);
        } catch (JSONException e) {
            FileLog.e(e);
        }
        if (!isGone) {
            update();
        }
    }

    private void change(Change change) {
        tryOn(change);
        saveIfActive();
    }

    private void saveIfActive() {
        if (isActive()) {
            save();
        } else if (state == null) {
            load();
        }
    }

    private void changeLayout(String[] words) {
        change(look -> {
            JSONObject layout = new JSONObject();
            for (int i = 0; i < words.length; i++) {
                if (words[i] != null) {
                    layout.put(AstraPlusArt.LAYOUT_KEYS[i], words[i]);
                }
            }
            if (layout.length() == 0) {
                look.remove("layout");
            } else {
                look.put("layout", layout);
            }
        });
    }

    private String[] layout() {
        JSONObject layout = draft.optJSONObject("layout");
        String[] result = new String[AstraPlusArt.LAYOUT_KEYS.length];
        for (int i = 0; i < result.length; i++) {
            result[i] = AstraPlusArt.string(layout, AstraPlusArt.LAYOUT_KEYS[i]);
        }
        return result;
    }

    /** One save at a time, so that an older look cannot land after a newer one. */
    private void save() {
        if (isSaving) {
            isSaveWaiting = true;
            return;
        }
        isSaving = true;
        JSONObject look = new JSONObject(), body = new JSONObject();
        try {
            for (String key : new String[]{"name", "badge", "frame", "background", "tint", "effect"}) {
                if (draft.has(key)) {
                    look.put(key, draft.get(key));
                }
            }
            // Always there, so that the server tells the usual layout from an older app, which knows of none.
            JSONObject layout = draft.optJSONObject("layout");
            look.put("layout", layout == null ? new JSONObject() : layout);
            body.put("look", look);
            JSONObject media = draft.optJSONObject("media");
            if (media != null) {
                body.put("crop", AstraBot.json("id", media.optString("id"), "zoom", media.optInt("zoom", THOUSAND[0]), "x", media.optInt("x", THOUSAND[1]), "y", media.optInt("y", THOUSAND[2])));
            } else {
                body.put("media", false);
            }
        } catch (JSONException e) {
            FileLog.e(e);
        }
        // Also after the screen is closed: the last change made on it must get to the server.
        AstraPlus.request(currentAccount, body, (next, object, status) -> {
            isSaving = false;
            if (isSaveWaiting) {
                isSaveWaiting = false;
                save();
            } else if (isGone) {
                return;
            } else if (next != null) {
                accept(next);
            } else {
                AstraUI.toast(this, AstraStrings.plusFailed());
                if (state != null) {
                    // Back to what others really see.
                    draft = state.look();
                    if (ownMedia != null) {
                        tryOn(worn -> wear(worn, ownMedia));
                    }
                    update();
                }
            }
        });
    }

    private static void wear(JSONObject look, JSONObject media) throws JSONException {
        look.put("media", media);
        look.remove("background");
        look.remove("tint");
    }

    // A photo or a clip.

    private void pickMedia() {
        try {
            startActivityForResult(new Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/*", "video/*"}), REQUEST_MEDIA);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    @Override
    public void onActivityResultFragment(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_MEDIA || resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
            return;
        }
        AstraUI.toast(this, AstraStrings.plusMediaPreparing());
        AstraPlusMedia.make(data.getData(), media -> {
            if (isGone) {
                return;
            }
            if (media == null) {
                AstraUI.toast(this, AstraStrings.plusMediaUnreadable());
                return;
            }
            crop(media, () -> {
                ownMedia = media;
                tryOn(look -> wear(look, media));
                upload();
            });
        });
    }

    private void upload() {
        JSONObject media = ownMedia;
        if (!isActive() || isUploading || media == null) {
            return;
        }
        isUploading = true;
        String sent = place(media);
        AstraPlusMedia.upload(currentAccount, media, (object, status) -> {
            isUploading = false;
            if (ownMedia != null && isSame(ownMedia, media)) {
                ownMedia = null;
            }
            JSONObject shown = draft.optJSONObject("media");
            boolean isWanted = shown != null && isSame(shown, media), isMoved = false;
            AstraPlus.State next = AstraPlus.State.of(object);
            JSONObject uploaded = next == null ? null : next.look().optJSONObject("media");
            if (uploaded != null) {
                AstraPlusMedia.rename(media, uploaded);
                AstraPlus.apply(currentAccount, next);
                if (isWanted) {
                    // Moved while it was on its way.
                    isMoved = !place(shown).equals(sent);
                    for (int i = 0; isMoved && i < PLACE.length; i++) {
                        try {
                            uploaded.put(PLACE[i], shown.optInt(PLACE[i], THOUSAND[i]));
                        } catch (JSONException e) {
                            FileLog.e(e);
                        }
                    }
                    tryOn(look -> look.put("media", uploaded));
                }
                if (isGone) {
                    state = next;
                } else {
                    if (isWanted) {
                        AstraUI.done(this, AstraStrings.plusMediaDone());
                    }
                    accept(next);
                }
            } else if (isWanted && !isGone) {
                // Only the background goes back to what others see; the rest of what was chosen stays.
                JSONObject worn = state.look();
                tryOn(look -> {
                    for (String key : new String[]{"media", "background", "tint"}) {
                        if (worn.has(key)) {
                            look.put(key, worn.get(key));
                        } else {
                            look.remove(key);
                        }
                    }
                });
                AstraUI.toast(this, status == 429 ? AstraStrings.plusMediaLimit() : AstraStrings.plusFailed());
            }
            if (ownMedia != null) {
                upload();
            } else if (uploaded != null && (!isWanted || isMoved)) {
                save();
            }
        });
    }

    private static final String[] PLACE = {"zoom", "x", "y"};

    private static String place(JSONObject media) {
        return media.optInt("zoom", THOUSAND[0]) + "," + media.optInt("x", THOUSAND[1]) + "," + media.optInt("y", THOUSAND[2]);
    }

    private static boolean isSame(JSONObject media, JSONObject other) {
        return media.optString("id").equals(other.optString("id"));
    }

    /** The part of the background that shows, moved and pinched with the fingers. */
    private void crop(JSONObject media, Runnable done) {
        Context context = getParentActivity();
        if (context == null) {
            return;
        }
        Dialog dialog = new Dialog(context, android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        SeekBarView slider = new SeekBarView(context);
        CropView view = new CropView(context, media, slider);
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setFitsSystemWindows(true);
        layout.setBackgroundColor(0xff000000);
        TextView title = new TextView(context);
        title.setText(AstraStrings.plusMediaCrop());
        title.setTextColor(0xffffffff);
        title.setTextSize(17);
        title.setTypeface(AndroidUtilities.bold());
        title.setGravity(Gravity.CENTER);
        layout.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48));
        FrameLayout stage = new FrameLayout(context);
        stage.addView(view, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER));
        layout.addView(stage, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 0, 1f));
        TextView hint = new TextView(context);
        hint.setText(AstraStrings.plusMediaCropHint());
        hint.setTextColor(0x99ffffff);
        hint.setTextSize(14);
        hint.setGravity(Gravity.CENTER);
        layout.addView(hint, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 20, 16, 20, 10));
        slider.setColors(0x4dffffff, 0xffffffff);
        slider.setReportChanges(true);
        layout.addView(slider, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 38, 20, 0, 20, 12));
        LinearLayout buttons = new LinearLayout(context);
        ButtonWithCounterView cancel = new ButtonWithCounterView(context, false, null);
        cancel.setText(LocaleController.getString(R.string.Cancel), false);
        cancel.setTextColor(0xffffffff);
        cancel.setOnClickListener(v -> dialog.dismiss());
        buttons.addView(cancel, LayoutHelper.createLinear(0, 48, 1f, 0, 0, 6, 0));
        ButtonWithCounterView button = new ButtonWithCounterView(context, null);
        button.setText(LocaleController.getString(R.string.Done), false);
        button.setOnClickListener(v -> {
            try {
                media.put("zoom", Math.round(view.zoom * 1000)).put("x", Math.round(view.x * 1000)).put("y", Math.round(view.y * 1000));
            } catch (JSONException e) {
                FileLog.e(e);
            }
            dialog.dismiss();
            done.run();
        });
        buttons.addView(button, LayoutHelper.createLinear(0, 48, 1f, 6, 0, 0, 0));
        layout.addView(buttons, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 0, 16, 16));
        dialog.setContentView(layout);
        dialog.show();
    }

    /** The background in the shape of the own profile, with the place of its avatar. */
    private static class CropView extends View {
        private static final float MAX_ZOOM = 4;
        private final AstraPlusScene scene = new AstraPlusScene(this);
        private final ScaleGestureDetector pinch;
        private final SeekBarView slider;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        float zoom, x, y;
        private float lastX, lastY, focusX, focusY, shownScale = 1;
        private long lastTap;
        private boolean moved, isJump, isReady;

        CropView(Context context, JSONObject media, SeekBarView slider) {
            super(context);
            this.slider = slider;
            zoom = media.optInt("zoom", THOUSAND[0]) / 1000f;
            x = media.optInt("x", THOUSAND[1]) / 1000f;
            y = media.optInt("y", THOUSAND[2]) / 1000f;
            scene.set(AstraBot.json("media", media), false);
            pinch = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                @Override
                public boolean onScaleBegin(ScaleGestureDetector detector) {
                    focusX = detector.getFocusX();
                    focusY = detector.getFocusY();
                    moved = true;
                    return true;
                }

                @Override
                public boolean onScale(ScaleGestureDetector detector) {
                    float wasX = focusX, wasY = focusY;
                    focusX = detector.getFocusX();
                    focusY = detector.getFocusY();
                    change(zoom * detector.getScaleFactor(), wasX, wasY, focusX - wasX, focusY - wasY, true);
                    return true;
                }
            });
            slider.setDelegate(new SeekBarView.SeekBarViewDelegate() {
                @Override
                public void onSeekBarDrag(boolean stop, float progress) {
                    // Every step makes the picture larger by the same part of itself.
                    float min = minZoom();
                    change(min * (float) Math.pow(MAX_ZOOM / min, progress), getWidth() / 2f, getHeight() / 2f, 0, 0, false);
                }

                @Override
                public CharSequence getContentDescription() {
                    return AstraStrings.plusMediaCropZoom();
                }
            });
        }

        private float minZoom() {
            return Math.max(0.01f, scene.minZoom(getWidth(), getHeight()));
        }

        private float scale(float zoom) {
            return Math.max(getWidth() / (float) scene.contentWidth(), getHeight() / (float) scene.contentHeight()) * zoom;
        }

        /** Zooms with the point under the anchor staying there, and moves by the offset. */
        private void change(float next, float anchorX, float anchorY, float offsetX, float offsetY, boolean movesSlider) {
            if (scene.contentWidth() <= 0 || scene.contentHeight() <= 0 || getWidth() == 0) {
                return;
            }
            float before = scale(zoom);
            zoom = Math.max(minZoom(), Math.min(MAX_ZOOM, next));
            float after = scale(zoom), ratio = after / before;
            float left = (getWidth() - scene.contentWidth() * before) * x, top = (getHeight() - scene.contentHeight() * before) * y;
            x = position(anchorX - (anchorX - left) * ratio + offsetX, getWidth() - scene.contentWidth() * after, x);
            y = position(anchorY - (anchorY - top) * ratio + offsetY, getHeight() - scene.contentHeight() * after, y);
            scene.crop(zoom, x, y);
            if (movesSlider) {
                float min = minZoom();
                slider.setProgress(min >= MAX_ZOOM ? 0 : (float) (Math.log(zoom / min) / Math.log(MAX_ZOOM / min)));
            }
        }

        /** As long as the space: any position is the same. */
        private static float position(float start, float free, float current) {
            return Math.abs(free) < 0.5f ? current : Math.max(0, Math.min(1, start / free));
        }

        @Override
        protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
            float width = MeasureSpec.getSize(widthMeasureSpec), height = MeasureSpec.getSize(heightMeasureSpec);
            boolean isKnown = AstraPlusProfile.shownWidth > 0 && AstraPlusProfile.shownHeight > 0;
            float profileWidth = isKnown ? AstraPlusProfile.shownWidth : width, profileHeight = isKnown ? AstraPlusProfile.shownHeight : width * 0.95f;
            shownScale = Math.min(width / Math.max(1, profileWidth), height / Math.max(1, profileHeight));
            setMeasuredDimension((int) (profileWidth * shownScale), (int) (profileHeight * shownScale));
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
        public boolean onTouchEvent(MotionEvent event) {
            pinch.onTouchEvent(event);
            float px = event.getX(), py = event.getY();
            int action = event.getActionMasked();
            if (action == MotionEvent.ACTION_DOWN) {
                moved = isJump = false;
            } else if (action == MotionEvent.ACTION_POINTER_DOWN || action == MotionEvent.ACTION_POINTER_UP) {
                // The finger that stays is somewhere else.
                isJump = true;
            } else if (action == MotionEvent.ACTION_MOVE && event.getPointerCount() == 1) {
                if (!isJump) {
                    moved |= Math.hypot(px - lastX, py - lastY) > dp(2);
                    change(zoom, 0, 0, px - lastX, py - lastY, false);
                }
                isJump = false;
            } else if (action == MotionEvent.ACTION_UP && !moved) {
                if (event.getEventTime() - lastTap < 300) {
                    x = y = 0.5f;
                    change(1, getWidth() / 2f, getHeight() / 2f, 0, 0, true);
                }
                lastTap = event.getEventTime();
            }
            lastX = px;
            lastY = py;
            return true;
        }

        @Override
        protected void onDraw(Canvas canvas) {
            if (!isReady && scene.contentWidth() > 0) {
                isReady = true;
                post(() -> change(zoom, 0, 0, 0, 0, true));
            }
            canvas.save();
            canvas.clipRect(0, 0, getWidth(), getHeight());
            scene.draw(canvas, getWidth(), getHeight(), 1, false);
            float radius = AstraPlusProfile.shownRadius * shownScale;
            if (AstraPlusProfile.shownWidth > 0 && radius > 1) {
                float cx = AstraPlusProfile.shownX * shownScale, cy = AstraPlusProfile.shownY * shownScale;
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(0x59000000);
                canvas.drawCircle(cx, cy, radius, paint);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(dp(1));
                paint.setColor(0x80ffffff);
                canvas.drawCircle(cx, cy, radius, paint);
            }
            canvas.restore();
        }
    }

    // Payments.

    /** Telegram's own payment for the server's invoice. The server learns of it from Telegram, so it is asked until it knows. */
    private void buy(String kind) {
        if (!AstraBot.isLinked(currentAccount)) {
            connect();
            return;
        }
        if (isBusy) {
            return;
        }
        isBusy = true;
        AstraPlus.State before = state;
        request(AstraBot.json("buy", kind, "lang", AstraStrings.t("ru", "en")), (next, object, status) -> {
            isBusy = false;
            String link = object == null ? "" : object.optString("link");
            if (!link.startsWith("https://t.me/")) {
                // The server says why it does not sell.
                String message = object == null ? "" : object.optString("message");
                AstraUI.toast(this, message.isEmpty() ? AstraStrings.plusFailed() : message);
                if (status == 409) {
                    load();
                }
                return;
            }
            if (next != null) {
                accept(next);
            }
            Browser.openUrl(getParentActivity(), link);
            waitForPayment(++paymentWait, next == null ? before : next, 0);
        });
    }

    private void waitForPayment(int id, AstraPlus.State before, int attempt) {
        // About three minutes; opening the screen again asks too.
        if (attempt >= 60) {
            return;
        }
        AndroidUtilities.runOnUIThread(() -> {
            if (paymentWait != id) {
                return;
            }
            request(new JSONObject(), (next, object, status) -> {
                if (paymentWait != id) {
                    return;
                }
                if (next != null && next.isActive && (before == null || !before.isActive || next.isForever != before.isForever || next.until != before.until)) {
                    paymentWait++;
                    accept(next);
                    AstraUI.done(this, AstraStrings.plusBought());
                } else {
                    waitForPayment(id, before, attempt + 1);
                }
            });
        }, 3000);
    }

    private void confirm(String title, String text, boolean destructive, JSONObject body, String done) {
        AstraUI.confirm(getParentActivity(), title, text, title, destructive, () -> {
            if (isBusy) {
                return;
            }
            isBusy = true;
            request(body, (next, object, status) -> {
                isBusy = false;
                if (next != null) {
                    accept(next);
                    AstraUI.done(this, done);
                    return;
                }
                String message = object == null ? "" : object.optString("message");
                AstraUI.toast(this, message.isEmpty() ? AstraStrings.plusFailed() : message);
                if (status == 409) {
                    load();
                }
            });
        });
    }

    private void connect() {
        AstraPlus.connect(this, () -> {
            load();
            update();
        });
    }

    // The screen.

    private String date(long timestamp) {
        return LocaleController.getInstance().getFormatterYear().format(timestamp * 1000);
    }

    private View top(Context context) {
        if (top == null) {
            top = bare(new LinearLayout(context));
            top.setOrientation(LinearLayout.VERTICAL);
            top.setPadding(0, dp(12), 0, dp(12));
            card = new AstraPlusCard(context, currentAccount);
            top.addView(card, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            year = new ButtonWithCounterView(context, getResourceProvider());
            year.setOnClickListener(v -> buy("year"));
            top.addView(year, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 0, 12, 0, 0));
            month = new ButtonWithCounterView(context, false, getResourceProvider());
            month.setOnClickListener(v -> buy("month"));
            top.addView(month, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 0, 8, 0, 0));
        }
        year.setVisibility(state != null && state.canBuyYear() ? View.VISIBLE : View.GONE);
        month.setVisibility(state != null && state.canBuyMonth() ? View.VISIBLE : View.GONE);
        if (state != null) {
            year.setText(AstraStrings.t("12 месяцев · " + state.year + " ⭐️", "12 months · " + state.year + " ⭐️"), false);
            month.setText(AstraStrings.t("Месяц · " + state.month + " ⭐️", "Month · " + state.month + " ⭐️"), false);
        }
        card.set(draft);
        return top;
    }

    private String about() {
        String about = AstraStrings.plusAbout();
        if (state != null) {
            if (state.isActive) {
                String until = date(state.until), payment = date(state.nextPayment);
                if (state.isForever) {
                    about = AstraStrings.plusActiveForever();
                } else if (state.renews && state.nextPayment > 0 && state.until > state.nextPayment + 86400) {
                    about = AstraStrings.t("Plus включён до " + until + ", вместе с подарком. Следующее списание " + payment + ". Оформление видят все с AstraGram.", "Plus is on until " + until + ", with the gift. The next payment is on " + payment + ". Everyone with AstraGram sees your look.");
                } else if (state.renews) {
                    about = AstraStrings.t("Plus включён, следующее списание " + until + ". Оформление видят все с AstraGram.", "Plus is on, the next payment is on " + until + ". Everyone with AstraGram sees your look.");
                } else {
                    about = AstraStrings.t("Plus включён до " + until + ", сам не продлится.", "Plus is on until " + until + " and does not renew by itself.");
                }
            } else if (!state.isOnSale) {
                about = AstraStrings.plusNotOnSale();
            }
            if (state.canBuyYear() && state.early > 0) {
                about += "\n\n" + AstraStrings.t("12 месяцев стоят " + state.year + " ⭐️ для первых 50 покупателей, потом " + state.yearLater + " ⭐️. Осталось мест: " + state.early + ".", "12 months are " + state.year + " ⭐️ for the first 50 buyers, then " + state.yearLater + " ⭐️. Places left: " + state.early + ".");
            }
        } else if (AstraBot.isLinked(currentAccount)) {
            about += "\n\n" + AstraStrings.plusLoading();
        }
        return about + "\n\n" + AstraStrings.plusTalk();
    }

    @Override
    protected void rows() {
        items.add(UItem.asCustomShadow(1, top(getContext())));
        footer(about());
        if (state != null && state.isOnSale) {
            button(R.drawable.msg_gift_premium, AstraStrings.plusGift(), "", () -> AstraPlusGift.pick(this));
            footer(null);
        }

        String[] layout = layout();
        header(AstraStrings.plusLayoutHeader());
        int template = -1;
        for (int i = 0; i < AstraPlusArt.TEMPLATES.length; i++) {
            if (Arrays.equals(AstraPlusArt.TEMPLATES[i], layout)) {
                template = i;
            }
        }
        int current = template;
        String[] templates = new String[AstraPlusArt.TEMPLATES.length];
        for (int i = 0; i < templates.length; i++) {
            templates[i] = AstraPlusArt.templateTitle(i);
        }
        button(AstraStrings.plusTemplates(), current < 0 ? AstraStrings.plusOwnLayout() : templates[current], () -> AstraUI.choose(getParentActivity(), AstraStrings.plusTemplates(), templates, current, index -> changeLayout(AstraPlusArt.TEMPLATES[index].clone())));
        String[] titles = {AstraStrings.plusAvatarTitle(), AstraStrings.plusGiftsPlaceTitle(), AstraStrings.plusSideTitle(), AstraStrings.plusFontTitle(), AstraStrings.plusEntranceTitle()};
        for (int i = 0; i < titles.length; i++) {
            int part = i;
            String key = AstraPlusArt.LAYOUT_KEYS[i];
            // A name stands on a side only without the avatar.
            if (key.equals("name") && !"none".equals(layout[0])) {
                continue;
            }
            String[] values = AstraPlusArt.layoutValues(key), names = AstraPlusArt.layoutTitles(key);
            int selected = Math.max(0, AstraPlusArt.index(values, layout[i]));
            button(titles[i], names[selected], () -> AstraUI.choose(getParentActivity(), titles[part], names, selected, index -> {
                String[] next = layout();
                next[part] = values[index];
                changeLayout(next);
            }));
        }
        footer(AstraStrings.plusLayoutHint());

        header(AstraStrings.plusLookHeader());
        check(AstraStrings.plusBadge(), "plus".equals(draft.optString("badge")), () -> change(look -> {
            if ("plus".equals(look.optString("badge"))) {
                look.remove("badge");
            } else {
                look.put("badge", "plus");
            }
        }));
        nameRow();
        presetRow("frame", AstraStrings.plusFrame(), AstraPlusArt.FRAMES, AstraPlusArt::frameTitle, i -> AstraPlusSample.ring(AstraPlusArt.FRAME_COLORS[i]));
        backgroundRow();
        presetRow("effect", AstraStrings.plusEffect(), AstraParticles.NAMES, i -> AstraParticles.title(AstraParticles.SNOW + i), i -> AstraPlusSample.effect(AstraParticles.SNOW + i));
        long number = draft.optLong("number");
        button(AstraStrings.plusNumber(), number > 0 ? "№" + number : AstraStrings.plusNone(), this::pickNumber);
        footer(AstraStrings.plusMediaHint() + "\n\n" + AstraStrings.plusNumberHint());

        if (!AstraBot.isLinked(currentAccount)) {
            button(AstraStrings.moneyConnect(), this::connect);
        }
        button(AstraStrings.plusTerms(), () -> Browser.openUrl(getParentActivity(), "https://t.me/" + AstraBot.username() + "?text=/terms"));
        ArrayList<String> notes = new ArrayList<>();
        if (state != null) {
            if (state.isActive && !state.isForever && state.renews) {
                button(AstraStrings.plusCancel(), () -> confirm(AstraStrings.plusCancel(), state.nextPayment > 0 && state.until > state.nextPayment + 86400 ? AstraStrings.plusCancelTextGifted() : AstraStrings.plusCancelText(), false, AstraBot.json("cancel", true), AstraStrings.plusCanceled()));
            }
            if (state.refund > 0) {
                String title = state.isRefundOfGift ? AstraStrings.t("Вернуть " + state.refund + " ⭐️ за подарок", "Refund " + state.refund + " ⭐️ for the Gift") : AstraStrings.t("Вернуть " + state.refund + " ⭐️", "Refund " + state.refund + " ⭐️");
                button(title, () -> confirm(title, state.isRefundOfGift ? AstraStrings.plusRefundGiftText() : AstraStrings.plusRefundText(), true, AstraBot.json("refund", true, "refundId", state.object.optLong("refundId"), "lang", AstraStrings.t("ru", "en")), AstraStrings.plusRefunded())).red();
            }
            if (state.canBuyYear()) {
                notes.add(AstraStrings.plusPaymentHint());
            }
            if (state.giftsPaidFrom > 0) {
                String from = date(state.giftsPaidFrom);
                notes.add(state.isActive ? AstraStrings.plusGiftsActive() : AstraStrings.t("С " + from + " без Plus другие видят один ваш подарок AstraGram: первый закреплённый. С Plus видят все. Сами вы видите свои подарки всегда.", "From " + from + " others see one of your AstraGram gifts without Plus: the first pinned one. With Plus they see all. You always see your own gifts."));
            }
        }
        notes.add(AstraStrings.plusOthersFree());
        footer(android.text.TextUtils.join("\n\n", notes));
    }

    private interface Title {
        String of(int index);
    }

    private interface Sample {
        Drawable of(int index);
    }

    private void presetRow(String key, String title, String[] words, Title titles, Sample sample) {
        String[] names = new String[words.length + 1];
        names[0] = AstraStrings.plusNone();
        Drawable[] samples = new Drawable[names.length];
        for (int i = 0; i < words.length; i++) {
            names[i + 1] = titles.of(i);
            samples[i + 1] = sample.of(i);
        }
        int selected = AstraPlusArt.index(words, AstraPlusArt.string(draft, key)) + 1;
        button(title, names[selected], () -> AstraUI.choose(getParentActivity(), title, names, samples, selected, index -> change(look -> {
            if (index == 0) {
                look.remove(key);
            } else {
                look.put(key, words[index - 1]);
            }
        })));
    }

    private void nameRow() {
        int count = AstraPlusArt.NAMES.length, index = AstraPlusArt.nameIndex(draft);
        JSONArray name = draft.optJSONArray("name");
        String[] names = new String[count + 2];
        names[0] = AstraStrings.plusNone();
        Drawable[] samples = new Drawable[names.length];
        for (int i = 0; i < count; i++) {
            names[i + 1] = AstraPlusArt.nameTitle(i);
            samples[i + 1] = AstraPlusSample.circle(AstraPlusArt.NAME_COLORS[i]);
        }
        if (name != null && name.length() > 1 && index < 0) {
            samples[count + 1] = AstraPlusSample.circle(name.optInt(0), name.optInt(1));
        }
        names[count + 1] = AstraStrings.plusOwnColor();
        int selected = name == null ? 0 : index < 0 ? count + 1 : index + 1;
        button(AstraStrings.plusName(), selected > count ? AstraStrings.plusOwnColors() : names[selected], () -> AstraUI.choose(getParentActivity(), AstraStrings.plusName(), names, samples, selected, picked -> {
            if (picked > count) {
                pickColor(name == null ? 0xff6fb5 : name.optInt(0), color -> tryOn(look -> look.put("name", AstraPlusArt.ownName(color))));
            } else {
                change(look -> {
                    if (picked == 0) {
                        look.remove("name");
                    } else {
                        look.put("name", AstraPlusArt.array(AstraPlusArt.NAME_COLORS[picked - 1]));
                    }
                });
            }
        }));
    }

    private void backgroundRow() {
        JSONObject media = draft.optJSONObject("media");
        boolean hasTint = media == null && draft.has("tint"), isBlack = hasTint && draft.optInt("tint") == 0;
        int preset = media != null || hasTint ? -1 : AstraPlusArt.index(AstraPlusArt.BACKGROUNDS, AstraPlusArt.string(draft, "background"));
        ArrayList<String> names = new ArrayList<>(Arrays.asList(AstraStrings.plusNone(), AstraStrings.plusMedia(), AstraStrings.plusOwnColor(), AstraStrings.plusBackgroundBlack()));
        for (int i = 0; i < AstraPlusArt.BACKGROUNDS.length; i++) {
            names.add(AstraPlusArt.backgroundTitle(i));
        }
        if (media != null) {
            names.add(AstraStrings.plusMediaCrop());
        }
        Drawable[] samples = new Drawable[names.size()];
        if (media != null) {
            samples[1] = AstraPlusSample.circle(media.optInt("color"));
        } else if (hasTint && !isBlack) {
            samples[2] = AstraPlusSample.circle(draft.optInt("tint"));
        }
        samples[3] = AstraPlusSample.circle(0);
        for (int i = 0; i < AstraPlusArt.BACKGROUNDS.length; i++) {
            samples[4 + i] = AstraPlusSample.circle(AstraPlusArt.BACKGROUND_COLORS[i]);
        }
        int selected = media != null ? 1 : isBlack ? 3 : hasTint ? 2 : preset < 0 ? 0 : 4 + preset;
        String value = media != null ? "photo".equals(media.optString("kind")) ? AstraStrings.plusMediaPhoto() : AstraStrings.plusMediaVideo() : names.get(selected);
        button(AstraStrings.plusBackground(), value, () -> AstraUI.choose(getParentActivity(), AstraStrings.plusBackground(), names.toArray(new String[0]), samples, selected, picked -> {
            if (picked == 1) {
                pickMedia();
            } else if (picked == 2) {
                pickColor(hasTint ? draft.optInt("tint") : 0x5a4fc4, color -> tryOn(look -> {
                    look.put("tint", color);
                    look.remove("background");
                    look.remove("media");
                }));
            } else if (picked >= 4 + AstraPlusArt.BACKGROUNDS.length) {
                JSONObject next = AstraPlusArt.copy(media);
                crop(next, () -> {
                    if (ownMedia != null && ownMedia.optString("id").equals(next.optString("id"))) {
                        ownMedia = next;
                    }
                    change(look -> look.put("media", next));
                });
            } else {
                change(look -> {
                    look.remove("media");
                    look.remove("tint");
                    look.remove("background");
                    if (picked == 3) {
                        look.put("tint", 0);
                    } else if (picked > 3) {
                        look.put("background", AstraPlusArt.BACKGROUNDS[picked - 4]);
                    }
                });
            }
        }));
    }

    private interface ColorCallback {
        void run(int color);
    }

    private void pickColor(int current, ColorCallback changed) {
        ColorPickerBottomSheet sheet = new ColorPickerBottomSheet(getParentActivity(), null);
        sheet.setColor(0xff000000 | current);
        sheet.setColorListener(color -> changed.run(color & 0xffffff));
        sheet.setOnDismissListener(d -> saveIfActive());
        sheet.show();
    }

    private void pickNumber() {
        if (!isActive()) {
            AstraUI.toast(this, AstraStrings.plusNumberNeeds());
            return;
        }
        AstraUI.inputNumber(getParentActivity(), AstraStrings.plusNumber(), AstraStrings.plusNumberHint(), draft.optLong("number"), text -> {
            long number;
            try {
                number = Long.parseLong(text.trim());
            } catch (NumberFormatException e) {
                return;
            }
            if (number <= 0 || number > AstraPlus.MAX_NUMBER) {
                AstraUI.toast(this, AstraStrings.t("Введите число от 1 до 999999", "Enter a number from 1 to 999999"));
                return;
            }
            request(AstraBot.json("number", number), (next, object, status) -> {
                if (next == null) {
                    AstraUI.toast(this, status == 409 ? AstraStrings.plusNumberTaken() : AstraStrings.plusFailed());
                    return;
                }
                tryOn(look -> look.put("number", next.look().optLong("number")));
                accept(next);
                AstraUI.done(this, AstraStrings.plusNumber() + ": №" + number);
            });
        });
    }
}
