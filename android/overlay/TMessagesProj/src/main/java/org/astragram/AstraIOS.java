package org.astragram;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.util.SparseIntArray;
import android.view.View;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.ui.ActionBar.Theme;

import java.lang.reflect.Method;

import static org.telegram.messenger.AndroidUtilities.dp;
import static org.telegram.messenger.AndroidUtilities.dpf2;

/**
 * The look of AstraGram for iPhone: its font, colors, bars, rows and switches. The numbers are those of the iPhone app
 * (its PresentationTheme, ItemListUI, ChatListItem). The choice is read once, when the app starts: views keep what they
 * were made with, so half of the app in one look and half in the other is what a change on the fly would give.
 */
public class AstraIOS {
    private static Boolean on;

    public static boolean on() {
        if (on == null) {
            if (!AstraConfig.ready()) {
                return false; // too early to know
            }
            on = AstraConfig.iosLook;
        }
        return on;
    }

    // The font.

    /** iPhone's own font may not be shipped with other systems: this one is Inter (OFL), spaced as San Francisco is. */
    private static final String FONTS = "fonts/ios/";

    public static String font(String path) {
        if (!on() || path == null) {
            return path;
        }
        switch (path) {
            case "fonts/rmedium.ttf":
                return FONTS + "semibold.ttf";
            case "fonts/rextrabold.ttf":
            case "fonts/rcondensedbold.ttf":
                return FONTS + "bold.ttf";
            case "fonts/rmediumitalic.ttf":
                return FONTS + "semibolditalic.ttf";
            case "fonts/ritalic.ttf":
                return FONTS + "italic.ttf";
            default:
                return path;
        }
    }

    public static Typeface medium() {
        return AndroidUtilities.getTypeface(FONTS + "medium.ttf");
    }

    /** Text that asks for no font of its own gets this one: android/font.sh puts the calls into Telegram's files. */
    public static Typeface regular() {
        return on() ? AndroidUtilities.getTypeface(FONTS + "regular.ttf") : Typeface.DEFAULT;
    }

    /** The same where Telegram takes a font away from a view. */
    public static Typeface none() {
        return on() ? regular() : null;
    }

    /** The font of the views that do not name theirs, from the activity's theme. */
    public static void installFont(android.app.Activity activity) {
        if (on()) {
            activity.getTheme().applyStyle(org.telegram.messenger.R.style.AstraIosFont, true);
        }
    }

    // The colors.

    private static final int ACCENT = 0xff0088ff, GRAY = 0xff8e8e93, RED = 0xffff3b30, GREEN = 0xff34c759;

    /** Telegram's classic theme with the colors of the iPhone's one. */
    public static int[] classic(int[] c) {
        if (!on()) {
            return c;
        }
        int blue = c[Theme.key_telegram_color], text = c[Theme.key_telegram_color_text];
        for (int i = 0; i < c.length; i++) {
            if (c[i] == blue || c[i] == text) {
                c[i] = ACCENT;
            }
        }
        c[Theme.key_telegram_color_dialogsLogo] = Color.BLACK;
        set(c, Color.BLACK, Theme.key_windowBackgroundWhiteBlackText, Theme.key_dialogTextBlack, Theme.key_actionBarDefaultTitle, Theme.key_actionBarDefaultIcon,
            Theme.key_actionBarDefaultSearch, Theme.key_actionBarDefaultArchivedTitle, Theme.key_actionBarDefaultArchivedIcon, Theme.key_actionBarDefaultArchivedSearch,
            Theme.key_actionBarActionModeDefaultIcon, Theme.key_actionBarDefaultSubmenuItem, Theme.key_actionBarDefaultSubmenuItemIcon,
            Theme.key_chats_name, Theme.key_chats_nameArchived, Theme.key_glass_tabUnselected, Theme.key_dialogIcon);
        set(c, GRAY, Theme.key_windowBackgroundWhiteValueText, Theme.key_windowBackgroundWhiteGrayText, Theme.key_windowBackgroundWhiteGrayText2, Theme.key_windowBackgroundWhiteGrayText3,
            Theme.key_actionBarDefaultSubtitle, Theme.key_chats_message, Theme.key_chats_message_threeLines, Theme.key_chats_messageArchived, Theme.key_chats_date,
            Theme.key_actionBarDefaultSearchPlaceholder, Theme.key_actionBarDefaultArchivedSearchPlaceholder, Theme.key_dialogSearchHint, Theme.key_dialogSearchIcon,
            Theme.key_chat_messagePanelHint, Theme.key_dialogTextGray2, Theme.key_dialogTextGray3);
        set(c, ACCENT, Theme.key_glass_tabSelected, Theme.key_glass_tabSelectedText, Theme.key_windowBackgroundWhiteBlueText, Theme.key_windowBackgroundWhiteBlueText2,
            Theme.key_windowBackgroundWhiteBlueText3, Theme.key_windowBackgroundWhiteBlueText4, Theme.key_windowBackgroundWhiteBlueText5, Theme.key_windowBackgroundWhiteBlueText6,
            Theme.key_windowBackgroundWhiteBlueText7, Theme.key_windowBackgroundWhiteBlueButton, Theme.key_windowBackgroundWhiteBlueIcon, Theme.key_dialogTextBlue,
            Theme.key_dialogTextBlue2, Theme.key_dialogTextBlue4, Theme.key_dialogTextLink, Theme.key_chats_actionBackground, Theme.key_chats_actionPressedBackground,
            Theme.key_featuredStickers_addButton2, Theme.key_chats_tabUnreadActiveBackground, Theme.key_chat_messagePanelCursor, Theme.key_chats_verifiedBackground,
            Theme.key_chat_inForwardedNameText, Theme.key_chat_inReplyLine, Theme.key_chat_inPreviewLine, Theme.key_chat_inQuote, Theme.key_chat_inAudioTitleText, Theme.key_chat_inContactNameText);
        c[Theme.key_windowBackgroundWhiteBlueHeader] = 0xff6d6d72;
        c[Theme.key_windowBackgroundWhiteGrayText4] = 0xff6d6d72;
        c[Theme.key_windowBackgroundWhiteGrayText8] = 0xff6d6d72;
        c[Theme.key_windowBackgroundGray] = 0xffefeff4;
        c[Theme.key_graySection] = 0xfff7f7f7;
        c[Theme.key_graySectionText] = 0xff6d6d72;
        c[Theme.key_divider] = 0xffc8c7cc;
        set(c, RED, Theme.key_text_RedBold, Theme.key_text_RedRegular, Theme.key_fill_RedNormal, Theme.key_chats_sentError);
        set(c, 0xffe9e9ea, Theme.key_switchTrack, Theme.key_switch2Track, Theme.key_switchTrackBlue);
        set(c, GREEN, Theme.key_switchTrackChecked, Theme.key_switch2TrackChecked, Theme.key_switchTrackBlueChecked);
        c[Theme.key_chats_unreadCounterMuted] = 0xffb6b6bb;
        c[Theme.key_chats_pinnedOverlay] = 0xfff7f7f7 & 0x00ffffff | 0x08000000;
        c[Theme.key_chats_pinnedIcon] = 0xffb6b6bb;
        c[Theme.key_chats_muteIcon] = 0xffa7a7ad;
        c[Theme.key_chats_sentCheck] = c[Theme.key_chats_sentReadCheck] = 0xff21c004;
        c[Theme.key_chats_nameMessage] = c[Theme.key_chats_nameMessage_threeLines] = Color.BLACK;
        c[Theme.key_chats_secretIcon] = c[Theme.key_chats_secretName] = 0xff00b12c;
        c[Theme.key_chats_onlineCircle] = 0xff4cc91f;
        // The bubbles.
        c[Theme.key_chat_inBubbleSelected] = 0xffd9f4ff;
        set(c, 0xff77828c, Theme.key_chat_inTimeText, Theme.key_chat_inViews, Theme.key_chat_inSentClock);
        c[Theme.key_chat_messageLinkIn] = c[Theme.key_chat_messageLinkOut] = 0xff004bad;
        c[Theme.key_chat_outBubble] = 0xffe1ffc7;
        c[Theme.key_chat_outBubbleSelected] = 0xffbaff93;
        set(c, 0xcc008c09, Theme.key_chat_outTimeText, Theme.key_chat_outTimeSelectedText, Theme.key_chat_outViews, Theme.key_chat_outViewsSelected, Theme.key_chat_outAudioDurationText);
        set(c, 0xff19c700, Theme.key_chat_outSentCheck, Theme.key_chat_outSentCheckRead, Theme.key_chat_outSentCheckSelected, Theme.key_chat_outSentCheckReadSelected);
        set(c, 0xff00a700, Theme.key_chat_outReplyNameText, Theme.key_chat_outForwardedNameText, Theme.key_chat_outSiteNameText, Theme.key_chat_outViaBotNameText, Theme.key_chat_outPreviewInstantText, Theme.key_chat_outInstant);
        set(c, 0xff3fc33b, Theme.key_chat_outReplyLine, Theme.key_chat_outReplyLine2, Theme.key_chat_outPreviewLine, Theme.key_chat_outQuote, Theme.key_chat_outLoader, Theme.key_chat_outVoiceSeekbarFill, Theme.key_chat_outAudioSeekbarFill, Theme.key_chat_outContactBackground);
        set(c, 0xff93d987, Theme.key_chat_outVoiceSeekbar, Theme.key_chat_outAudioSeekbar);
        set(c, 0xffcacaca, Theme.key_chat_inVoiceSeekbar, Theme.key_chat_inAudioSeekbar);
        c[Theme.key_chat_messagePanelIcons] = Color.BLACK;
        return c;
    }

    /** The page of the chats: black in the dark theme, while the cards of the settings are gray. */
    public static int list() {
        return on() ? Theme.key_chats_menuBackground : Theme.key_windowBackgroundWhite;
    }

    private static void set(int[] c, int value, int... keys) {
        for (int key : keys) {
            c[key] = value;
        }
    }

    private static void set(SparseIntArray c, int value, int... keys) {
        for (int key : keys) {
            c.put(key, value);
        }
    }

    /** The two dark themes Telegram comes with, as the iPhone's tinted and black ones. */
    public static void dark(String asset, SparseIntArray c) {
        if (asset == null || !on()) {
            return;
        }
        boolean tinted = asset.equals("darkblue.attheme");
        if (!tinted && !asset.equals("night.attheme")) {
            return;
        }
        int page = tinted ? 0xff18232e : 0xff000000, card = tinted ? 0xff213040 : 0xff1c1c1d, gray = tinted ? 0xff899096 : 0xff98989e;
        int accent = tinted ? 0xff2ea6ff : 0xff3e88f7, line = tinted ? 0xff384657 : 0x8c545458;
        set(c, page, Theme.key_windowBackgroundGray, Theme.key_actionBarDefault, Theme.key_actionBarDefaultArchived, Theme.key_chats_menuBackground);
        set(c, card, Theme.key_windowBackgroundWhite, Theme.key_dialogBackground, Theme.key_actionBarDefaultSubmenuBackground, Theme.key_glass_targetMainTabs, Theme.key_glass_targetMainTopPanel);
        c.put(Theme.key_divider, line);
        set(c, Color.WHITE, Theme.key_windowBackgroundWhiteBlackText, Theme.key_chats_name, Theme.key_chats_nameMessage, Theme.key_chats_nameMessage_threeLines, Theme.key_glass_tabUnselected,
            Theme.key_chat_messagePanelIcons, Theme.key_telegram_color_dialogsLogo, Theme.key_dialogTextBlack);
        set(c, gray, Theme.key_windowBackgroundWhiteGrayText, Theme.key_windowBackgroundWhiteGrayText2, Theme.key_windowBackgroundWhiteGrayText3, Theme.key_windowBackgroundWhiteGrayText4,
            Theme.key_windowBackgroundWhiteGrayText8, Theme.key_windowBackgroundWhiteValueText, Theme.key_windowBackgroundWhiteBlueHeader, Theme.key_graySectionText, Theme.key_chats_message,
            Theme.key_chats_message_threeLines, Theme.key_chats_date, Theme.key_actionBarDefaultSubtitle);
        set(c, accent, Theme.key_telegram_color, Theme.key_telegram_color_text, Theme.key_windowBackgroundWhiteBlueText, Theme.key_windowBackgroundWhiteBlueText2, Theme.key_windowBackgroundWhiteBlueText4,
            Theme.key_windowBackgroundWhiteLinkText, Theme.key_featuredStickers_addButton, Theme.key_glass_tabSelected, Theme.key_glass_tabSelectedText, Theme.key_chats_unreadCounter,
            Theme.key_chats_sentCheck, Theme.key_chats_sentReadCheck, Theme.key_chats_actionBackground, Theme.key_chats_actionPressedBackground, Theme.key_dialogTextBlue2, Theme.key_dialogButton,
            Theme.key_chat_messagePanelSend, Theme.key_chat_messagePanelVoiceBackground);
        set(c, tinted ? 0xffff6767 : 0xffeb5545, Theme.key_text_RedBold, Theme.key_text_RedRegular, Theme.key_fill_RedNormal);
        set(c, tinted ? 0xff55606b : 0xff39393d, Theme.key_switchTrack, Theme.key_switch2Track, Theme.key_switchTrackBlue);
        set(c, 0xff30d158, Theme.key_switchTrackChecked, Theme.key_switch2TrackChecked, Theme.key_switchTrackBlueChecked);
        c.put(Theme.key_profile_tabSelectedText, Color.WHITE);
        c.put(Theme.key_chats_pinnedOverlay, 0x0fffffff);
        c.put(Theme.key_chats_onlineCircle, 0xff4cc91f);
        if (!tinted) {
            c.put(Theme.key_chat_inBubble, 0xff1d1d1d);
        }
    }

    // Drawing.

    private static final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private static final Path path = new Path();
    private static final RectF rect = new RectF();

    static {
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeCap(Paint.Cap.ROUND);
        line.setStrokeJoin(Paint.Join.ROUND);
    }

    public static final int SWITCH_WIDTH = 54, SWITCH_HEIGHT = 28;
    /** Room at the right of a row for the arrow that says a tap opens a page. */
    public static final int ARROW_SPACE = 17;

    /** The switch: a green capsule with a wide white handle. */
    public static void drawSwitch(Canvas canvas, View view, float progress, int track, int trackOn) {
        float w = dpf2(SWITCH_WIDTH), h = dpf2(SWITCH_HEIGHT), x = (view.getMeasuredWidth() - w) / 2f, y = (view.getMeasuredHeight() - h) / 2f;
        paint.setShader(null);
        paint.setColor(androidx.core.graphics.ColorUtils.blendARGB(track, trackOn, Math.max(0, Math.min(1, progress))));
        rect.set(x, y, x + w, y + h);
        canvas.drawRoundRect(rect, h / 2f, h / 2f, paint);
        float gap = dpf2(2), handle = dpf2(33), left = x + gap + (w - gap * 2 - handle) * progress;
        rect.set(left, y + gap, left + handle, y + h - gap);
        paint.setColor(Color.WHITE);
        paint.setShadowLayer(dpf2(2), 0, dpf2(0.66f), 0x26000000);
        canvas.drawRoundRect(rect, rect.height() / 2f, rect.height() / 2f, paint);
        paint.clearShadowLayer();
    }

    /** › at the right edge of a row, ‹ at the left one where the language is written from the right. */
    public static void drawArrow(Canvas canvas, View view, int rowHeight) {
        boolean rtl = LocaleController.isRTL;
        float x = rtl ? dpf2(20) : view.getMeasuredWidth() - dpf2(20), y = rowHeight / 2f, a = dpf2(5) * (rtl ? 1 : -1), b = dpf2(5);
        line.setColor(Theme.isCurrentThemeDark() ? 0x4dffffff : 0xffbab9be);
        line.setStrokeWidth(dpf2(2));
        path.rewind();
        path.moveTo(x + a, y - b);
        path.lineTo(x, y);
        path.lineTo(x + a, y + b);
        canvas.drawPath(path, line);
    }

    /** Draws the back button's ‹ centered at 0, 0. */
    public static void drawBack(Canvas canvas, Paint from) {
        float width = from.getStrokeWidth();
        Paint.Style style = from.getStyle();
        Paint.Join join = from.getStrokeJoin();
        Paint.Cap cap = from.getStrokeCap();
        from.setStyle(Paint.Style.STROKE);
        from.setStrokeCap(Paint.Cap.ROUND);
        from.setStrokeJoin(Paint.Join.ROUND);
        from.setStrokeWidth(dpf2(2.33f));
        path.rewind();
        path.moveTo(dpf2(3.5f), -dpf2(8.5f));
        path.lineTo(-dpf2(5), 0);
        path.lineTo(dpf2(3.5f), dpf2(8.5f));
        canvas.drawPath(path, from);
        from.setStrokeWidth(width);
        from.setStyle(style);
        from.setStrokeJoin(join);
        from.setStrokeCap(cap);
    }

    /** The corners of a menu. */
    public static int menuRadius() {
        return dp(on() ? 24 : 12);
    }

    public static int tabSelector() {
        return Theme.isCurrentThemeDark() ? 0x1fffffff : 0x12000000;
    }

    /** The icons of the bars, drawn with iPhone's line. */
    public static class Icon extends Back {
        public static final int SEARCH = 0, MORE = 1, COMPOSE = 2, CLIP = 3;
        private final int type;
        private final Path shape = new Path();

        public Icon(int type) {
            this.type = type;
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeJoin(Paint.Join.ROUND);
            paint.setStrokeWidth(dpf2(2));
            if (type == COMPOSE) {
                float d = dpf2(1);
                shape.moveTo(1.5f * d, -7.5f * d);
                shape.lineTo(-4.5f * d, -7.5f * d);
                shape.quadTo(-8.5f * d, -7.5f * d, -8.5f * d, -3.5f * d);
                shape.lineTo(-8.5f * d, 4.5f * d);
                shape.quadTo(-8.5f * d, 8.5f * d, -4.5f * d, 8.5f * d);
                shape.lineTo(3.5f * d, 8.5f * d);
                shape.quadTo(7.5f * d, 8.5f * d, 7.5f * d, 4.5f * d);
                shape.lineTo(7.5f * d, -1.5f * d);
                shape.moveTo(-1.8f * d, 1.8f * d);
                shape.lineTo(-1.2f * d, -1.2f * d);
                shape.lineTo(6.6f * d, -9f * d);
                shape.quadTo(7.8f * d, -10f * d, 9f * d, -9f * d);
                shape.quadTo(10f * d, -7.8f * d, 9f * d, -6.6f * d);
                shape.lineTo(1.2f * d, 1.2f * d);
                shape.close();
            }
            if (type == CLIP) { // the paper clip, turned as on the iPhone
                float d = dpf2(1);
                paint.setStrokeWidth(dpf2(1.8f));
                shape.moveTo(8.6f * d, -1.2f * d);
                shape.lineTo(1.2f * d, 6.2f * d);
                shape.cubicTo(-1.6f * d, 9f * d, -5.4f * d, 8.9f * d, -7.6f * d, 6.7f * d);
                shape.cubicTo(-9.8f * d, 4.5f * d, -9.9f * d, 0.7f * d, -7.1f * d, -2.1f * d);
                shape.lineTo(-0.3f * d, -8.9f * d);
                shape.cubicTo(1.5f * d, -10.7f * d, 4f * d, -10.6f * d, 5.5f * d, -9.1f * d);
                shape.cubicTo(7f * d, -7.6f * d, 7.1f * d, -5.1f * d, 5.3f * d, -3.3f * d);
                shape.lineTo(-1.4f * d, 3.4f * d);
                shape.cubicTo(-2.4f * d, 4.4f * d, -3.6f * d, 4.3f * d, -4.3f * d, 3.6f * d);
                shape.cubicTo(-5f * d, 2.9f * d, -5.1f * d, 1.7f * d, -4.1f * d, 0.7f * d);
                shape.lineTo(2f * d, -5.4f * d);
            }
        }

        @Override
        public void draw(Canvas canvas) {
            if (type == SEARCH || type == MORE) { // nobody recolors these two when the theme changes
                paint.setColorFilter(null);
                paint.setColor(Theme.isCurrentThemeDark() ? Color.WHITE : Color.BLACK);
            }
            canvas.save();
            canvas.translate(getBounds().exactCenterX(), getBounds().exactCenterY());
            if (type == COMPOSE) { // white on a circle of the accent's color
                int alpha = paint.getAlpha();
                paint.setColorFilter(null);
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(Theme.getColor(Theme.key_telegram_color));
                paint.setAlpha(alpha);
                canvas.drawCircle(0, 0, dpf2(20), paint);
                paint.setStyle(Paint.Style.STROKE);
                paint.setColor(Color.WHITE);
                paint.setAlpha(alpha);
            }
            if (type == SEARCH) {
                canvas.drawCircle(-dpf2(1.8f), -dpf2(1.8f), dpf2(7.2f), paint);
                canvas.drawLine(dpf2(3.6f), dpf2(3.6f), dpf2(9), dpf2(9), paint);
            } else if (type == MORE) {
                paint.setStyle(Paint.Style.FILL);
                for (int i = -1; i <= 1; i++) {
                    canvas.drawCircle(i * dpf2(7), 0, dpf2(2.1f), paint);
                }
            } else {
                canvas.drawPath(shape, paint);
            }
            canvas.restore();
        }
    }

    public static class Back extends Drawable {
        protected final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

        public Back() {
            paint.setColor(Color.WHITE);
        }

        @Override
        public void draw(Canvas canvas) {
            canvas.save();
            canvas.translate(getBounds().exactCenterX(), getBounds().exactCenterY());
            if (LocaleController.isRTL) {
                canvas.scale(-1, 1);
            }
            drawBack(canvas, paint);
            canvas.restore();
        }

        @Override
        public void setAlpha(int alpha) {
            paint.setAlpha(alpha);
        }

        @Override
        public void setColorFilter(ColorFilter filter) {
            paint.setColorFilter(filter);
        }

        @Override
        public int getOpacity() {
            return PixelFormat.TRANSLUCENT;
        }

        @Override
        public int getIntrinsicWidth() {
            return dp(24);
        }

        @Override
        public int getIntrinsicHeight() {
            return dp(24);
        }
    }
}
