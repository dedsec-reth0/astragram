package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.content.Context;
import android.graphics.Canvas;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.RecyclerView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.Emoji;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.SimpleTextView;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.AnimatedEmojiDrawable;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.ProfileBalanceView;
import org.telegram.ui.Stars.ProfileGiftsView;
import org.telegram.ui.Stars.StarsController;
import org.telegram.ui.Wallet.ProfileWalletCardDialog;

/** The own look in the header of Settings: the gifts, the background and the frame of Plus, the name, the worn status, the balance. */
public class AstraSettingsHeader {
    private final BaseFragment fragment;
    private final int account;
    private final long user;
    private final View list, gooey, avatar;
    private final ViewGroup content;
    private final FrameLayout top;
    private final SimpleTextView title;
    private final AstraPlusProfile plus;
    private final ProfileGiftsView gifts;
    private final View frame;
    private final ProfileBalanceView balance;
    private final AnimatedEmojiDrawable.SwapAnimatedEmojiDrawable status;
    private final AstraMoney.TripleTap taps = new AstraMoney.TripleTap();
    private float bottom = -1, frameX, frameY, frameRadius, frameAlpha;

    public AstraSettingsHeader(BaseFragment fragment, ViewGroup content, RecyclerView list, View gooey, View avatar, FrameLayout top, SimpleTextView title) {
        this.fragment = fragment;
        this.content = content;
        this.list = list;
        this.gooey = gooey;
        this.avatar = avatar;
        this.top = top;
        this.title = title;
        account = fragment.getCurrentAccount();
        user = AstraOwn.user(account);
        Context context = content.getContext();
        plus = new AstraPlusProfile(context, account, user) {
            @Override
            public void invalidate() {
                super.invalidate();
                if (list != null) {
                    list.invalidate();
                }
            }

            @Override
            public void postInvalidateOnAnimation() {
                super.postInvalidateOnAnimation();
                if (list != null) {
                    list.postInvalidateOnAnimation();
                }
            }

            @Override
            public void draw(Canvas canvas) {
            }
        };
        content.addView(plus, 0, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        // The list has the screen's background, so the scene is drawn on it, under the rows.
        list.addItemDecoration(new RecyclerView.ItemDecoration() {
            @Override
            public void onDraw(@NonNull Canvas canvas, @NonNull RecyclerView parent, @NonNull RecyclerView.State state) {
                if (plus.getVisibility() == View.VISIBLE) {
                    plus.onDraw(canvas);
                }
            }
        });
        gifts = new ProfileGiftsView(context, account, user, avatar, null, fragment.getResourceProvider());
        gifts.setBubbles(true);
        gifts.setAstraOnly(!AstraIOS.on());
        gifts.setCollapseProgress(1, false);
        gifts.astraPlus = plus;
        content.addView(gifts, content.indexOfChild(gooey), LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        frame = new View(context) {
            @Override
            protected void onDraw(@NonNull Canvas canvas) {
                if (plus.hasFrame() && frameAlpha > 0) {
                    plus.drawFrame(canvas, frameX, frameY, frameRadius, frameAlpha);
                    postInvalidateOnAnimation();
                }
            }
        };
        content.addView(frame, content.indexOfChild(gooey) + 1, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        View front = gifts.getFrontLayer();
        if (front != null) {
            content.addView(front, content.indexOfChild(frame) + 1, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        }
        balance = new ProfileBalanceView(context, fragment.getResourceProvider());
        balance.updatePosition(dp(12), dp(21));
        balance.setVisibility(View.GONE);
        balance.setOnClickListener(v -> {
            TLGen_User self = fragment.getUserConfig().getCurrentUser();
            AstraMoney.Card card = AstraMoney.walletCard(account, user);
            if (self != null && card != null && fragment.getParentActivity() != null) {
                fragment.showDialog(new ProfileWalletCardDialog(fragment, balance, self, card));
            }
        });
        top.addView(balance, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 37, Gravity.TOP, 0, 168, 0, 0));
        status = new AnimatedEmojiDrawable.SwapAnimatedEmojiDrawable(title, dp(24));
        title.setDrawablePadding(dp(4));
        title.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            @Override
            public void onViewAttachedToWindow(@NonNull View view) {
                status.attach();
            }

            @Override
            public void onViewDetachedFromWindow(@NonNull View view) {
                status.detach();
            }
        });
        title.setOnClickListener(view -> taps.onTap(fragment, view));
    }

    /** Reads the own values again; true if the header takes another height. */
    public boolean update(TLGen_User self) {
        if (self == null) {
            return false;
        }
        plus.update(!Theme.isCurrentThemeDark());
        plus.dressName(title, dp(22));
        title.setText(AstraLooks.name(account, user, Emoji.replaceEmoji(UserObject.getUserName(self), title.getPaint().getFontMetricsInt(), false)));
        // Telegram's own status is not here in Telegram: only a worn gift or the one of Local Premium.
        TLRPC.EmojiStatus worn = AstraLooks.status(self);
        long emoji = worn == null || worn == self.emoji_status ? 0 : DialogObject.getEmojiStatusDocumentId(worn);
        if (emoji != 0) {
            status.set(emoji, false);
            status.setColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlueIcon, fragment.getResourceProvider()));
        }
        title.setRightDrawable(emoji != 0 ? status : null);
        gifts.setAstraOnly(!AstraIOS.on());
        gifts.update();
        frame.invalidate();
        AstraMoney.Card card = AstraMoney.walletCard(account, user);
        boolean had = balance.getVisibility() == View.VISIBLE;
        if (card != null) {
            balance.setBalance(card.balance);
        }
        balance.setButtonColor(Theme.getColor(Theme.key_windowBackgroundWhite, fragment.getResourceProvider()), false);
        balance.setVisibility(card != null ? View.VISIBLE : View.GONE);
        return had != (card != null);
    }

    /** Telegram's gifts, which the header has with the iPhone look only. */
    public void load() {
        if (!AstraIOS.on()) {
            return;
        }
        StarsController.GiftsList loaded = StarsController.getInstance(account).getProfileGiftsList(user);
        if (loaded.gifts.isEmpty()) {
            loaded.load();
        }
    }

    /** In dp, what the balance adds to the header. */
    public int extraHeight() {
        return balance.getVisibility() == View.VISIBLE ? 24 : 0;
    }

    /** Follows the header in the list; called on each draw. */
    public void place() {
        float y = top.getHeight();
        View view = top;
        while (view != null && view != content) {
            y += view.getY();
            view = view.getParent() instanceof View ? (View) view.getParent() : null;
        }
        boolean isShown = view == content && top.isAttachedToWindow() && gooey.getVisibility() == View.VISIBLE;
        float next = isShown ? y : 0;
        float scale = avatar.getScaleX(), radius = avatar.getWidth() * scale / 2;
        float x = avatar.getX() + radius, middle = avatar.getY() + radius;
        float alpha = isShown ? gooey.getAlpha() * Utilities.clamp01((scale - .6f) / .4f) : 0;
        if (next == bottom && x == frameX && middle == frameY && radius == frameRadius && alpha == frameAlpha) {
            return;
        }
        bottom = next;
        frameX = x;
        frameY = middle;
        frameRadius = radius;
        frameAlpha = alpha;
        gifts.setVisibility(isShown ? View.VISIBLE : View.INVISIBLE);
        gifts.setBounds(0, content.getWidth(), 0, false, 0);
        gifts.setExpandCoords(next);
        gifts.astraFloor = next - top.getHeight() + title.getY();
        float bar = AndroidUtilities.statusBarHeight + ActionBar.getCurrentActionBarHeight();
        plus.show(list.getPaddingTop() + top.getHeight(), next, Utilities.clamp01((next - bar) / dp(50)));
        frame.invalidate();
    }
}
