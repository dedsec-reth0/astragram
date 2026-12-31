package org.astragram;

import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.animation.PathInterpolator;

import androidx.dynamicanimation.animation.DynamicAnimation;
import androidx.dynamicanimation.animation.SpringAnimation;
import androidx.dynamicanimation.animation.SpringForce;

import org.telegram.messenger.AndroidUtilities;

/** "Springy Presses": a pressed button or row sinks while it is held and comes back on a spring. */
public class AstraSpring {
    private static View pressed;
    private static View root;
    private static final Runnable look = AstraSpring::press;

    /** After the views have had the touch. */
    public static void touched(View decor, MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                release();
                root = decor;
                // Lists tell their row that it is pressed a moment later, when the touch is not a scroll.
                AndroidUtilities.runOnUIThread(look, 90);
                break;
            case MotionEvent.ACTION_MOVE:
                if (pressed != null && !pressed.isPressed()) {
                    release();
                }
                break;
            case MotionEvent.ACTION_UP:
                if (pressed == null) {
                    // A quick tap is released before the button has sunk.
                    AndroidUtilities.cancelRunOnUIThread(look);
                    press();
                }
                release();
                break;
            case MotionEvent.ACTION_CANCEL:
                release();
                break;
        }
    }

    private static void press() {
        View view = root == null ? null : find(root);
        if (view == null) {
            return;
        }
        float scale = scale(view);
        if (scale == 1 || view.getScaleX() != 1 || view.getScaleY() != 1 || view.getStateListAnimator() != null) {
            return;
        }
        pressed = view;
        view.animate().scaleX(scale).scaleY(scale).setDuration(160).setInterpolator(new PathInterpolator(0.2f, 0, 0, 1)).start();
    }

    private static void release() {
        AndroidUtilities.cancelRunOnUIThread(look);
        View view = pressed;
        pressed = null;
        root = null;
        if (view == null) {
            return;
        }
        view.animate().cancel();
        // Never from above the half of the way: a quick tap has to be seen too.
        float from = Math.min(view.getScaleX(), 1 - (1 - scale(view)) / 2);
        spring(view, DynamicAnimation.SCALE_X, from);
        spring(view, DynamicAnimation.SCALE_Y, from);
    }

    private static void spring(View view, DynamicAnimation.ViewProperty property, float from) {
        SpringAnimation animation = new SpringAnimation(view, property, 1);
        animation.setSpring(new SpringForce(1).setStiffness(420).setDampingRatio(0.66f));
        animation.setStartValue(from);
        animation.setMinimumVisibleChange(DynamicAnimation.MIN_VISIBLE_CHANGE_SCALE);
        animation.start();
    }

    /** How far a pressed view of this size shrinks; 1 for what is too large to be a button. */
    private static float scale(View view) {
        float density = AndroidUtilities.density;
        float min = Math.min(view.getWidth(), view.getHeight()) / density, max = Math.max(view.getWidth(), view.getHeight()) / density;
        if (min < 1 || min > 120) {
            return 1;
        }
        return Math.max(0.9f, Math.min(0.975f, 1 - 5 / max));
    }

    /** The deepest pressed view that is a button by its size. */
    private static View find(View view) {
        if (view.getVisibility() != View.VISIBLE) {
            return null;
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = group.getChildCount() - 1; i >= 0; i--) {
                View found = find(group.getChildAt(i));
                if (found != null) {
                    return found;
                }
            }
        }
        boolean parentPressed = view.getParent() instanceof View && ((View) view.getParent()).isPressed() && scale((View) view.getParent()) != 1;
        return view.isPressed() && !parentPressed && scale(view) != 1 ? view : null;
    }
}
