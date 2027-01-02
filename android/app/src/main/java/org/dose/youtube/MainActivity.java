package org.dose.youtube;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.app.PendingIntent;
import android.app.PictureInPictureParams;
import android.app.RemoteAction;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.Patterns;
import android.util.Rational;
import android.view.Gravity;
import android.view.GestureDetector;
import android.view.MotionEvent;
import android.view.OrientationEventListener;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewGroup.LayoutParams;
import android.view.WindowInsets;
import android.webkit.CookieManager;
import android.webkit.WebChromeClient;
import android.webkit.WebStorage;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.ProgressBar;
import android.widget.TextView;
import java.io.IOException;
import java.io.InputStream;
import java.net.URL;
import java.util.Collections;
import java.util.Scanner;
import java.util.regex.Matcher;
import org.json.JSONObject;

/** L'écran principal : YouTube, les limites, la barre du bas et le petit lecteur. */
public class MainActivity extends Activity implements Page.Listener {
    static final String FORGET = "forget";
    private static final String[][] MENU = {
        {"Abonnements", "/feed/subscriptions"}, {"Historique", "/feed/history"},
        {"Vidéos J’aime", "/playlist?list=LL"}, {"Playlists", "/feed/playlists"}
    };

    private static final int[] MENU_ICONS = {
        R.drawable.ic_subscriptions, R.drawable.ic_history, R.drawable.ic_liked, R.drawable.ic_playlists
    };

    /** Ce que la page dit de la vidéo. */
    private static final class Playing {
        String video = "";
        boolean ended, stopped;
        int left;
    }

    private Store store;
    private String script;
    private final Handler clock = new Handler(Looper.getMainLooper());
    private boolean shown;
    private boolean dark;

    private FrameLayout root;
    private LinearLayout screen;
    private FrameLayout stage;
    private LinearLayout top;
    private Ui.Level level;
    private TextView minutes;
    private ImageButton back;
    private ImageButton hourglass;
    private ImageButton avatar;
    private ProgressBar progress;
    private Bar bar;
    private TextView banner;
    private View gateView;
    private View failure;
    private View welcome;
    private String gate = "";
    private String barKey = "";
    private String lastTab = "home";

    private Page page;
    private Page mini;
    private FrameLayout controls;
    private ImageButton toggle;
    private ValueAnimator moving;
    private Playing main = new Playing();
    private Playing small = new Playing();
    private String path = "/";
    /** Dernière page sans vidéo : on y revient quand la vidéo passe en petit. */
    private String lastList = "/";
    /** Lien reçu pendant que l'appli était en pause. */
    private String pending;
    private boolean reel, noVideo, later, covered, signingIn, failed;
    private double speed = 1;
    /** Vidéo commencée avant la limite, qu'on laisse finir. */
    private String allowed = "";
    private String config = "";
    private String avatarUrl = "";

    /** La vidéo prend tout l'écran, faite par la page elle-même. */
    private boolean full, wide, laid;
    /** Choisi dans le lecteur : la vidéo continue hors de l'appli. */
    private boolean background;
    /** La vidéo flotte au-dessus des autres applis. */
    private boolean floating;
    /** La vidéo flottante vient de disparaître : agrandie ou fermée, on le saura juste après. */
    private boolean leaving;
    private boolean started;
    private String floatKey = "";
    private static final String TOGGLE = "org.dose.youtube.TOGGLE";
    private final BroadcastReceiver toggled = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) { playingPage().run("toggle()"); }
    };
    private Skeleton skeleton;
    private boolean waiting = true;
    private OrientationEventListener tilt;
    private int orientation;
    private View fullscreen;
    private WebChromeClient.CustomViewCallback fullscreenCallback;

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            second();
            clock.postDelayed(this, 1000);
        }
    };

    @Override
    protected void onCreate(Bundle state) {
        store = new Store(this);
        dark = store.dark();
        setTheme(dark ? R.style.Sombre : R.style.Clair);
        super.onCreate(state);
        store.forgetOldDays();
        try (InputStream in = getAssets().open("dose.js"); Scanner scanner = new Scanner(in, "UTF-8")) {
            script = scanner.useDelimiter("\\A").next();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
        build();
        orientation = getResources().getConfiguration().orientation;
        tilt = new OrientationEventListener(this) {
            @Override
            public void onOrientationChanged(int angle) { tilted(angle); }
        };
        page = new Page(this, script, this);
        stage.addView(page, 0, fill());
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(toggled, new IntentFilter(TOGGLE), Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(toggled, new IntentFilter(TOGGLE));
        String link = linkIn(getIntent());
        refresh();
        hold(link == null || state != null);
        page.open(link != null && state == null ? link : "/");
        if (!store.on("welcomed")) showWelcome();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (store.dark() != dark) { // le site suit le thème de l'écran
            recreate();
            return;
        }
        shown = true;
        leaving = false;
        stopService(new Intent(this, PlayService.class));
        tilt.enable();
        page.onResume();
        if (mini != null) mini.onResume();
        paint();
        refresh();
        clock.removeCallbacks(tick);
        clock.postDelayed(tick, 1000);
        if (pending != null) {
            String link = pending;
            pending = null;
            open(link);
        }
    }

    /** Muet, sauf après « adb shell setprop log.tag.Dose DEBUG ». */
    static void log(String text) {
        if (Log.isLoggable("Dose", Log.DEBUG)) Log.d("Dose", text);
    }

    @Override
    protected void onPause() {
        super.onPause();
        shown = false;
        tilt.disable();
        CookieManager.getInstance().flush();
        if (listening()) { // la vidéo et le décompte du temps continuent
            startForegroundService(new Intent(this, PlayService.class));
            return;
        }
        clock.removeCallbacks(tick);
        // Hors de l'appli, le temps ne serait plus compté : la vidéo s'arrête.
        refresh();
        page.onPause();
        if (mini != null) mini.onPause();
    }

    @Override
    protected void onStart() {
        super.onStart();
        started = true;
    }

    @Override
    protected void onStop() {
        super.onStop();
        started = false;
        if (leaving) halt();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        unregisterReceiver(toggled);
        clock.removeCallbacks(tick);
        stopService(new Intent(this, PlayService.class));
        page.destroy();
        if (mini != null) mini.destroy();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        if (intent.getBooleanExtra(FORGET, false)) {
            forgetEverything();
            return;
        }
        pending = linkIn(intent); // ouvert dans onResume : la page est encore en pause ici
        log("lien reçu : " + pending);
    }

    @Override
    public void onConfigurationChanged(Configuration next) {
        super.onConfigurationChanged(next);
        if (floating || isInPictureInPictureMode()) return; // la petite fenêtre est toujours « couchée »
        // Seulement quand le téléphone vient de se coucher : en sortant du plein écran, Android annonce
        // d'abord d'autres changements, écran encore couché, et le plein écran revenait aussitôt.
        boolean turned = next.orientation != orientation;
        orientation = next.orientation;
        if (turned && orientation == Configuration.ORIENTATION_LANDSCAPE && !main.video.isEmpty() && !reel && !full) page.run("full(true)");
        refresh();
    }

    @Override
    public void onBackPressed() {
        log("retour, plein écran " + full);
        if (fullscreen != null) onFullscreen(null, null);
        else if (full) page.run("full(false)");
        else if (page.canGoBack()) goBack();
        else super.onBackPressed();
    }

    /** Un lien YouTube ouvert ou partagé vers Dose, ou null. */
    private static String linkIn(Intent intent) {
        if (intent == null) return null;
        String text = Intent.ACTION_VIEW.equals(intent.getAction()) ? intent.getDataString()
            : Intent.ACTION_SEND.equals(intent.getAction()) ? intent.getStringExtra(Intent.EXTRA_TEXT) : null;
        if (text == null) return null;
        Matcher match = Patterns.WEB_URL.matcher(text);
        while (match.find()) {
            Uri link = Uri.parse(match.group());
            if (!"https".equals(link.getScheme()) || !Page.isYouTube(link)) continue;
            // www et youtu.be renvoient vers la version mobile, mais perdent parfois la vidéo.
            if ("youtu.be".equals(link.getHost())) return "/watch?v=" + Uri.encode(link.getLastPathSegment());
            return link.buildUpon().authority("m.youtube.com").build().toString();
        }
        return null;
    }

    // --- Construction de l'écran ---

    private int dp(float value) { return Ui.dp(this, value); }

    private static FrameLayout.LayoutParams fill() {
        return new FrameLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT);
    }

    private FrameLayout.LayoutParams at(int gravity, int width, int height) {
        return new FrameLayout.LayoutParams(width, height, gravity);
    }

    private int ink() { return Ui.isLight(store.background()) ? 0xFF0F0F0F : Color.WHITE; }

    private void build() {
        root = new FrameLayout(this);
        screen = Ui.column(this);
        root.addView(screen, fill());

        top = new LinearLayout(this);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.setPadding(dp(16), 0, dp(6), 0);
        back = Ui.round(this, R.drawable.ic_back, "Retour", view -> goBack());
        back.setTag("encre");
        LinearLayout.LayoutParams first = new LinearLayout.LayoutParams(dp(42), dp(42));
        first.setMargins(dp(-8), 0, dp(4), 0);
        top.addView(back, first);
        level = new Ui.Level(this, 1);
        top.addView(level, new LinearLayout.LayoutParams(dp(27), dp(19)));
        minutes = Ui.text(this, "", 15, 0, true);
        minutes.setPadding(dp(10), 0, dp(4), 0);
        top.addView(minutes);
        hourglass = Ui.icon(this, R.drawable.ic_hourglass, "Cette vidéo est plus longue que ton temps restant",
            Ui.RED, view -> say("Cette vidéo est plus longue que ton temps restant"));
        hourglass.setPadding(dp(9), dp(9), dp(9), dp(9));
        hourglass.setScaleType(ImageButton.ScaleType.FIT_CENTER);
        top.addView(hourglass, new LinearLayout.LayoutParams(dp(36), dp(38)));
        top.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1));
        ImageButton settings = Ui.round(this, R.drawable.ic_settings, "Réglages",
            view -> startActivity(new Intent(this, SettingsActivity.class).addFlags(Intent.FLAG_ACTIVITY_NO_USER_ACTION)));
        settings.setTag("encre");
        avatar = Ui.round(this, R.drawable.ic_person, "Mon profil YouTube", view -> open("/feed/library"));
        avatar.setTag("encre");
        for (ImageButton button : new ImageButton[] {settings, avatar}) {
            top.addView(button, new LinearLayout.LayoutParams(dp(42), dp(42)));
        }
        screen.addView(top);

        stage = new FrameLayout(this);
        screen.addView(stage, new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, 0, 1));
        skeleton = new Skeleton(this);
        skeleton.setVisibility(View.GONE);
        stage.addOnLayoutChangeListener((view, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot) placeMini(floating ? 0 : 1);
        });
        buildControls();
        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setProgressTintList(ColorStateList.valueOf(Ui.RED));
        progress.setProgressBackgroundTintList(ColorStateList.valueOf(Color.TRANSPARENT));
        stage.addView(progress, at(Gravity.TOP, LayoutParams.MATCH_PARENT, dp(3)));
        bar = new Bar(this);
        bar.setPadding(dp(5), dp(5), dp(5), dp(5));
        bar.setElevation(dp(6));
        FrameLayout.LayoutParams low = at(Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL, dp(300), dp(60));
        low.bottomMargin = dp(18);
        stage.addView(bar, low);
        failure = Ui.ink(this, 0, "YouTube ne s’ouvre pas", "Vérifie ta connexion internet, puis réessaie.",
            Ui.button(this, "Réessayer", true, view -> {
                failed = false;
                page.reload();
                refresh();
            }));
        stage.addView(failure, fill());
        banner = Ui.text(this, "", 15, Color.WHITE, true);
        banner.setPadding(dp(20), dp(12), dp(20), dp(12));
        banner.setBackground(Ui.pill(this, Ui.RED, 0));
        banner.setElevation(dp(8));
        banner.setVisibility(View.GONE);
        banner.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        FrameLayout.LayoutParams under = at(Gravity.TOP | Gravity.CENTER_HORIZONTAL, LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT);
        under.setMargins(dp(12), dp(12), dp(12), 0);
        stage.addView(banner, under);

        setContentView(root);
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                root.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return WindowInsets.CONSUMED;
            }
            root.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets.consumeSystemWindowInsets();
        });
    }

    /** Couleurs de l'appli, selon le thème choisi. */
    private void paint() {
        int back = store.background();
        root.setBackgroundColor(back);
        top.setBackgroundColor(back);
        skeleton.paint(back, Ui.isLight(back));
        minutes.setTextColor(ink());
        for (int i = 0; i < top.getChildCount(); i++) {
            View child = top.getChildAt(i);
            if ("encre".equals(child.getTag())) ((ImageButton) child).setImageTintList(ColorStateList.valueOf(ink()));
        }
        if (avatar.getTag() == null) avatar.setImageTintList(null);
        getWindow().setStatusBarColor(back);
        getWindow().setNavigationBarColor(back);
        boolean light = Ui.isLight(back);
        root.setSystemUiVisibility(light ? View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0);
        bar.setBackground(Ui.pill(this, light ? 0xE6FFFFFF : 0xE6262626, light ? 0x22000000 : 0x33FFFFFF));
        barKey = "";
    }

    /** La barre du bas, icônes seules. Shorts n'apparaît que si les réglages le laissent ouvert. */
    private void drawBar() {
        String current = later ? "later" : reel ? "shorts" : path.equals("/") ? "home"
            : path.equals("/feed/subscriptions") ? store.on("hideSuggestions") ? "home" : "menu"
            // Les vidéos J'aime et les autres playlists viennent du menu.
            : path.matches("/feed/(history|playlists|library)|/playlist") ? "menu" : "";
        // Pendant une vidéo ou une recherche, la pastille garde sa place.
        if (!current.isEmpty()) lastTab = current;
        boolean shorts = store.text("reels").equals("all");
        String key = current + lastTab + shorts;
        if (key.equals(barKey)) return;
        barKey = key;
        bar.removeAllViews();
        addTab("home", R.drawable.ic_home, "Accueil", current, view -> {
            if (!current.equals("home")) open("/");
            else if (page.getScrollY() > 0) page.evaluateJavascript("scrollTo({top:0,behavior:'smooth'})", null);
            else open("/");
        });
        if (shorts) addTab("shorts", R.drawable.ic_shorts, "Shorts", current, view -> open("/shorts"));
        addTab("menu", R.drawable.ic_menu, "Abonnements, historique et listes", current, view -> {
            openMenu();
        });
        addTab("later", R.drawable.ic_later, "À regarder plus tard", current, view -> open("/playlist?list=WL"));
        bar.choose(ink(), lastTab.equals("shorts") && shorts ? 1 : lastTab.equals("menu") ? bar.getChildCount() - 2
            : lastTab.equals("later") ? bar.getChildCount() - 1 : 0);
    }

    private void addTab(String name, int image, String label, String current, View.OnClickListener action) {
        boolean on = name.equals(current);
        ImageButton tab = Ui.icon(this, image, label, ink(), action);
        tab.setSelected(on);
        bar.addView(tab, new LinearLayout.LayoutParams(0, LayoutParams.MATCH_PARENT, 1));
    }

    private void say(String text) {
        banner.setText(text);
        banner.setVisibility(View.VISIBLE);
        clock.removeCallbacks(hush);
        clock.postDelayed(hush, 6000);
    }
    private final Runnable hush = () -> banner.setVisibility(View.GONE);

    private void showWelcome() {
        int[] choice = {1};
        TextView[] modes = new TextView[3];
        Runnable draw = () -> {
            for (int i = 0; i < 3; i++) {
                modes[i].setBackground(Ui.ripple(Ui.pill(this, i == choice[0] ? 0x33E6002E : 0, i == choice[0] ? Ui.RED : 0x55FFFFFF)));
                modes[i].setSelected(i == choice[0]);
            }
        };
        View[] content = new View[4];
        for (int i = 0; i < 3; i++) {
            int mode = i;
            modes[i] = Ui.text(this, Store.MODES[i] + "\n" + Store.SUMMARIES[i], 15, Color.WHITE, false);
            modes[i].setPadding(dp(22), dp(12), dp(22), dp(12));
            modes[i].setOnClickListener(view -> {
                choice[0] = mode;
                draw.run();
            });
            content[i] = modes[i];
        }
        content[3] = Ui.button(this, "Ouvrir YouTube", true, view -> {
            store.applyMode(choice[0]);
            store.set("welcomed", true);
            root.removeView(welcome);
            welcome = null;
            refresh();
        });
        draw.run();
        welcome = Ui.ink(this, 0.55f, "Ta dose de YouTube, pas plus",
            "Choisis un mode pour commencer. Tout se change ensuite dans les réglages.", content);
        root.addView(welcome, fill());
        refresh();
    }

    // --- Limites ---

    private Playing playing() { return main.video.isEmpty() ? small : main; }

    /** Temps écoulé ou nuit, mais la vidéo en cours se termine. */
    private boolean finishing() {
        return (store.isNight() || store.remaining() == 0) && !allowed.isEmpty()
            && allowed.equals(playing().video) && !playing().ended;
    }

    private String gateNow() {
        if (signingIn) return "";
        if (!finishing()) {
            if (store.isNight()) return "night";
            if (store.remaining() == 0) return "time";
        }
        return noVideo ? "videos" : "";
    }

    private void second() {
        int before = store.remaining();
        if ((shown || listening()) && welcome == null && !failed && !signingIn && gateNow().isEmpty()) store.addSecond();
        if (!store.isNight() && store.remaining() != 0) allowed = store.on("finishVideo") ? playing().video : "";
        else if (!finishing()) allowed = "";
        // La dernière vidéo se finit en grand : on ne navigue plus derrière.
        if (finishing() && mini != null) restore();
        // La limite est atteinte hors de l'appli : plus rien à garder éveillé.
        if (!shown && !gateNow().isEmpty()) {
            refresh();
            stopService(new Intent(this, PlayService.class));
            clock.post(() -> clock.removeCallbacks(tick));
            return;
        }
        if (before == 301 && store.remaining() == 300 && store.number("minutes") > 5 && !store.extraTaken()) {
            say("Plus que 5 minutes aujourd’hui");
        }
        refresh();
    }

    /** Remet l'écran et la page d'accord avec les réglages et les compteurs. */
    private void refresh() {
        if (page == null) return;
        String now = gateNow();
        boolean stopped = now.equals("night") || now.equals("time") || !shown && !floating && !listening() || welcome != null;
        String next = store.config(finishing(), stopped);
        if (!next.equals(config)) {
            config = next;
            page.apply(config, speed);
            if (mini != null) mini.apply(config, speed);
        }
        if (!now.equals(gate)) showGate(now);

        boolean atHome = !signingIn && path.equals(store.on("hideSuggestions") ? "/feed/subscriptions" : "/");
        back.setVisibility(atHome ? View.GONE : View.VISIBLE);
        int rest = store.remaining();
        boolean shows = store.on("showRemaining") && rest >= 0;
        level.setVisibility(shows ? View.VISIBLE : View.GONE);
        minutes.setVisibility(shows ? View.VISIBLE : View.GONE);
        if (shows) {
            level.show(rest / (store.number("minutes") * 60f));
            String text = rest < 60 ? "moins d’une minute" : rest / 60 + " min";
            if (!text.contentEquals(minutes.getText())) minutes.setText(text);
        }
        hourglass.setVisibility(store.on("warnLong") && now.isEmpty() && rest >= 0 && playing().left > rest ? View.VISIBLE : View.GONE);
        boolean single = reel && store.text("reels").equals("single") && now.isEmpty();
        failure.setVisibility(failed && now.isEmpty() ? View.VISIBLE : View.GONE);
        boolean showsBar = now.isEmpty() && !single && !failed && !signingIn && !covered && !full && !floating;
        bar.setVisibility(showsBar ? View.VISIBLE : View.GONE);
        drawBar();
        int over = now.isEmpty() && !failed ? View.VISIBLE : View.INVISIBLE;
        controls.setVisibility(mini != null && !floating ? over : View.GONE);
        prepareFloat();
    }

    /** L'accueil se charge : des cartes vides le cachent, sous le petit lecteur. */
    private void hold(boolean on) {
        waiting = on;
        clock.removeCallbacks(patience);
        skeleton.animate().cancel();
        if (on) {
            stage.removeView(skeleton);
            stage.addView(skeleton, stage.indexOfChild(page) + 1, fill());
            skeleton.setAlpha(1);
            skeleton.setVisibility(View.VISIBLE);
            // Si la page ne répond jamais, on la montre quand même.
            clock.postDelayed(patience, 30000);
        } else if (skeleton.getVisibility() == View.VISIBLE) {
            skeleton.animate().alpha(0).setDuration(250).withEndAction(() -> skeleton.setVisibility(View.GONE)).start();
        }
    }
    private final Runnable patience = () -> hold(false);

    private void showGate(String next) {
        gate = next;
        if (gateView != null) stage.removeView(gateView);
        gateView = null;
        if (next.isEmpty()) return;
        if (fullscreen != null) onFullscreen(null, null);
        if (full) page.run("full(false)");
        if (next.equals("night")) {
            String end = Store.hour(store.number("nightEnd"));
            gateView = Ui.ink(this, 0.3f, "YouTube dort jusqu’à " + end,
                "Tu as choisi de le bloquer de " + Store.hour(store.number("nightStart")) + " à " + end + ".");
        } else if (next.equals("videos")) {
            gateView = Ui.ink(this, 0, "Plus de vidéos aujourd’hui", "Tu as atteint ta limite de " + store.number("videos")
                + " vidéos. Tu peux encore chercher, et ranger des vidéos pour plus tard.",
                Ui.button(this, "Revenir en arrière", true, view -> goBack()));
        } else if (store.on("extra") && !store.extraTaken()) {
            TextView once = Ui.text(this, "Une seule rallonge par jour", 15, Ui.MIST, false);
            once.setGravity(Gravity.CENTER);
            gateView = Ui.ink(this, 0, "Ta dose du jour est finie", "YouTube revient " + store.reopening() + ".",
                Ui.button(this, "5 minutes de plus", false, view -> {
                    store.takeExtra();
                    refresh();
                }), once);
        } else {
            gateView = Ui.ink(this, 0, "Ta dose du jour est finie", "YouTube revient " + store.reopening() + ".");
        }
        gateView.setElevation(dp(10));
        stage.addView(gateView, fill());
    }

    // --- Navigation ---

    /** Le panneau du menu : logos rouges et écriture blanche, toujours sur fond sombre. */
    private void openMenu() {
        LinearLayout panel = Ui.column(this);
        panel.setPadding(dp(8), dp(8), dp(8), dp(8));
        GradientDrawable back = new GradientDrawable();
        back.setColor(0xF2161616);
        back.setCornerRadius(dp(26));
        panel.setBackground(back);
        PopupWindow menu = new PopupWindow(panel, dp(250), LayoutParams.WRAP_CONTENT, true);
        for (int i = 0; i < MENU.length; i++) {
            String address = MENU[i][1];
            TextView row = Ui.text(this, MENU[i][0], 17, Color.WHITE, true);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setMinHeight(dp(50));
            row.setPadding(dp(14), 0, dp(14), 0);
            row.setCompoundDrawablePadding(dp(16));
            row.setCompoundDrawablesRelativeWithIntrinsicBounds(MENU_ICONS[i], 0, 0, 0);
            row.setCompoundDrawableTintList(ColorStateList.valueOf(Ui.RED));
            row.setBackground(Ui.ripple(null));
            row.setOnClickListener(touched -> {
                menu.dismiss();
                open(address);
            });
            panel.addView(row);
        }
        menu.setElevation(dp(12));
        menu.setOutsideTouchable(true);
        menu.setOnDismissListener(() -> bar.settle());
        int[] place = new int[2];
        bar.getLocationInWindow(place);
        menu.showAtLocation(root, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL, 0, root.getHeight() - place[1] + dp(12));
        panel.setAlpha(0);
        panel.setTranslationY(dp(14));
        panel.animate().alpha(1).translationY(0).setDuration(160).start();
    }

    private void open(String address) {
        boolean whole = failed || signingIn;
        failed = false;
        if (whole) page.open(address); else page.go(address);
        refresh();
    }

    private void goBack() {
        // La connexion Google a ses propres étapes : on en sort d'un coup.
        if (!signingIn && page.canGoBack()) page.goBack(); else open("/");
    }

    private void forgetPage(String next) {
        path = next;
        reel = noVideo = later = covered = false;
        main = new Playing();
        setFull(false, true);
    }

    private void forgetEverything() {
        closeMini();
        CookieManager.getInstance().removeAllCookies(null);
        WebStorage.getInstance().deleteAllData();
        page.clearCache(true);
        showAvatar("");
        open("/");
    }

    // --- Ce que disent les pages ---

    @Override
    public void onMessage(Page from, JSONObject message) {
        String type = message.optString("type");
        boolean isMini = from == mini;
        if (!isMini && from != page) return;
        Playing state = isMini ? small : main;
        switch (type) {
            case "video":
                store.addVideo();
                break;
            case "left":
                state.left = message.optInt("seconds");
                break;
            case "speed":
                speed = message.optDouble("value", 1);
                config = ""; // les prochaines pages gardent cette vitesse
                break;
            case "avatar":
                if (!isMini) showAvatar(message.optString("url"));
                break;
            case "mini":
                if (!isMini) minimize();
                break;
            case "full":
                if (!isMini) setFull(message.optBoolean("on"), message.optBoolean("wide", true));
                break;
            case "page":
                String video = message.optString("video");
                if (isMini && (video.isEmpty() || message.optBoolean("noVideo"))) {
                    closeMini();
                    break;
                }
                state.video = video;
                state.ended = message.optBoolean("ended");
                state.stopped = message.optBoolean("stopped");
                background = message.optBoolean("background");
                if (isMini) {
                    boolean stopped = message.optBoolean("stopped");
                    toggle.setImageResource(stopped ? R.drawable.ic_play : R.drawable.ic_pause);
                    toggle.setContentDescription(stopped ? "Lire" : "Pause");
                    break;
                }
                path = message.optString("path", "/");
                reel = message.optBoolean("reel");
                noVideo = message.optBoolean("noVideo");
                later = message.optBoolean("later");
                covered = message.optBoolean("covered");
                if (waiting != message.optBoolean("waiting")) hold(!waiting);
                if (video.isEmpty()) lastList = message.optString("address", "/");
                else closeMini(); // une autre vidéo est ouverte
                break;
            default:
                return;
        }
        refresh();
    }

    @Override
    public void onProgress(Page from, int percent) {
        if (from != page) return;
        progress.setProgress(percent);
        progress.setVisibility(signingIn && percent < 100 ? View.VISIBLE : View.GONE);
    }

    @Override
    public void onStarted(Page from, Uri url) {
        if (from != page) return;
        failed = false;
        signingIn = Page.isSignIn(url);
        // Sur YouTube, c'est dose.js qui donne l'adresse. Ailleurs (connexion), elle vient d'ici.
        if (signingIn) {
            forgetPage(url.getPath() == null ? "/" : url.getPath());
            hold(false);
        }
        refresh();
    }

    @Override
    public void onFailed(Page from) {
        if (from != page) return;
        failed = true;
        hold(false);
        refresh();
    }

    @Override
    public void onGone(Page from) {
        // Android a fermé la page pour libérer de la mémoire.
        if (from == mini) {
            closeMini();
        } else if (from == page) {
            stage.removeView(page);
            page.destroy();
            forgetPage("/");
            page = new Page(this, script, this);
            stage.addView(page, 0, fill());
            config = "";
            refresh();
            page.open(lastList);
        }
    }

    private void showAvatar(String url) {
        if (url.equals(avatarUrl)) return;
        avatarUrl = url;
        if (!url.startsWith("https://")) {
            avatar.setTag("encre");
            avatar.setImageResource(R.drawable.ic_person);
            paint();
            refresh();
            return;
        }
        new Thread(() -> {
            try (InputStream in = new URL(url).openStream()) {
                Bitmap photo = BitmapFactory.decodeStream(in);
                if (photo == null) return;
                runOnUiThread(() -> {
                    if (!url.equals(avatarUrl)) return;
                    android.graphics.drawable.Drawable round = round(photo);
                    avatar.setTag(null);
                    avatar.setImageTintList(null);
                    avatar.setImageDrawable(round);
                });
            } catch (IOException e) { /* l'icône reste */ }
        }).start();
    }

    private android.graphics.drawable.Drawable round(Bitmap photo) {
        int side = Math.min(photo.getWidth(), photo.getHeight());
        Bitmap circle = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
        android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        paint.setShader(new android.graphics.BitmapShader(photo, android.graphics.Shader.TileMode.CLAMP, android.graphics.Shader.TileMode.CLAMP));
        new android.graphics.Canvas(circle).drawCircle(side / 2f, side / 2f, side / 2f, paint);
        return new android.graphics.drawable.BitmapDrawable(getResources(), circle);
    }

    /** Une vidéo continue hors de l'appli. */
    private boolean listening() {
        return background && !shown && !playing().video.isEmpty() && !playing().stopped;
    }

    private Page playingPage() { return main.video.isEmpty() && mini != null ? mini : page; }

    // --- Vidéo flottante, hors de l'appli ---

    private boolean canFloat() {
        return background && !playing().video.isEmpty() && !playing().stopped && gate.isEmpty() && welcome == null
            && getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE);
    }

    private PictureInPictureParams floatParams(boolean can) {
        boolean stopped = playing().stopped;
        String label = stopped ? "Lire" : "Pause";
        RemoteAction action = new RemoteAction(Icon.createWithResource(this, stopped ? R.drawable.ic_play : R.drawable.ic_pause),
            label, label, PendingIntent.getBroadcast(this, 0, new Intent(TOGGLE).setPackage(getPackageName()), PendingIntent.FLAG_IMMUTABLE));
        PictureInPictureParams.Builder params = new PictureInPictureParams.Builder()
            .setAspectRatio(new Rational(16, 9)).setActions(Collections.singletonList(action));
        if (Build.VERSION.SDK_INT >= 31) params.setAutoEnterEnabled(can);
        return params.build();
    }

    /** Prévient Android à l'avance : il fera flotter la vidéo dès que l'appli quitte l'écran. */
    private void prepareFloat() {
        boolean can = canFloat();
        String key = can + " " + playing().stopped;
        if (key.equals(floatKey) || !can && !floating && floatKey.isEmpty()) return;
        floatKey = key;
        setPictureInPictureParams(floatParams(can));
    }

    @Override
    protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (Build.VERSION.SDK_INT < 31 && canFloat()) enterPictureInPictureMode(floatParams(true));
    }

    @Override
    public void onPictureInPictureModeChanged(boolean on, Configuration next) {
        super.onPictureInPictureModeChanged(on, next);
        log("vidéo flottante " + on);
        floating = on;
        leaving = !on;
        top.setVisibility(on || full ? View.GONE : View.VISIBLE);
        if (on) {
            banner.setVisibility(View.GONE);
            hold(false);
            if (moving != null) moving.cancel();
        }
        // Seulement la vidéo dans la petite fenêtre. En plein écran, c'est déjà le cas.
        if (mini == null && !full) page.run("mini(" + on + ")");
        placeMini(on ? 0 : 1);
        refresh();
        if (!on && !started) halt();
    }

    /** La vidéo flottante a été fermée : elle s'arrête. */
    private void halt() {
        leaving = false;
        playing().stopped = true;
        playingPage().run("halt()");
        clock.removeCallbacks(tick);
        stopService(new Intent(this, PlayService.class));
        refresh();
    }

    // --- Plein écran ---

    private void setFull(boolean on, boolean isWide) {
        if (on == full) return;
        full = on;
        wide = isWide;
        log("plein écran " + on);
        laid = false;
        top.setVisibility(on ? View.GONE : View.VISIBLE);
        // En sortant, l'écran reste droit jusqu'à ce que le téléphone le soit aussi.
        setRequestedOrientation(!on ? ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            : wide ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
        if (on) {
            root.setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
            root.setBackgroundColor(Color.BLACK);
        } else {
            paint();
        }
    }

    /** Le téléphone tourne. `angle` : 0 droit, 90 et 270 couché. */
    private void tilted(int angle) {
        if (angle == OrientationEventListener.ORIENTATION_UNKNOWN) return;
        boolean upright = angle < 25 || angle > 335;
        if (Math.abs(angle - 90) < 25 || Math.abs(angle - 270) < 25) laid = true;
        if (!upright) return;
        if (full) {
            if (laid && wide) page.run("full(false)");
        } else if (getRequestedOrientation() == ActivityInfo.SCREEN_ORIENTATION_PORTRAIT) {
            setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
        }
    }

    @Override
    public void onFullscreen(View view, WebChromeClient.CustomViewCallback callback) {
        if (fullscreen != null) {
            root.removeView(fullscreen);
            fullscreen = null;
            if (fullscreenCallback != null) fullscreenCallback.onCustomViewHidden();
        }
        fullscreenCallback = callback;
        fullscreen = view;
        setRequestedOrientation(view == null ? ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            : ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        screen.setVisibility(view == null ? View.VISIBLE : View.INVISIBLE);
        if (view != null) {
            view.setBackgroundColor(Color.BLACK);
            root.addView(view, fill());
            root.setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
            root.setBackgroundColor(Color.BLACK);
        } else {
            paint();
            refresh();
        }
    }

    // --- Petit lecteur : la page de la vidéo rapetisse, une autre s'ouvre derrière ---

    private void buildControls() {
        controls = new FrameLayout(this);
        controls.setVisibility(View.GONE);
        controls.setContentDescription("Agrandir la vidéo");
        GestureDetector gestures = new GestureDetector(this, new GestureDetector.SimpleOnGestureListener() {
            @Override
            public boolean onDown(MotionEvent event) { return true; }

            @Override
            public boolean onSingleTapUp(MotionEvent event) { return controls.performClick(); }

            @Override
            public boolean onFling(MotionEvent from, MotionEvent to, float x, float y) {
                if (y > Math.abs(x)) closeMini(); else if (-y > Math.abs(x)) restore();
                return true;
            }
        });
        controls.setOnClickListener(view -> restore());
        controls.setOnTouchListener((view, event) -> gestures.onTouchEvent(event));
        toggle = Ui.icon(this, R.drawable.ic_pause, "Pause", Color.WHITE, view -> { if (mini != null) mini.run("toggle()"); });
        ImageButton close = Ui.icon(this, R.drawable.ic_close, "Fermer le petit lecteur", Color.WHITE, view -> closeMini());
        for (ImageButton button : new ImageButton[] {toggle, close}) {
            button.setBackground(Ui.ripple(Ui.pill(this, 0x8C000000, 0)));
            button.setPadding(dp(8), dp(8), dp(8), dp(8));
            button.setScaleType(ImageButton.ScaleType.FIT_CENTER);
            FrameLayout.LayoutParams place = at(Gravity.TOP | (button == toggle ? Gravity.START : Gravity.END), dp(36), dp(36));
            place.setMargins(dp(6), dp(6), dp(6), 0);
            controls.addView(button, place);
        }
        stage.addView(controls, at(Gravity.TOP | Gravity.LEFT, 0, 0));
    }

    private void minimize() {
        if (mini != null || main.video.isEmpty() || reel) return;
        mini = page;
        small = main;
        mini.small = true;
        mini.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        mini.run("mini(true)");
        page = new Page(this, script, this);
        stage.addView(page, 0, fill());
        forgetPage("/");
        config = "";
        refresh();
        hold(lastList.equals("/") || lastList.startsWith("/feed/subscriptions"));
        page.open(lastList);
        slide(0, 1);
    }

    private void restore() {
        if (mini == null) return;
        Page old = page;
        page = mini;
        mini = null;
        failed = signingIn = false;
        hold(false);
        forgetPage("/watch");
        main = small;
        small = new Playing();
        page.small = false;
        page.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_AUTO);
        page.run("mini(false)");
        progress.setVisibility(View.GONE);
        refresh();
        discard(old);
        place(page, 0);
    }

    private void closeMini() {
        if (mini == null) return;
        Page old = mini;
        mini = null;
        small = new Playing();
        discard(old);
        refresh();
    }

    private void discard(Page old) {
        if (moving != null) moving.cancel();
        stage.removeView(old);
        // Pas pendant un de ses propres messages.
        stage.post(old::destroy);
    }

    private void slide(float from, float to) {
        if (moving != null) moving.cancel();
        moving = ValueAnimator.ofFloat(from, to);
        moving.setDuration(260);
        moving.addUpdateListener(animation -> placeMini((float) animation.getAnimatedValue()));
        moving.start();
    }

    private void placeMini(float part) {
        if (mini != null) place(mini, part);
    }

    /** `part` : 0 en grand, 1 en petit dans le coin. */
    private void place(Page target, float part) {
        int width = stage.getWidth(), height = stage.getHeight();
        if (width == 0) return;
        // La page garde sa taille : sinon YouTube rétrécit la vidéo. On n'en montre que le haut, réduit.
        int video = Math.round(width * 9 / 16f);
        float small = Math.min(width * 0.56f, dp(260)) / width;
        float scale = 1 + (small - 1) * part;
        float x = (width - dp(12) - width * small) * part;
        float y = Math.max(0, height - dp(92) - video * small) * part;
        target.setPivotX(0);
        target.setPivotY(0);
        target.setScaleX(scale);
        target.setScaleY(scale);
        target.setTranslationX(x);
        target.setTranslationY(y);
        target.cut(part == 0 ? null : new Rect(0, 0, width, Math.round(height + (video - height) * part)));
        if (part == 0) return;
        ViewGroup.LayoutParams size = controls.getLayoutParams();
        int w = Math.round(width * small), h = Math.round(video * small);
        controls.setTranslationX(x);
        controls.setTranslationY(y);
        if (size.width != w || size.height != h) {
            size.width = w;
            size.height = h;
            controls.post(controls::requestLayout);
        }
    }
}
