package org.dose.youtube;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.InsetDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup.LayoutParams;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** Petits éléments communs aux écrans. */
final class Ui {
    static final int RED = 0xFFE6002E;
    static final int COAL = 0xFF0F0F0F;
    static final int MIST = 0xFFC4C4C4;

    private static Typeface soft, softBold;
    /** Nunito, une police ronde et calme. Sans elle, celle d'Android. */
    static Typeface font(Context context, boolean bold) {
        if (soft == null) {
            soft = nunito(context, 500);
            softBold = nunito(context, 700);
        }
        return bold ? softBold : soft;
    }

    private static Typeface nunito(Context context, int weight) {
        Typeface font = null;
        try {
            font = new Typeface.Builder(context.getAssets(), "nunito.ttf").setFontVariationSettings("'wght' " + weight).build();
        } catch (RuntimeException e) { /* police absente */ }
        return font != null ? font : Typeface.create("sans-serif-medium", weight > 600 ? Typeface.BOLD : Typeface.NORMAL);
    }

    static int dp(Context context, float value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }

    static int color(String hex) {
        try { return Color.parseColor(hex); } catch (IllegalArgumentException e) { return Color.WHITE; }
    }

    /** Même calcul que palette() dans Web/dose.js. */
    static boolean isLight(int color) {
        return 0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color) > 140;
    }

    static GradientDrawable pill(Context context, int fill, int line) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(fill);
        shape.setCornerRadius(dp(context, 40));
        if (line != 0) shape.setStroke(dp(context, 1), line);
        return shape;
    }

    static Drawable ripple(Drawable content) {
        return new RippleDrawable(ColorStateList.valueOf(0x33888888), content, null);
    }

    static LinearLayout column(Context context) {
        LinearLayout column = new LinearLayout(context);
        column.setOrientation(LinearLayout.VERTICAL);
        return column;
    }

    static TextView text(Context context, String value, int size, int color, boolean bold) {
        TextView view = new TextView(context);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setTypeface(font(context, bold));
        return view;
    }

    static ImageButton icon(Context context, int image, String label, int tint, View.OnClickListener action) {
        ImageButton button = new ImageButton(context);
        button.setImageResource(image);
        button.setImageTintList(ColorStateList.valueOf(tint));
        button.setContentDescription(label);
        button.setBackground(ripple(null));
        button.setOnClickListener(action);
        return button;
    }

    /** Une icône dans un petit rond ajusté. */
    static ImageButton round(Context context, int image, String label, View.OnClickListener action) {
        ImageButton button = icon(context, image, label, 0, action);
        button.setBackground(ripple(new InsetDrawable(pill(context, 0x1A888888, 0), dp(context, 5))));
        button.setScaleType(ImageButton.ScaleType.FIT_CENTER);
        button.setPadding(dp(context, 11), dp(context, 11), dp(context, 11), dp(context, 11));
        return button;
    }

    static TextView button(Context context, String label, boolean filled, View.OnClickListener action) {
        TextView button = text(context, label, 17, Color.WHITE, true);
        button.setGravity(Gravity.CENTER);
        button.setMinHeight(dp(context, 50));
        button.setPadding(dp(context, 24), 0, dp(context, 24), 0);
        button.setBackground(ripple(pill(context, filled ? RED : 0x00000000, filled ? 0 : MIST)));
        button.setOnClickListener(action);
        return button;
    }

    /** Mise en page commune aux écrans noirs. */
    static ScrollView ink(Context context, float level, String title, String text, View... content) {
        LinearLayout column = column(context);
        column.setGravity(Gravity.CENTER_VERTICAL);
        int side = dp(context, 26);
        column.setPadding(side, side, side, side);
        column.addView(new Level(context, level), new LinearLayout.LayoutParams(dp(context, 112), dp(context, 80)));
        TextView heading = text(context, title, 32, Color.WHITE, true);
        heading.setPadding(0, dp(context, 32), 0, dp(context, 14));
        if (android.os.Build.VERSION.SDK_INT >= 28) heading.setAccessibilityHeading(true);
        column.addView(heading);
        TextView detail = text(context, text, 17, MIST, false);
        detail.setPadding(0, 0, 0, dp(context, 20));
        column.addView(detail);
        for (View view : content) {
            LinearLayout.LayoutParams below = new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT);
            below.topMargin = dp(context, 10);
            column.addView(view, below);
        }
        ScrollView screen = new ScrollView(context);
        screen.setFillViewport(true);
        screen.setBackgroundColor(COAL);
        screen.setClickable(true);
        screen.addView(column);
        return screen;
    }

    /** Le logo de Dose, qui se vide à mesure que le temps du jour passe. */
    static final class Level extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path shape = new Path();
        private float level;

        Level(Context context, float level) {
            super(context);
            this.level = level;
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }

        void show(float level) {
            this.level = level;
            invalidate();
        }

        @Override
        protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
            // Un écran arrondi, presque ovale. Même calcul sur iPhone.
            float w = width, h = height, x = w / 2, y = h / 2, far = 0.92f, near = 0.08f;
            shape.reset();
            shape.moveTo(x, 0);
            shape.cubicTo(w * far, 0, w, h * near, w, y);
            shape.cubicTo(w, h * far, w * far, h, x, h);
            shape.cubicTo(w * near, h, 0, h * far, 0, y);
            shape.cubicTo(0, h * near, w * near, 0, x, 0);
            shape.close();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            canvas.clipPath(shape);
            canvas.drawColor(0xFF4A4A4A);
            paint.setColor(RED);
            canvas.drawRect(0, getHeight() * (1 - Math.max(0, Math.min(1, level))), getWidth(), getHeight(), paint);
        }
    }

    private Ui() {}
}
