package org.dose.youtube;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.net.Uri;
import android.view.MotionEvent;
import android.view.View;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.webkit.ScriptHandler;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;
import org.json.JSONException;
import org.json.JSONObject;

/** Une page de m.youtube.com avec les filtres de Web/dose.js. */
@SuppressLint("ViewConstructor")
final class Page extends WebView {
    interface Listener {
        void onMessage(Page page, JSONObject message);
        void onProgress(Page page, int percent);
        void onStarted(Page page, Uri url);
        void onFailed(Page page);
        void onGone(Page page);
        void onFullscreen(View view, WebChromeClient.CustomViewCallback callback);
    }

    static final String HOME = "https://m.youtube.com";
    private static final String FONT = HOME + "/dose-police.ttf";
    private static final Set<String> SITES = new HashSet<>(Arrays.asList(HOME, "https://www.youtube.com"));

    private final String script;
    private ScriptHandler installed;
    private String start = "";
    /** En petit, les touchers vont aux boutons de l'appli. */
    boolean small;

    @SuppressLint("SetJavaScriptEnabled")
    Page(Context context, String script, Listener listener) {
        super(context);
        this.script = script;
        WebSettings settings = getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        // Sans ces deux mots, le site voit Chrome, pas une fenêtre dans une appli.
        settings.setUserAgentString(settings.getUserAgentString().replace("; wv", "").replaceFirst("Version/[\\d.]+ ", ""));
        setOverScrollMode(OVER_SCROLL_NEVER);

        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            // Seules les pages de YouTube peuvent parler à l'appli.
            WebViewCompat.addWebMessageListener(this, "doseAndroid", SITES, (view, message, origin, mainFrame, reply) -> {
                if (!mainFrame || message.getData() == null) return;
                try {
                    listener.onMessage(this, new JSONObject(message.getData()));
                } catch (JSONException e) { /* message illisible */ }
            });
        }

        setWebViewClient(new WebViewClient() {
            /** La police de l'appli, pour les pages de YouTube. */
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                if (!FONT.equals(request.getUrl().toString())) return null;
                try {
                    return new WebResourceResponse("font/ttf", null, context.getAssets().open("nunito.ttf"));
                } catch (java.io.IOException e) {
                    return null;
                }
            }

            @Override
            public void onPageStarted(WebView view, String url, Bitmap icon) {
                MainActivity.log("commence " + url);
                // Très vieux WebView : les filtres arrivent un peu plus tard.
                if (installed == null && isYouTube(Uri.parse(url))) evaluateJavascript(start, null);
                listener.onStarted(Page.this, Uri.parse(url));
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                if (!request.isForMainFrame()) return false;
                Uri url = request.getUrl();
                // intent:// et autres : ne pas repartir vers l'appli officielle.
                if (!"https".equals(url.getScheme()) && !"http".equals(url.getScheme())) return true;
                Uri outside = outside(url);
                if (outside == null) return false;
                if (request.hasGesture()) leave(outside);
                return true;
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (!request.isForMainFrame()) return;
                MainActivity.log("erreur " + error.getErrorCode() + " " + error.getDescription());
                listener.onFailed(Page.this);
            }

            @Override
            public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                listener.onGone(Page.this);
                return true;
            }
        });
        setWebChromeClient(new WebChromeClient() {
            @Override
            public void onProgressChanged(WebView view, int percent) { listener.onProgress(Page.this, percent); }

            @Override
            public void onShowCustomView(View view, CustomViewCallback callback) { listener.onFullscreen(view, callback); }

            @Override
            public void onHideCustomView() { listener.onFullscreen(null, null); }
        });
    }

    /** Ces réglages seront là avant la prochaine page, et s'appliquent aussi à celle-ci. */
    void apply(String config, double speed) {
        start = "window.__doseConfig=" + config + ";window.__doseSpeed=" + speed + ";" + script;
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            if (installed != null) installed.remove();
            installed = WebViewCompat.addDocumentStartJavaScript(this, start, SITES);
        }
        run("apply(" + config + ")");
    }

    void run(String call) { evaluateJavascript("window.__dose&&window.__dose." + call + ";null", null); }

    /** Change de page sans recharger tout YouTube quand c'est possible : c'est bien plus rapide. */
    void go(String address) {
        String now = getUrl();
        if (now == null || !now.startsWith(HOME) || !address.startsWith("/")) {
            open(address);
            return;
        }
        evaluateJavascript("!!(window.__dose&&window.__dose.go(" + JSONObject.quote(address) + "))", done -> {
            if (!"true".equals(done)) open(address);
        });
    }

    void open(String address) {
        MainActivity.log("ouvre " + address);
        loadUrl(address.startsWith("/") ? HOME + address : address);
    }

    /** Ne montrer que la vidéo, en haut de la page, ou toute la page. */
    void cut(Rect visible) { setClipBounds(visible); }

    @Override
    public boolean dispatchTouchEvent(MotionEvent event) { return !small && super.dispatchTouchEvent(event); }

    static boolean isYouTube(Uri url) {
        String host = url.getHost();
        return host != null && (host.equals("youtu.be") || host.equals("youtube.com") || host.endsWith(".youtube.com"));
    }

    /** Pages de connexion et de consentement : jamais bloquées ni comptées. */
    static boolean isSignIn(Uri url) {
        String host = url.getHost();
        return host != null && host.contains(".google.") && (host.startsWith("accounts.") || host.startsWith("consent.")
            || host.equals("myaccount.google.com") || host.equals("gds.google.com"))
            || host != null && (host.equals("accounts.youtube.com") || host.equals("consent.youtube.com"));
    }

    /** L'adresse à ouvrir dans le navigateur, ou null si elle reste ici. */
    private static Uri outside(Uri url) {
        if (isYouTube(url) && "/redirect".equals(url.getPath())) {
            String target = url.getQueryParameter("q");
            return target != null && target.matches("https?://.*") ? Uri.parse(target) : url;
        }
        return isYouTube(url) || isSignIn(url) ? null : url;
    }

    private void leave(Uri url) {
        try {
            getContext().startActivity(new Intent(Intent.ACTION_VIEW, url));
        } catch (android.content.ActivityNotFoundException e) { /* pas de navigateur */ }
    }
}
