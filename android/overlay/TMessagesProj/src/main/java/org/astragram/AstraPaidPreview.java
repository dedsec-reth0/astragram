package org.astragram;

import android.app.Dialog;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.text.TextUtils;
import android.util.LruCache;
import android.view.GestureDetector;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ImageLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;

import java.util.ArrayList;

/**
 * The small preview that Telegram sends with a paid photo or video, shown clearly and larger instead of under the
 * sparkles. Only that preview: the original comes after the payment, as always.
 */
public class AstraPaidPreview {
    /** In a chat, where up to ten are made at once while it scrolls, and opened. */
    private static final int CHAT_SIDE = 360, SIDE = 720;
    private static final LruCache<TLRPC.PhotoSize, Bitmap> cache = new LruCache<TLRPC.PhotoSize, Bitmap>(16 * 1024) {
        @Override
        protected int sizeOf(TLRPC.PhotoSize key, Bitmap value) {
            return value.getByteCount() / 1024;
        }
    };

    /** The preview itself, null when the media has none or the chat hides it for another reason. */
    public static Bitmap bitmap(TLGen_MessageExtendedMedia media, MessageObject message) {
        return bitmap(media, message, CHAT_SIDE);
    }

    private static Bitmap bitmap(TLGen_MessageExtendedMedia media, MessageObject message, int side) {
        if (!(media instanceof TLGen_MessageExtendedMedia_messageExtendedMediaPreview) || message == null || message.isRepostPreview || AstraRemoteConfig.isOff("paidPreview")) {
            return null;
        }
        if (message.messageOwner.noforwards || AstraCopy.isProtected(message.currentAccount, message.getDialogId()) || message.messageOwner.media.spoiler || message.isSensitive() || message.isSecretMedia()) {
            return null;
        }
        TLRPC.PhotoSize size = ((TLGen_MessageExtendedMedia_messageExtendedMediaPreview) media).thumb;
        if (!(size instanceof TLRPC.TL_photoStrippedSize) || size.bytes == null || size.bytes.length < 3) {
            return null;
        }
        Bitmap result = side == CHAT_SIDE ? cache.get(size) : null;
        if (result == null) {
            Bitmap small = ImageLoader.getStrippedPhotoBitmap(size.bytes, "");
            if (small == null || small.getWidth() < 2) {
                return null;
            }
            // By halves: one step from 40 pixels to 720 shows the pixels.
            float scale = (float) side / Math.max(small.getWidth(), small.getHeight());
            result = small;
            while (scale > 1) {
                float step = Math.min(2, scale);
                result = Bitmap.createScaledBitmap(result, Math.max(1, Math.round(result.getWidth() * step)), Math.max(1, Math.round(result.getHeight() * step)), true);
                scale /= step;
            }
            if (side == CHAT_SIDE) {
                cache.put(size, result);
            }
        }
        return result;
    }

    private static String title(TLGen_MessageExtendedMedia_messageExtendedMediaPreview media) {
        boolean video = (media.flags & 4) != 0;
        if (!video) {
            return AstraStrings.t("Превью фото", "Photo preview");
        }
        return AstraStrings.t("Превью видео", "Video preview") + (media.video_duration > 0 ? " · " + AndroidUtilities.formatShortDuration(media.video_duration) : "");
    }

    /** Opens the previews of the message, `selected` first. */
    public static void open(Context context, MessageObject message, TLGen_MessageExtendedMedia selected) {
        ArrayList<TLGen_MessageExtendedMedia_messageExtendedMediaPreview> items = new ArrayList<>();
        for (TLGen_MessageExtendedMedia media : ((TLRPC.TL_messageMediaPaidMedia) message.messageOwner.media).extended_media) {
            if (bitmap(media, message) != null) {
                items.add((TLGen_MessageExtendedMedia_messageExtendedMediaPreview) media);
            }
        }
        int index = items.indexOf(selected);
        if (index >= 0) {
            new Viewer(context, message, items, index).show();
        }
    }

    private static class Viewer extends Dialog {
        private final MessageObject message;
        private final ArrayList<TLGen_MessageExtendedMedia_messageExtendedMediaPreview> items;
        private int index;
        private final Picture picture;
        private final TextView caption;

        Viewer(Context context, MessageObject message, ArrayList<TLGen_MessageExtendedMedia_messageExtendedMediaPreview> items, int index) {
            super(context, android.R.style.Theme_Black_NoTitleBar);
            this.message = message;
            this.items = items;
            this.index = index;
            Window window = getWindow();
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT);
            if (!AstraConfig.allowScreenshots) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            }
            FrameLayout frame = new FrameLayout(context);
            frame.setBackgroundColor(0xFF000000);
            picture = new Picture(context);
            frame.addView(picture, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT, Gravity.FILL, 0, 64, 0, 96));
            caption = new TextView(context);
            caption.setTextColor(0xFFFFFFFF);
            caption.setTextSize(15);
            caption.setGravity(Gravity.CENTER);
            frame.addView(caption, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.BOTTOM, 16, 0, 16, 40));
            ImageView close = new ImageView(context);
            close.setImageResource(R.drawable.ic_close_white);
            close.setScaleType(ImageView.ScaleType.CENTER);
            close.setBackground(Theme.createSimpleSelectorCircleDrawable(AndroidUtilities.dp(44), 0xD92E2E2E, 0xFF505050));
            close.setContentDescription(AstraStrings.t("Закрыть", "Close"));
            close.setOnClickListener(v -> dismiss());
            frame.addView(close, LayoutHelper.createFrame(44, 44, Gravity.TOP | Gravity.RIGHT, 0, 40, 12, 0));
            setContentView(frame);
            showItem();
        }

        private void showItem() {
            picture.set(bitmap(items.get(index), message, SIDE), items.get(index));
            String title = title(items.get(index));
            if (items.size() > 1) {
                title += "   ·   " + (index + 1) + " / " + items.size();
            }
            caption.setText(TextUtils.concat(title, "\n", AstraStrings.t("Оригинал доступен после оплаты", "Original available after payment")));
        }

        private class Picture extends View {
            private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            private final RectF rect = new RectF();
            private final ScaleGestureDetector scales;
            private final GestureDetector gestures;
            private Bitmap image;
            private float ratio = 1;
            private float zoom = 1, dx, dy;

            Picture(Context context) {
                super(context);
                scales = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                    @Override
                    public boolean onScale(ScaleGestureDetector detector) {
                        zoomTo(zoom * detector.getScaleFactor(), detector.getFocusX(), detector.getFocusY());
                        return true;
                    }
                });
                gestures = new GestureDetector(context, new GestureDetector.SimpleOnGestureListener() {
                    @Override
                    public boolean onDown(MotionEvent e) {
                        return true;
                    }

                    @Override
                    public boolean onDoubleTap(MotionEvent e) {
                        zoomTo(zoom > 1.01f ? 1 : 3, e.getX(), e.getY());
                        return true;
                    }

                    @Override
                    public boolean onScroll(MotionEvent from, MotionEvent to, float distanceX, float distanceY) {
                        if (zoom > 1.01f) {
                            dx -= distanceX;
                            dy -= distanceY;
                            bound();
                        }
                        return true;
                    }

                    @Override
                    public boolean onFling(MotionEvent from, MotionEvent to, float vx, float vy) {
                        if (zoom > 1.01f || scales.isInProgress()) {
                            return false;
                        }
                        if (Math.abs(vy) > Math.abs(vx)) {
                            if (vy > 0) {
                                dismiss();
                            }
                        } else {
                            int next = index + (vx < 0 ? 1 : -1);
                            if (next >= 0 && next < items.size()) {
                                index = next;
                                showItem();
                            }
                        }
                        return true;
                    }
                });
            }

            void set(Bitmap image, TLGen_MessageExtendedMedia_messageExtendedMediaPreview media) {
                this.image = image;
                ratio = media.w > 0 && media.h > 0 ? (float) media.w / media.h : (float) image.getWidth() / image.getHeight();
                zoom = 1;
                dx = dy = 0;
                invalidate();
            }

            private void zoomTo(float value, float x, float y) {
                float next = Math.max(1, Math.min(6, value));
                float k = next / zoom;
                float cx = getWidth() / 2f, cy = getHeight() / 2f;
                dx = (x - cx) * (1 - k) + dx * k;
                dy = (y - cy) * (1 - k) + dy * k;
                zoom = next;
                bound();
            }

            private float fitWidth() {
                return Math.min(getWidth(), getHeight() * ratio);
            }

            private void bound() {
                float x = Math.max(0, (fitWidth() * zoom - getWidth()) / 2), y = Math.max(0, (fitWidth() / ratio * zoom - getHeight()) / 2);
                dx = Math.max(-x, Math.min(x, dx));
                dy = Math.max(-y, Math.min(y, dy));
                invalidate();
            }

            @Override
            public boolean onTouchEvent(MotionEvent event) {
                scales.onTouchEvent(event);
                gestures.onTouchEvent(event);
                return true;
            }

            @Override
            protected void onDraw(Canvas canvas) {
                float w = fitWidth() * zoom, h = fitWidth() / ratio * zoom;
                float cx = getWidth() / 2f + dx, cy = getHeight() / 2f + dy;
                rect.set(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2);
                canvas.drawBitmap(image, null, rect, paint);
            }
        }
    }
}
