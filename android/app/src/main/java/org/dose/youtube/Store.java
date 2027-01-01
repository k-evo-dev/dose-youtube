package org.dose.youtube;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Réglages et compteurs, gardés seulement sur le téléphone. Mêmes règles que Options.swift. */
final class Store {
    static final String[] MODES = {"Léger", "Équilibré", "Strict"};
    static final String[] SUMMARIES = {
        "1 heure et 30 vidéos par jour, un Short à la fois, sans blocage la nuit.",
        "30 minutes et 10 vidéos par jour, aucun Short, bloqué de 22 h 30 à 7 h.",
        "15 minutes et 5 vidéos par jour, aucun Short, bloqué de 21 h 30 à 7 h 30."
    };

    private final SharedPreferences prefs;

    Store(Context context) {
        prefs = context.getSharedPreferences("dose", Context.MODE_PRIVATE);
    }

    // --- Réglages. Les durées sont en minutes, 0 veut dire « aucune limite ». ---

    boolean on(String key) {
        return prefs.getBoolean(key, !key.equals("hideSuggestions") && !key.equals("welcomed"));
    }

    int number(String key) {
        switch (key) {
            case "minutes": return prefs.getInt(key, 30);
            case "videos": return prefs.getInt(key, 10);
            case "nightStart": return prefs.getInt(key, 22 * 60 + 30);
            case "nightEnd": return prefs.getInt(key, 7 * 60);
            default: return prefs.getInt(key, 0);
        }
    }

    String text(String key) {
        switch (key) {
            case "reels": return prefs.getString(key, "block");
            case "look": return prefs.getString(key, "light");
            case "color": return prefs.getString(key, "#FFF1DC");
            case "photos": return prefs.getString(key, "color");
            default: return prefs.getString(key, "");
        }
    }

    List<String> list(String key) {
        List<String> items = new ArrayList<>();
        try {
            JSONArray saved = new JSONArray(prefs.getString(key, "[]"));
            for (int i = 0; i < saved.length(); i++) items.add(saved.getString(i));
        } catch (JSONException e) { /* liste vide */ }
        return items;
    }

    void set(String key, boolean value) { prefs.edit().putBoolean(key, value).apply(); }
    void set(String key, int value) { prefs.edit().putInt(key, value).apply(); }
    void set(String key, String value) { prefs.edit().putString(key, value).apply(); }
    void set(String key, List<String> value) { set(key, new JSONArray(value).toString()); }

    /** Un mode change les limites sans toucher à l'apparence ni aux suggestions. */
    void applyMode(int mode) {
        set("ads", true);
        set("reels", mode == 0 ? "single" : "block");
        set("minutes", new int[] {60, 30, 15}[mode]);
        set("videos", new int[] {30, 10, 5}[mode]);
        set("extra", mode != 2);
        set("night", mode != 0);
        if (mode > 0) {
            set("nightStart", mode == 1 ? 22 * 60 + 30 : 21 * 60 + 30);
            set("nightEnd", mode == 1 ? 7 * 60 : 7 * 60 + 30);
        }
    }

    /** Le mode qui correspond aux réglages, ou -1. */
    int mode() {
        for (int mode = 0; mode < 3; mode++) {
            if (on("ads") && text("reels").equals(mode == 0 ? "single" : "block")
                && number("minutes") == new int[] {60, 30, 15}[mode]
                && number("videos") == new int[] {30, 10, 5}[mode]
                && on("extra") == (mode != 2) && on("night") == (mode != 0)
                && (mode == 0 || number("nightStart") == (mode == 1 ? 1350 : 1290)
                    && number("nightEnd") == (mode == 1 ? 420 : 450))) return mode;
        }
        return -1;
    }

    // --- Compteurs ---

    private static String day(int back) {
        Calendar date = Calendar.getInstance();
        date.add(Calendar.DAY_OF_YEAR, -back);
        return String.format(Locale.ROOT, "%tF", date);
    }

    int seconds(int back) { return prefs.getInt("seconds " + day(back), 0); }
    int videos(int back) { return prefs.getInt("videos " + day(back), 0); }
    boolean extraTaken() { return prefs.getBoolean("extra " + day(0), false); }

    void addSecond() { set("seconds " + day(0), seconds(0) + 1); }
    void addVideo() { set("videos " + day(0), videos(0) + 1); }
    void takeExtra() { set("extra " + day(0), true); }

    /** On garde deux mois de bilan. */
    void forgetOldDays() {
        String oldest = day(60);
        SharedPreferences.Editor edit = prefs.edit();
        for (String key : prefs.getAll().keySet()) {
            int space = key.indexOf(' ');
            if (space > 0 && key.substring(space + 1).compareTo(oldest) < 0) edit.remove(key);
        }
        edit.apply();
    }

    /** Secondes restantes aujourd'hui, ou -1 sans limite. */
    int remaining() {
        int minutes = number("minutes");
        if (minutes == 0) return -1;
        return Math.max(0, minutes * 60 + (extraTaken() ? 300 : 0) - seconds(0));
    }

    boolean videosLeft() { return number("videos") == 0 || videos(0) < number("videos"); }

    // --- Heures ---

    private static int minuteOfDay() {
        Calendar now = Calendar.getInstance();
        return now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE);
    }

    boolean isNight() {
        int start = number("nightStart"), end = number("nightEnd"), now = minuteOfDay();
        if (!on("night") || start == end) return false;
        return start < end ? now >= start && now < end : now >= start || now < end;
    }

    private boolean grey() {
        int now = minuteOfDay();
        String photos = text("photos");
        return photos.equals("always") || photos.equals("evening") && (now >= 20 * 60 || now < 6 * 60);
    }

    String reopening() {
        return on("night") && number("nightStart") > number("nightEnd")
            ? "demain à " + hour(number("nightEnd")) : "demain";
    }

    static String hour(int minutes) {
        return minutes / 60 + " h" + (minutes % 60 == 0 ? "" : String.format(Locale.ROOT, " %02d", minutes % 60));
    }

    boolean dark() {
        return text("look").equals("dark") || text("look").equals("custom") && !Ui.isLight(Ui.color(text("color")));
    }

    int background() {
        switch (text("look")) {
            case "dark": return 0xFF0F0F0F;
            case "custom": return Ui.color(text("color"));
            default: return 0xFFFFFFFF;
        }
    }

    /** Ce que l'appli demande au site (voir Web/dose.js). */
    String config(boolean last, boolean paused) {
        try {
            return new JSONObject()
                .put("reels", text("reels")).put("ads", on("ads"))
                .put("suggestions", on("hideSuggestions")).put("sponsors", on("sponsors"))
                .put("comments", on("hideComments")).put("words", new JSONArray(list("words")))
                .put("channels", new JSONArray(list("channels"))).put("last", last).put("grey", grey())
                .put("color", text("look").equals("custom") ? text("color") : JSONObject.NULL)
                .put("videosLeft", videosLeft()).put("paused", paused).toString();
        } catch (JSONException e) {
            throw new IllegalStateException(e);
        }
    }
}
