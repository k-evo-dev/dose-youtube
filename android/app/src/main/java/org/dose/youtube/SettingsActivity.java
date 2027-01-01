package org.dose.youtube;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.TimePickerDialog;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup.LayoutParams;
import android.view.WindowInsets;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;
import java.util.function.IntConsumer;

/** Les mêmes réglages que sur iPhone. Chaque changement est gardé tout de suite. */
public class SettingsActivity extends Activity {
    private static final int[] MINUTES = {0, 5, 10, 15, 20, 30, 45, 60, 90, 120};
    private static final int[] VIDEOS = {0, 3, 5, 10, 15, 20, 30, 50};
    private static final String[] REELS = {"block", "single", "all"};
    private static final String[] REEL_NAMES = {"Tout bloquer", "Un seul à la fois", "Ne rien bloquer"};
    private static final String[] LOOKS = {"light", "dark", "custom"};
    private static final String[] LOOK_NAMES = {"Clair", "Sombre", "Couleur"};
    private static final String[] PHOTOS = {"color", "evening", "always"};
    private static final String[] PHOTO_NAMES = {"Jamais", "Le soir", "Toujours"};
    private static final String[] COLORS = {"#FFF1DC", "#E3F1E6", "#E2ECF9", "#F9E3EA", "#22303A"};
    private static final String[] COLOR_NAMES = {"Sable", "Vert clair", "Bleu clair", "Rose clair", "Bleu nuit", "Autre…"};

    private Store store;
    private ScrollView scroll;
    private LinearLayout list;
    private int ink;
    private int soft;

    @Override
    protected void onCreate(Bundle state) {
        store = new Store(this);
        setTheme(store.dark() ? R.style.Sombre : R.style.Clair);
        super.onCreate(state);
        int back = store.dark() ? Ui.COAL : 0xFFFFFFFF;
        ink = store.dark() ? 0xFFFFFFFF : Ui.COAL;
        soft = store.dark() ? 0xFFAAAAAA : 0xFF606060;
        scroll = new ScrollView(this);
        scroll.setBackgroundColor(back);
        scroll.setClipToPadding(false);
        scroll.setOnApplyWindowInsetsListener((view, insets) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                scroll.setPadding(safe.left, safe.top, safe.right, safe.bottom);
            } else {
                scroll.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            }
            return insets;
        });
        getWindow().setStatusBarColor(back);
        getWindow().setNavigationBarColor(back);
        if (!store.dark()) scroll.setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        setContentView(scroll);
        draw();
    }

    private int dp(float value) { return Ui.dp(this, value); }

    private void draw() {
        int y = scroll.getScrollY();
        list = Ui.column(this);
        list.setPadding(0, dp(12), 0, dp(32));
        TextView title = Ui.text(this, "Réglages", 30, ink, true);
        title.setPadding(dp(20), dp(8), dp(20), dp(4));
        list.addView(title);

        header("Mode");
        LinearLayout modes = new LinearLayout(this);
        modes.setPadding(dp(16), dp(4), dp(16), dp(4));
        for (int i = 0; i < 3; i++) {
            int mode = i;
            boolean on = store.mode() == i;
            TextView choice = Ui.text(this, Store.MODES[i], 16, on ? 0xFFFFFFFF : ink, true);
            choice.setGravity(Gravity.CENTER);
            choice.setSelected(on);
            choice.setBackground(Ui.ripple(Ui.pill(this, on ? Ui.RED : 0, on ? 0 : 0x55888888)));
            choice.setOnClickListener(view -> {
                store.applyMode(mode);
                draw();
            });
            LinearLayout.LayoutParams place = new LinearLayout.LayoutParams(0, dp(48), 1);
            place.setMargins(dp(4), 0, dp(4), 0);
            modes.addView(choice, place);
        }
        list.addView(modes);
        note(store.mode() < 0 ? "Réglages personnalisés." : Store.SUMMARIES[store.mode()]);

        header("Shorts");
        pick("Shorts", "reels", REELS, REEL_NAMES);
        note("« Tout bloquer » les enlève de tout YouTube. « Un seul à la fois » ouvre le Short touché, sans passer au suivant.");

        header("Limites par jour");
        pick("Temps", "minutes", MINUTES, " min");
        pick("Vidéos", "videos", VIDEOS, "");
        toggle("Rallonge de 5 minutes, une fois par jour", "extra");
        toggle("Finir la vidéo en cours", "finishVideo");
        toggle("Prévenir si une vidéo est trop longue", "warnLong");

        header("Nuit");
        toggle("Bloquer la nuit", "night");
        if (store.on("night")) {
            time("De", "nightStart");
            time("À", "nightEnd");
        }

        header("Accueil et vidéos");
        toggle("Masquer les pubs", "ads");
        toggle("Masquer les suggestions", "hideSuggestions");
        toggle("Masquer les commentaires", "hideComments");
        toggle("Sauter les passages sponsorisés", "sponsors");
        note("Les passages sponsorisés viennent de la communauté SponsorBlock (sponsor.ajay.app). Touche un passage rouge "
            + "sur la barre pour le regarder quand même. Sans suggestions, Dose s’ouvre sur tes abonnements.");

        header("Masquer des vidéos");
        words("Mots à masquer", "words", "Un mot");
        words("Chaînes à masquer", "channels", "Nom ou @adresse");
        note("« foot » masque aussi « football ». Tes playlists restent entières.");

        header("Apparence");
        pick("Thème", "look", LOOKS, LOOK_NAMES);
        if (store.text("look").equals("custom")) {
            row("Couleur", store.text("color"), view -> new AlertDialog.Builder(this).setTitle("Couleur")
                .setItems(COLOR_NAMES, (dialog, i) -> {
                    if (i == COLORS.length) askColor(); else save("color", COLORS[i]);
                }).show());
        }
        pick("Images en noir et blanc", "photos", PHOTOS, PHOTO_NAMES);

        header("Suivi");
        toggle("Temps restant en haut de l’écran", "showRemaining");
        week();

        header("Aide");
        row("Ouvrir les liens YouTube dans Dose", "", view -> openLinks());
        row("Effacer mes données YouTube", "", view -> new AlertDialog.Builder(this)
            .setMessage("Tu seras déconnecté de YouTube dans Dose.")
            .setNegativeButton("Annuler", null)
            .setPositiveButton("Effacer", (dialog, i) -> {
                startActivity(new Intent(this, MainActivity.class).putExtra(MainActivity.FORGET, true));
                finish();
            }).show());
        note("Dose n’est pas liée à YouTube ni à Google. Tes réglages et ton bilan restent sur ton téléphone.\n\nVersion " + version());

        scroll.removeAllViews();
        scroll.addView(list);
        scroll.post(() -> scroll.scrollTo(0, y));
    }

    private String version() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (android.content.pm.PackageManager.NameNotFoundException e) {
            return "?";
        }
    }

    // --- Lignes ---

    private void header(String value) {
        TextView view = Ui.text(this, value, 14, Ui.RED, true);
        view.setPadding(dp(20), dp(24), dp(20), dp(6));
        if (Build.VERSION.SDK_INT >= 28) view.setAccessibilityHeading(true);
        list.addView(view);
    }

    private void note(String value) {
        TextView view = Ui.text(this, value, 14, soft, false);
        view.setPadding(dp(20), dp(6), dp(20), 0);
        list.addView(view);
    }

    private void row(String label, String value, View.OnClickListener action) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setMinimumHeight(dp(52));
        row.setPadding(dp(20), dp(6), dp(20), dp(6));
        row.setBackground(Ui.ripple(new android.graphics.drawable.ColorDrawable(0)));
        row.addView(Ui.text(this, label, 17, ink, false), new LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1));
        TextView detail = Ui.text(this, value, 16, soft, false);
        detail.setPadding(dp(12), 0, 0, 0);
        row.addView(detail);
        row.setOnClickListener(action);
        list.addView(row);
    }

    private void toggle(String label, String key) {
        Switch view = new Switch(this);
        view.setText(label);
        view.setTextSize(17);
        view.setTextColor(ink);
        view.setMinHeight(dp(52));
        view.setPadding(dp(20), 0, dp(16), 0);
        view.setChecked(store.on(key));
        view.setOnCheckedChangeListener((button, on) -> {
            store.set(key, on);
            draw();
        });
        list.addView(view);
    }

    private void pick(String label, String key, String[] values, String[] names) {
        int now = Math.max(0, java.util.Arrays.asList(values).indexOf(store.text(key)));
        row(label, names[now], view -> choose(label, names, now, i -> save(key, values[i])));
    }

    private void pick(String label, String key, int[] values, String unit) {
        String[] names = new String[values.length];
        int now = 0;
        for (int i = 0; i < values.length; i++) {
            names[i] = values[i] == 0 ? "Aucune limite" : values[i] + unit;
            if (values[i] == store.number(key)) now = i;
        }
        int chosen = now;
        row(label, names[now], view -> choose(label, names, chosen, i -> {
            store.set(key, values[i]);
            draw();
        }));
    }

    private void choose(String title, String[] names, int now, IntConsumer pick) {
        new AlertDialog.Builder(this).setTitle(title).setSingleChoiceItems(names, now, (dialog, i) -> {
            dialog.dismiss();
            pick.accept(i);
        }).show();
    }

    /** Un changement d'apparence redessine aussi cet écran. */
    private void save(String key, String value) {
        boolean dark = store.dark();
        store.set(key, value);
        if (store.dark() != dark) recreate(); else draw();
    }

    private void time(String label, String key) {
        int minutes = store.number(key);
        row(label, Store.hour(minutes), view -> new TimePickerDialog(this, (picker, hour, minute) -> {
            store.set(key, hour * 60 + minute);
            draw();
        }, minutes / 60, minutes % 60, true).show());
    }

    private EditText field(String hint, FrameLayout holder) {
        EditText field = new EditText(this);
        field.setHint(hint);
        field.setSingleLine();
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        holder.setPadding(dp(20), dp(8), dp(20), 0);
        holder.addView(field);
        return field;
    }

    private void askColor() {
        FrameLayout holder = new FrameLayout(this);
        EditText field = field("#FFF1DC", holder);
        new AlertDialog.Builder(this).setTitle("Code de la couleur").setView(holder)
            .setNegativeButton("Annuler", null)
            .setPositiveButton("OK", (dialog, i) -> {
                String value = field.getText().toString().trim();
                if (value.matches("#?[0-9a-fA-F]{6}")) save("color", (value.startsWith("#") ? "" : "#") + value.toUpperCase(Locale.ROOT));
            }).show();
    }

    /** Une liste à remplir soi-même. Toucher un mot l'enlève. */
    private void words(String title, String key, String hint) {
        row(title, String.valueOf(store.list(key).size()), view -> editWords(title, key, hint));
    }

    private void editWords(String title, String key, String hint) {
        List<String> items = store.list(key);
        new AlertDialog.Builder(this)
            .setTitle(items.isEmpty() ? title : title + " (touche pour enlever)")
            .setItems(items.toArray(new String[0]), (dialog, i) -> {
                items.remove(i);
                store.set(key, items);
                draw();
                editWords(title, key, hint);
            })
            .setNegativeButton("Fermer", null)
            .setPositiveButton("Ajouter", (dialog, i) -> {
                FrameLayout holder = new FrameLayout(this);
                EditText field = field(hint, holder);
                new AlertDialog.Builder(this).setTitle(title).setView(holder)
                    .setNegativeButton("Annuler", null)
                    .setPositiveButton("Ajouter", (inner, j) -> {
                        String value = field.getText().toString().trim();
                        if (!value.isEmpty() && items.stream().noneMatch(value::equalsIgnoreCase)) {
                            items.add(value);
                            store.set(key, items);
                            draw();
                        }
                        editWords(title, key, hint);
                    }).show();
            }).show();
    }

    /** Les sept derniers jours. */
    private void week() {
        int seconds = 0, videos = 0, most = 1;
        for (int back = 0; back < 7; back++) {
            seconds += store.seconds(back);
            videos += store.videos(back);
            most = Math.max(most, store.seconds(back));
        }
        note("Ces 7 derniers jours : " + (seconds < 3600 ? seconds / 60 + " min" : Store.hour(seconds / 60))
            + " et " + videos + (videos < 2 ? " vidéo" : " vidéos") + ".");
        String[] letters = {"D", "L", "M", "M", "J", "V", "S"};
        LinearLayout chart = new LinearLayout(this);
        chart.setPadding(dp(16), dp(12), dp(16), 0);
        for (int back = 6; back >= 0; back--) {
            LinearLayout day = Ui.column(this);
            day.setGravity(Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
            TextView count = Ui.text(this, String.valueOf(store.seconds(back) / 60), 12, soft, false);
            count.setGravity(Gravity.CENTER);
            day.addView(count);
            View column = new View(this);
            column.setBackground(Ui.pill(this, Ui.RED, 0));
            day.addView(column, new LinearLayout.LayoutParams(dp(20), Math.max(dp(3), dp(90) * store.seconds(back) / most)));
            Calendar date = Calendar.getInstance();
            date.add(Calendar.DAY_OF_YEAR, -back);
            TextView name = Ui.text(this, letters[date.get(Calendar.DAY_OF_WEEK) - 1], 13, ink, true);
            name.setGravity(Gravity.CENTER);
            day.addView(name);
            chart.addView(day, new LinearLayout.LayoutParams(0, dp(140), 1));
        }
        list.addView(chart);
        note("Minutes par jour.");
    }

    /** Android laisse choisir quelle appli ouvre les liens YouTube. */
    private void openLinks() {
        Uri app = Uri.parse("package:" + getPackageName());
        try {
            startActivity(new Intent(Build.VERSION.SDK_INT >= 31 ? Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS
                : Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app));
        } catch (android.content.ActivityNotFoundException e) {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app));
        }
    }
}
