package org.dose.youtube;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.os.SystemClock;
import android.view.View;

/** Des cartes vides, le temps que les vidéos arrivent : image, photo de la chaîne et deux lignes de titre. */
final class Skeleton extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path cards = new Path();
    private final Matrix move = new Matrix();
    private LinearGradient shine;
    private int ink;

    Skeleton(Context context) {
        super(context);
        setClickable(true);
        setContentDescription("Chargement des vidéos");
    }

    void paint(int background, boolean light) {
        setBackgroundColor(background);
        ink = light ? 0 : 0xFFFFFF;
        shade();
    }

    private void shade() {
        if (getWidth() == 0) return;
        int soft = 0x17000000 | ink, bright = 0x33000000 | ink;
        shine = new LinearGradient(0, 0, getWidth(), 0, new int[] {soft, bright, soft}, null, Shader.TileMode.CLAMP);
        paint.setShader(shine);
        invalidate();
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        float one = getResources().getDisplayMetrics().density;
        cards.reset();
        for (float top = 16 * one; top < height; ) {
            float end = top + (width - 24 * one) * 9 / 16, line = end + 12 * one;
            cards.addRoundRect(12 * one, top, width - 12 * one, end, 14 * one, 14 * one, Path.Direction.CW);
            cards.addCircle(30 * one, line + 18 * one, 18 * one, Path.Direction.CW);
            cards.addRoundRect(60 * one, line + 2 * one, width - 24 * one, line + 15 * one, 7 * one, 7 * one, Path.Direction.CW);
            cards.addRoundRect(60 * one, line + 22 * one, 60 * one + width * 0.45f, line + 35 * one, 7 * one, 7 * one, Path.Direction.CW);
            top = line + 60 * one;
        }
        shade();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        // Un reflet passe sur les cartes, sauf si les animations sont coupées.
        boolean moving = ValueAnimator.areAnimatorsEnabled();
        float part = moving ? SystemClock.uptimeMillis() % 1400 / 1400f : 0.5f;
        move.setTranslate(getWidth() * (part * 2 - 1), 0);
        shine.setLocalMatrix(move);
        canvas.drawPath(cards, paint);
        if (moving) postInvalidateOnAnimation();
    }
}
