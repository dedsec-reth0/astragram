package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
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
    private boolean isSaving, isSaveWaiting, isUploading, isBusy, isGone;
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
        if (AstraBot.isLinked(currentAccount)) {
            request(new JSONObject(), (state, object, status) -> {
                if (state != null) {
                    accept(state);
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
        boolean bought = next.isActive && (state == null || !state.isActive);
        boolean wasShown = state != null;
        state = next;
        if (next.isActive && bought && !wasShown && next.look().length() > 0 && ownMedia == null) {
            draft = next.look();
        } else if (bought && wasShown) {
            // What was tried on before is worn now.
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
        try {
            change.run(draft);
        } catch (JSONException e) {
            FileLog.e(e);
        }
        update();
    }

    private void change(Change change) {
        tryOn(change);
        saveIfActive();
    }

    private void saveIfActive() {
        if (isActive()) {
            save();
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
        request(body, (next, object, status) -> {
            isSaving = false;
            if (isSaveWaiting) {
                isSaveWaiting = false;
                save();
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
        AstraPlusMedia.upload(currentAccount, media, (object, status) -> {
            if (isGone) {
                return;
            }
            isUploading = false;
            JSONObject shown = draft.optJSONObject("media");
            boolean isWanted = shown != null && shown.optString("id").equals(media.optString("id"));
            if (ownMedia == media) {
                ownMedia = null;
            }
            AstraPlus.State next = AstraPlus.State.of(object);
            JSONObject uploaded = next == null ? null : next.look().optJSONObject("media");
            if (uploaded != null) {
                AstraPlusMedia.rename(media, uploaded);
                if (isWanted) {
                    tryOn(look -> look.put("media", uploaded));
                    AstraUI.done(this, AstraStrings.plusMediaDone());
                }
                AstraPlus.apply(currentAccount, next);
                accept(next);
            } else if (isWanted) {
                draft = state.look();
                AstraUI.toast(this, status == 429 ? AstraStrings.plusMediaLimit() : AstraStrings.plusFailed());
                update();
            }
            if (ownMedia != null) {
                upload();
            } else if (!isWanted) {
                save();
            }
        });
    }

    /** The part of the background that shows, moved and pinched with the fingers. */
    private void crop(JSONObject media, Runnable done) {
        Context context = getParentActivity();
        if (context == null) {
            return;
        }
        Dialog dialog = new Dialog(context, android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        CropView view = new CropView(context, media);
        FrameLayout layout = new FrameLayout(context);
        layout.setFitsSystemWindows(true);
        layout.setBackgroundColor(0xff101014);
        LinearLayout column = new LinearLayout(context);
        column.setOrientation(LinearLayout.VERTICAL);
        column.addView(view, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 330));
        TextView hint = new TextView(context);
        hint.setText(AstraStrings.plusMediaCropHint());
        hint.setTextColor(0xb3ffffff);
        hint.setGravity(Gravity.CENTER);
        hint.setPadding(dp(24), dp(16), dp(24), 0);
        column.addView(hint);
        layout.addView(column, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER));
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
        layout.addView(button, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 48, Gravity.BOTTOM, 16, 0, 16, 16));
        dialog.setContentView(layout);
        dialog.show();
    }

    private static class CropView extends View {
        private final AstraPlusScene scene = new AstraPlusScene(this);
        private final ScaleGestureDetector pinch;
        float zoom, x, y;
        private float lastX, lastY;
        private long lastTap;
        private boolean moved;

        CropView(Context context, JSONObject media) {
            super(context);
            zoom = media.optInt("zoom", THOUSAND[0]) / 1000f;
            x = media.optInt("x", THOUSAND[1]) / 1000f;
            y = media.optInt("y", THOUSAND[2]) / 1000f;
            scene.set(AstraBot.json("media", media), false);
            pinch = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                @Override
                public boolean onScale(ScaleGestureDetector detector) {
                    zoom = Math.max(Math.max(0.2f, scene.minZoom(getWidth(), getHeight())), Math.min(4, zoom * detector.getScaleFactor()));
                    scene.crop(zoom, x, y);
                    return true;
                }
            });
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
            if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
                moved = false;
            } else if (event.getActionMasked() == MotionEvent.ACTION_MOVE && event.getPointerCount() == 1 && !pinch.isInProgress() && scene.contentWidth() > 0) {
                float scale = Math.max(getWidth() / (float) scene.contentWidth(), getHeight() / (float) scene.contentHeight()) * zoom;
                float freeX = getWidth() - scene.contentWidth() * scale, freeY = getHeight() - scene.contentHeight() * scale;
                moved |= Math.hypot(px - lastX, py - lastY) > dp(2);
                x = Math.abs(freeX) < 1 ? x : Math.max(0, Math.min(1, x + (px - lastX) / freeX));
                y = Math.abs(freeY) < 1 ? y : Math.max(0, Math.min(1, y + (py - lastY) / freeY));
                scene.crop(zoom, x, y);
            } else if (event.getActionMasked() == MotionEvent.ACTION_UP && !moved) {
                if (event.getEventTime() - lastTap < 300) {
                    zoom = 1;
                    x = y = 0.5f;
                    scene.crop(zoom, x, y);
                }
                lastTap = event.getEventTime();
            }
            lastX = px;
            lastY = py;
            return true;
        }

        @Override
        protected void onDraw(Canvas canvas) {
            scene.draw(canvas, getWidth(), getHeight(), 1, false);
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
            top = new LinearLayout(context);
            top.setOrientation(LinearLayout.VERTICAL);
            top.setPadding(dp(16), dp(12), dp(16), dp(12));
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
        items.add(UItem.asCustom(1, top(getContext())));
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
        presetRow("frame", AstraStrings.plusFrame(), AstraPlusArt.FRAMES, AstraPlusArt::frameTitle);
        backgroundRow();
        presetRow("effect", AstraStrings.plusEffect(), AstraParticles.NAMES, i -> AstraParticles.title(AstraParticles.SNOW + i));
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

    private void presetRow(String key, String title, String[] words, Title titles) {
        String[] names = new String[words.length + 1];
        names[0] = AstraStrings.plusNone();
        for (int i = 0; i < words.length; i++) {
            names[i + 1] = titles.of(i);
        }
        int selected = AstraPlusArt.index(words, AstraPlusArt.string(draft, key)) + 1;
        button(title, names[selected], () -> AstraUI.choose(getParentActivity(), title, names, selected, index -> change(look -> {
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
        for (int i = 0; i < count; i++) {
            names[i + 1] = AstraPlusArt.nameTitle(i);
        }
        names[count + 1] = AstraStrings.plusOwnColor();
        int selected = name == null ? 0 : index < 0 ? count + 1 : index + 1;
        button(AstraStrings.plusName(), selected > count ? AstraStrings.plusOwnColors() : names[selected], () -> AstraUI.choose(getParentActivity(), AstraStrings.plusName(), names, selected, picked -> {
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
        int selected = media != null ? 1 : isBlack ? 3 : hasTint ? 2 : preset < 0 ? 0 : 4 + preset;
        String value = media != null ? "photo".equals(media.optString("kind")) ? AstraStrings.plusMediaPhoto() : AstraStrings.plusMediaVideo() : names.get(selected);
        button(AstraStrings.plusBackground(), value, () -> AstraUI.choose(getParentActivity(), AstraStrings.plusBackground(), names.toArray(new String[0]), selected, picked -> {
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
