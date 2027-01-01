package org.dose.youtube;

import android.animation.ValueAnimator;
import android.annotation.SuppressLint;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.ViewConfiguration;
import android.widget.ImageButton;
import android.widget.LinearLayout;

/** La barre du bas. La pastille rouge suit le doigt, et ouvre l'icône où on la lâche. */
final class Bar extends LinearLayout {
    private final Paint red = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final int slop;
    private ValueAnimator moving;
    private int ink;
    /** L'icône de la page ouverte, ou -1. */
    private int chosen = -1;
    /** Place de la pastille, en icônes : 0 est la première. -1 : pas de pastille. */
    private float place = -1;
    private float downX;
    private boolean sliding;

    Bar(Context context) {
        super(context);
        red.setColor(Ui.RED);
        slop = ViewConfiguration.get(context).getScaledTouchSlop();
    }

    void choose(int ink, int index) {
        this.ink = ink;
        chosen = index;
        settle();
    }

    /** La pastille rejoint la page ouverte. */
    void settle() {
        if (sliding) return;
        if (moving != null) moving.cancel();
        if (chosen < 0 || place < 0) {
            move(chosen);
            return;
        }
        moving = ValueAnimator.ofFloat(place, chosen);
        moving.setDuration(220);
        moving.addUpdateListener(animation -> move((float) animation.getAnimatedValue()));
        moving.start();
    }

    private void move(float next) {
        if (sliding && Math.round(next) != Math.round(place)) performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
        place = next;
        for (int i = 0; i < getChildCount(); i++) {
            boolean under = place >= 0 && Math.round(place) == i;
            ((ImageButton) getChildAt(i)).setImageTintList(ColorStateList.valueOf(under ? Color.WHITE : ink));
        }
        invalidate();
    }

    private void follow(float x) {
        float slot = (getWidth() - getPaddingLeft() - getPaddingRight()) / (float) getChildCount();
        move(Math.max(0, Math.min(getChildCount() - 1, (x - getPaddingLeft()) / slot - 0.5f)));
    }

    @Override
    public boolean onInterceptTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            downX = event.getX();
        } else if (event.getActionMasked() == MotionEvent.ACTION_MOVE && Math.abs(event.getX() - downX) > slop) {
            if (moving != null) moving.cancel();
            sliding = true;
            return true;
        }
        return false;
    }

    @SuppressLint("ClickableViewAccessibility") // les icônes restent des boutons
    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (!sliding) return true;
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_MOVE:
                follow(event.getX());
                break;
            case MotionEvent.ACTION_UP:
                follow(event.getX());
                sliding = false;
                int index = Math.round(place);
                move(index);
                // Reposée au même endroit, elle ne fait rien. Le menu, lui, s'ouvre toujours.
                if (index != chosen || index == getChildCount() - 2) getChildAt(index).performClick();
                break;
            case MotionEvent.ACTION_CANCEL:
                sliding = false;
                settle();
                break;
            default:
                break;
        }
        return true;
    }

    @Override
    protected void dispatchDraw(Canvas canvas) {
        if (place >= 0 && getChildCount() > 0) {
            float slot = (getWidth() - getPaddingLeft() - getPaddingRight()) / (float) getChildCount();
            float left = getPaddingLeft() + place * slot, grow = sliding ? Ui.dp(getContext(), 2) : 0;
            float top = getPaddingTop() - grow, bottom = getHeight() - getPaddingBottom() + grow;
            canvas.drawRoundRect(left - grow, top, left + slot + grow, bottom, (bottom - top) / 2, (bottom - top) / 2, red);
        }
        super.dispatchDraw(canvas);
    }
}
