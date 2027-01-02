// Dose YouTube : applique les options de l'appli sur le site officiel de YouTube (m.youtube.com).
// L'appli fournit window.__doseConfig avant chaque page, puis appelle window.__dose.apply(config).
(function () {
  // Mots affichés par YouTube sur une pub. À compléter si une pub passe.
  var AD_WORDS = ["sponsorisé", "sponsorisée", "sponsored", "annonce", "annonces"];

  // Balises de YouTube. À corriger ici si le site change.
  var ADS = "ad-slot-renderer,ytm-ad-slot-renderer,ytm-companion-slot,ytm-promoted-sparkles-web-renderer," +
    "ytm-promoted-sparkles-text-search-renderer,ytm-promoted-video-renderer," +
    "ytm-rich-item-renderer:has(ad-slot-renderer),ytm-rich-item-renderer:has(ytm-ad-slot-renderer)";
  var SHORTS = "ytm-reel-shelf-renderer,ytm-shorts-lockup-view-model,ytm-pivot-bar-item-renderer:has(.pivot-shorts)," +
    "grid-shelf-view-model:has(a[href^='/shorts/']),ytm-rich-section-renderer:has(a[href^='/shorts/'])," +
    "ytm-rich-item-renderer:has(a[href^='/shorts/']),ytm-video-with-context-renderer:has(a[href^='/shorts/'])," +
    "ytm-compact-video-renderer:has(a[href^='/shorts/'])";
  var SUGGESTIONS = "ytm-item-section-renderer[section-identifier='related-items']," +
    ".ytp-endscreen-content,.ytp-ce-element,.ytp-suggestion-set,.ytp-pause-overlay";
  var COMMENTS = "ytm-item-section-renderer:has(comments-entry-point-teaser-view-model)," +
    "ytm-item-section-renderer:has(ytm-comments-entry-point-header-renderer)," +
    "reel-action-bar-view-model button-view-model:has([aria-label*='comment' i])";
  var ITEMS = "ytm-rich-item-renderer,ytm-video-with-context-renderer,ytm-compact-video-renderer," +
    "yt-lockup-view-model,ytm-shorts-lockup-view-model";
  // Thèmes en haut des listes, bandeaux d'information et offres Premium.
  var EXTRAS = "ytm-feed-filter-chip-bar-renderer,ytm-related-chip-cloud-renderer,ytm-info-panel-container-renderer," +
    "ytm-mealbar-promo-renderer,ytm-statement-banner-renderer,ytm-rich-section-renderer:has(ytm-statement-banner-renderer)," +
    "ytm-compact-link-renderer:has(a[href*='/premium']),ytm-button-renderer:has(a[href*='/premium'])";
  var OFFERS = "ytm-compact-link-renderer,ytm-menu-item,yt-list-item-view-model,ytm-menu-navigation-item-renderer";
  var SPEEDS = [1, 1.2, 1.25, 1.5, 1.6, 1.75, 1.8, 2, 2.2, 2.25, 2.5, 3];
  // Une seule ligne de choix. MAX s'arrête à 1440p : aucun iPhone n'affiche la 4K.
  var QUALITIES = [["480p", "large"], ["720p", "hd720"], ["1080p", "hd1080"], ["MAX", "hd1440"]];
  var LEVELS = ["tiny", "small", "medium", "large", "hd720", "hd1080", "hd1440"]; // noms de YouTube, en ordre

  function clean(text) {
    return (text || "").replace(/[\u200b-\u200f\u2060\ufeff\u00ad]/g, "").replace(/\s+/g, " ").trim().toLowerCase();
  }

  function shortId(path) {
    var m = path.match(/^\/shorts\/([\w-]+)\/?$/);
    return m ? m[1] : null;
  }

  // La vidéo ouverte (normale ou Short), ou null.
  function videoId(path, search) {
    if (/^\/watch\/?$/.test(path)) return new URLSearchParams(search).get("v");
    return shortId(path);
  }

  function isLater(path, search) {
    return /^\/playlist\/?$/.test(path) && new URLSearchParams(search).get("list") === "WL";
  }

  // Sans accents, pour comparer des mots : « Télé » et « tele » sont pareils.
  function plain(text) {
    return clean(text).normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^\p{L}\p{N}]+/gu, " ").trim();
  }

  // Un mot bloqué compte s'il commence un mot du titre : « foot » masque « football », « art » ne masque pas « départ ».
  function unwanted(title, channels, config) {
    var text = " " + plain(title);
    var names = channels.map(plain);
    return (config.words || []).some(function (w) { w = plain(w); return w && text.indexOf(" " + w) >= 0; }) ||
      (config.channels || []).some(function (c) { c = plain(c); return c && names.indexOf(c) >= 0; });
  }

  // Enlève les pubs des réponses de YouTube avant que son lecteur ne les voie.
  function withoutAds(data) {
    if (!data || typeof data !== "object") return data;
    if (Array.isArray(data)) {
      if (data.length < 20) data.forEach(withoutAds);
      return data;
    }
    ["adPlacements", "playerAds", "adSlots", "adBreakHeartbeatParams"].forEach(function (key) {
      if (key in data) delete data[key];
    });
    if (data.playerResponse) withoutAds(data.playerResponse);
    return data;
  }

  // Passages sponsorisés triés, et réunis quand ils se touchent.
  function joined(segments) {
    return segments.slice().sort(function (a, b) { return a[0] - b[0]; }).reduce(function (list, next) {
      var last = list[list.length - 1];
      if (last && next[0] <= last[1] + 0.5) last[1] = Math.max(last[1], next[1]);
      else list.push([next[0], next[1]]);
      return list;
    }, []);
  }

  // Où sauter, ou null. `from` : où la lecture a commencé, ou repris après un toucher sur la barre.
  // Toucher l'intérieur d'un passage le fait donc lire normalement.
  function sponsorEnd(segments, from, now) {
    for (var i = 0; i < segments.length; i++) {
      if (from < segments[i][0] && now >= segments[i][0] && now < segments[i][1] - 0.3) return segments[i][1];
    }
    return null;
  }

  // La qualité demandée, ou la meilleure en dessous si la vidéo ne l'a pas.
  function qualityFor(wanted, available) {
    for (var i = LEVELS.indexOf(wanted); i >= 0; i--) {
      if (available.indexOf(LEVELS[i]) >= 0) return LEVELS[i];
    }
    return "auto";
  }

  // Une offre payante de YouTube : Premium, ou son téléchargement réservé aux abonnés.
  function isOffer(text) {
    text = clean(text);
    return text.length < 60 && (/\bpremium\b/.test(text) || /^(télécharger|download)$/.test(text));
  }

  // Le bleu de YouTube, remplacé par nos couleurs. Null si ce n'est pas du bleu.
  function withoutBlue(value, dark) {
    var hex = /^\s*#([0-9a-f]{6})\s*$/i.exec(value || "");
    var rgb = /^\s*rgba?\((\d+),\s*(\d+),\s*(\d+)\s*(?:,\s*1\s*)?\)\s*$/.exec(value || "");
    var c = hex ? [0, 2, 4].map(function (i) { return parseInt(hex[1].substr(i, 2), 16); }) : rgb ? rgb.slice(1, 4).map(Number) : null;
    if (!c || c[2] !== Math.max.apply(null, c) || c[2] - Math.min.apply(null, c) < 30 || c[2] - c[1] < 12) return null;
    var light = (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255;
    if (light > 0.85) return "#fde4e8";
    if (light < 0.3 && c[2] < 100) return "#3a1a20";
    return dark ? "#ff7a8a" : "#c4001f";
  }

  // Les préférences de YouTube avec le mode ambiant, ou null s'il est déjà activé.
  function withAmbient(pref) {
    var part = /(^|&)f7=([0-9a-f]+)/i.exec(pref || "");
    var bits = part ? parseInt(part[2], 16) : 0;
    if (!(Math.floor(bits / 64) % 2)) return null;
    return pref.replace(part[0], part[1] + "f7=" + (bits - 64).toString(16));
  }

  // Le choix « supprimer » du menu d'une vidéo, dans l'historique ou une playlist. Jamais « tout effacer ».
  function isRemove(text) {
    text = clean(text);
    return text.length < 90 && /^(supprimer|retirer|enlever|effacer|remove|delete)\b/.test(text) && !/\b(tout|toute|toutes|tous|all)\b/.test(text);
  }

  // « Toutes les vues de cette vidéo ont été supprimées de l'historique », quelle que soit sa forme.
  function isNote(text) {
    text = clean(text);
    return text.length < 180 && /(supprim|retir|effac)ée?s?(?![a-zé])|\b(removed|deleted)\b/.test(text) &&
      /vues?\b|vidéo|historique|playlist|regarder plus tard|\b(views?|video|history|watch later)\b/.test(text);
  }

  // La vidéo dont une adresse de YouTube annonce la lecture, ou null.
  function viewOf(address) {
    var m = /\/(?:api\/stats\/(?:playback|watchtime|delayplay|atr)|ptracking)\?(.*)/.exec(address);
    if (!m) return null;
    var query = new URLSearchParams(m[1]);
    return query.get("docid") || query.get("video_id");
  }

  function clock(seconds) {
    seconds = Math.max(0, Math.floor(seconds));
    var two = function (n) { return (n < 10 ? "0" : "") + n; };
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60;
    return (h ? h + ":" + two(m) : m) + ":" + two(seconds % 60);
  }

  // Adresse vers laquelle rediriger, ou null. `first` : le Short ouvert en premier.
  function redirect(path, config, first) {
    var home = config.suggestions ? "/feed/subscriptions" : "/";
    if (path === "/" && config.suggestions) return home;
    if (config.reels === "all") return null;
    if (/^\/shorts\/?$/.test(path)) return home;
    var id = shortId(path);
    if (!id) return null;
    if (config.reels === "block") return home;
    return first && first !== id ? "/shorts/" + first : null;
  }

  // Mélange la couleur choisie avec du noir ou du blanc.
  function palette(hex) {
    var n = parseInt(hex.slice(1), 16);
    var bg = [n >> 16 & 255, n >> 8 & 255, n & 255];
    var light = (0.299 * bg[0] + 0.587 * bg[1] + 0.114 * bg[2]) > 140;
    var ink = light ? [20, 16, 28] : [248, 246, 252];
    var mix = function (part) {
      return "rgb(" + bg.map(function (c, i) { return Math.round(c + (ink[i] - c) * part); }).join(", ") + ")";
    };
    return { page: mix(0), raised: mix(0.07) };
  }

  // Boutons et barre du lecteur. Vu : le rouge des boutons. Pas encore vu : gris. Sponsor : rouge très foncé.
  var PLAYER = "player-autonav-toggle{display:none!important}" +
    ".ytProgressBarLineProgressBarPlayed,.ytChapteredProgressBarChapteredPlayerBarFill{background:#e6002e!important}" +
    ".ytProgressBarLineProgressBarBackground,.ytChapteredProgressBarChapteredPlayerBarChapter{background:#8d8d8d!important;opacity:1!important}" +
    ".ytProgressBarLineProgressBarLoaded,.ytChapteredProgressBarChapteredPlayerBarLoaded{background:#b4b4b4!important;opacity:1!important}" +
    ".ytProgressBarLineHost,.ytProgressBarLineProgressBarLine{height:5px!important}" +
    ".ytProgressBarPlayheadProgressBarPlayheadDot{background:#e6002e!important}" +
    // YouTube décale le rond près des bords : on le garde pile au bout du rouge.
    "yt-progress-bar-playhead{transform:translateX(-50%)!important}" +
    "yt-chaptered-progress-bar-line{position:relative}" +
    ".dose-sponsor{position:absolute;top:0;bottom:0;min-width:3px;background:#6b0014;z-index:2;pointer-events:none}" +
    // YouTube ne colore que le chapitre en cours : notre barre couvre toute la vidéo.
    ".dose-seen{position:absolute;top:0;bottom:0;left:0;background:#e6002e;z-index:1;pointer-events:none}" +
    "yt-chaptered-progress-bar-line:has(.dose-seen) .ytChapteredProgressBarChapteredPlayerBarFill{background:transparent!important}" +
    // Les réglages de YouTube font double emploi avec nos boutons, et ne s'ouvrent pas en plein écran.
    ".player-settings-icon,.ytp-settings-button{display:none!important}" +
    "#dose-tools{position:absolute;left:10px;top:6px;z-index:5;display:flex;gap:6px;pointer-events:auto}" +
    "#dose-tools button,#dose-panel button{all:unset;box-sizing:border-box;cursor:pointer;color:#fff;text-align:center;" +
      "font:600 13px/1 -apple-system,Roboto,sans-serif;-webkit-tap-highlight-color:transparent}" +
    "#dose-tools button{height:40px;min-width:40px;padding:0 9px;border-radius:20px;background:#0008;display:flex;" +
      "align-items:center;justify-content:center;gap:5px}" +
    "#dose-tools button[data-on]{background:#e6002e}" +
    "#dose-tools svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}" +
    "#dose-tools .dose-floating path:last-child{fill:currentColor}" +
    "#dose-panel{position:absolute;inset:0;z-index:20;display:grid;grid-template-columns:repeat(4,68px);gap:8px;" +
      "place-content:center;background:#000c;pointer-events:auto}" +
    "#dose-panel button{height:44px;line-height:44px;border-radius:22px;background:#fff2;font-size:15px}" +
    "#dose-panel button[data-on]{background:#e6002e}" +
    "#dose-note{position:absolute;right:12px;bottom:64px;z-index:20;padding:8px 14px;border-radius:18px;background:#000c;" +
      "color:#fff;font:600 13px/1.2 -apple-system,Roboto,sans-serif;pointer-events:none}" +
    ".ytwPlayerTimeDisplayTimeChunks{flex-shrink:0!important;max-width:none!important;white-space:nowrap!important}" +
    ".dose-left{margin-left:8px;opacity:.8}" +
    // Petit lecteur : l'appli réduit toute la page, qui ne montre plus que la vidéo.
    "html[data-dose-mini],html[data-dose-mini] body{overflow:hidden!important;background:#000!important}" +
    "html[data-dose-mini] body>:not(#player-container-id){visibility:hidden!important}" +
    "html[data-dose-mini] #player-container-id{top:0!important;transform:none!important}" +
    "html[data-dose-mini] ytm-custom-control,html[data-dose-mini] #player-control-overlay{display:none!important}" +
    // Plein écran fait par nous : celui d'iOS met en pause en sortant et cache nos couleurs.
    "html[data-dose-full],html[data-dose-full] body{overflow:hidden!important;background:#000!important}" +
    "html[data-dose-full] body>:not(#player-container-id){visibility:hidden!important}" +
    "html[data-dose-full] #player-container-id{position:fixed!important;inset:0!important;z-index:9999!important;overflow:visible!important}" +
    "html[data-dose-full] #dose-tools{left:20px;top:14px}html[data-dose-full] .player-controls-top{top:8px!important;right:12px!important}" +
    // Le bandeau « À suivre » passe au-dessus de notre barre, et disparaît pour les mix que YouTube invente.
    ".playlist-entrypoint-background-protection{display:none!important}ytm-playlist-panel-entry-point{bottom:96px!important}" +
    "html[data-dose-mix] ytm-playlist-engagement-panel{display:none!important}" +
    // La miniature, en attendant que la vidéo commence.
    "#dose-cover{position:absolute;inset:0;z-index:2;background:#000 center/cover no-repeat;pointer-events:none;transition:opacity .2s}";

  // Lecture, recherche et listes : texte net, sans bleu, police ronde.
  var LOOK = ":root{--dose-ink:#111;--dose-link:#c4001f}@media (prefers-color-scheme:dark){:root{--dose-ink:#fff;--dose-link:#ff7a8a}}" +
    (typeof window !== "undefined" && window.doseAndroid ?
      "@font-face{font-family:'Dose Nunito';font-weight:200 1000;src:url(https://m.youtube.com/dose-police.ttf)}" : "") +
    "html{-webkit-tap-highlight-color:transparent;accent-color:#e6002e}input,textarea{caret-color:#e6002e!important}" +
    "::selection{background:#e6002e66}" +
    "html :not(.ytp-caption-segment):not(.captions-text){font-family:ui-rounded,'SF Pro Rounded','Dose Nunito',system-ui,sans-serif!important}" +
    ".ytSuggestionComponentSuggestion{color:var(--dose-ink)!important;min-height:48px!important}" +
    ".ytSuggestionComponentText,.ytSuggestionComponentText *{color:var(--dose-ink)!important;font-size:16px!important;font-weight:600!important}" +
    ".ytSuggestionComponentText{padding-left:16px!important}" +
    ".ytSuggestionComponentQueryBuilderButton{background:transparent!important;color:var(--dose-ink)!important;width:44px!important;" +
      "align-items:center!important;justify-content:center!important;opacity:.7}" +
    // « Supprimer » devient une croix. Le mot reste lu par VoiceOver.
    ".ytSuggestionComponentRemoveLink{all:unset;box-sizing:border-box;width:44px;height:48px;flex:none;display:flex!important;align-items:center;" +
      "justify-content:center;font-size:0!important;text-decoration:none!important;color:var(--dose-ink)!important;cursor:pointer}" +
    ".ytSuggestionComponentRemoveLink::before{content:'\\2715';font-size:17px;font-weight:600;opacity:.75}" +
    ".ytSearchboxComponentInput{font-weight:600!important}" +
    ".ytSearchboxComponentInputBoxDark.ytSearchboxComponentInputBoxHasFocus{border-color:#e6002e!important}" +
    "[class*='LinkCallToActionColor'],a [style*='rgb(62, 166, 255)'],a[style*='rgb(62, 166, 255)']," +
      "a [style*='rgb(6, 95, 212)'],a[style*='rgb(6, 95, 212)']{color:var(--dose-link)!important}" +
    ".ytSpecButtonShapeNextCallToAction.ytSpecButtonShapeNextFilled{background:#e6002e!important;color:#fff!important}" +
    ".ytp-paid-content-overlay-indicator{background:#e6002e!important}" +
    // Enregistrer, à côté des trois points.
    ".dose-save{all:unset;box-sizing:border-box;flex:none;width:34px;height:48px;display:flex;align-items:center;justify-content:center;" +
      "color:var(--dose-ink);cursor:pointer;-webkit-tap-highlight-color:transparent}" +
    // La place des 3 points est réservée, même avant leur chargement.
    ".dose-save+*{flex:none;min-width:40px}" +
    "yt-lockup-metadata-view-model .dose-save{margin:-4px 0 0 auto}" +
    "yt-lockup-metadata-view-model .dose-save+*{position:static!important;margin:0!important}" +
    ".dose-save svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}" +
    ".dose-save[data-on]{color:#e6002e}.dose-save[data-on] svg{fill:currentColor}" +
    "html[data-dose-quiet] bottom-sheet-container{opacity:0!important;pointer-events:none!important}" +
    // Supprimer en glissant.
    "[data-dose-gone]{display:none!important}" +
    "#dose-trash{position:absolute;right:8px;z-index:5;background:#6b0014;color:#fff;display:flex;align-items:center;justify-content:center;" +
      "overflow:hidden;pointer-events:none;border-radius:20px;transition:background .15s}#dose-trash[data-on]{background:#e6002e}" +
    "#dose-trash svg{flex:none;width:30px;height:30px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;" +
      "transition:transform .18s ease-out}#dose-trash[data-on] svg{transform:scale(1.15)}" +
    // Le couvercle s'ouvre quand on peut lâcher.
    "#dose-trash path:first-child{transform-origin:5px 7px;transition:transform .18s ease-out}#dose-trash[data-on] path:first-child{transform:rotate(-14deg)}" +
    // « Toutes les vues de cette vidéo ont été supprimées » : on le voit déjà.
    "html[data-dose-hush] :is(snackbar-container,c3-toast){display:none!important}" +
    // YouTube écrit aussi ce message à la place de la vidéo, dans la liste.
    "html[data-dose-lists] :is(.ytDismissibleItemReplacedContent,notification-multi-action-renderer,notification-text-renderer," +
      "ytm-notification-multi-action-renderer,ytm-notification-text-renderer,[data-dose-note]){display:none!important}" +
    "html[data-dose-lists] :is(" + ITEMS + "):has(.ytDismissibleItemReplacedContent){display:none!important}" +
    "#dose-say{position:fixed;left:50%;bottom:120px;transform:translateX(-50%);z-index:30;padding:11px 18px;border-radius:22px;" +
      "background:#1c1c1c;color:#fff;font-size:15px;font-weight:600;white-space:nowrap;pointer-events:none}" +
    // Un fondu entre les pages.
    "@keyframes dose-in{from{opacity:0}to{opacity:1}}html[data-dose-turn] #app{animation:dose-in .24s ease-out}" +
    "@media (prefers-reduced-motion:reduce){html[data-dose-turn] #app{animation:none}}";

  // Toutes les règles de style, selon les réglages.
  function css(config) {
    var hide = "{display:none!important}";
    // La barre du bas est celle de l'appli. Celle du site reste en place, invisible, pour y lire la photo de profil.
    var out = "ytm-pivot-bar-renderer{visibility:hidden!important;pointer-events:none!important}" +
      "ytm-app{padding-bottom:96px!important}" + EXTRAS + hide +
      "ytm-button-renderer:has(a[href^='vnd.youtube']),ytm-button-renderer:has(a[href^='intent:'])" + hide + "[data-dose-hide]" + hide;
    if (config.ads) out += ADS + hide;
    if (config.reels === "block") out += SHORTS + hide;
    if (config.suggestions) out += SUGGESTIONS + hide;
    if (config.comments) out += COMMENTS + hide;
    out += PLAYER + LOOK;
    if (config.grey) out += "img,video{filter:grayscale(1)!important}";
    if (config.color) {
      var colors = palette(config.color);
      out += "html,ytm-mobile-topbar-renderer,ytm-info-panel-container-renderer,ytm-feed-filter-chip-bar-renderer,.chip-bar{background-color:" +
        colors.page + "!important}" +
        ".ytSpecBottomSheetLayoutContentWrapper,ytm-engagement-panel{background-color:" + colors.raised + "!important}";
    }
    return out;
  }

  // Seulement les images de profil servies par Google.
  function isAvatar(url) {
    return /^https:\/\/([\w-]+\.)*(ggpht\.com|googleusercontent\.com)\//.test(url || "");
  }

  if (typeof module !== "undefined") {
    module.exports = { redirect: redirect, palette: palette, shortId: shortId, videoId: videoId,
      isLater: isLater, css: css, isAvatar: isAvatar, clean: clean,
      unwanted: unwanted, withoutAds: withoutAds, joined: joined, sponsorEnd: sponsorEnd, isOffer: isOffer, withoutBlue: withoutBlue, withAmbient: withAmbient, isRemove: isRemove, viewOf: viewOf, isNote: isNote, qualityFor: qualityFor, clock: clock };
    return;
  }
  if (!/^(www\.|m\.)?youtube\.com$/.test(location.hostname)) return;
  if (window.__dose) return;

  var config = window.__doseConfig ||
    { reels: "block", ads: true, suggestions: false, sponsors: true, comments: true, words: [], channels: [], last: false, grey: false, color: null, videosLeft: true, paused: false };
  var firstShort = null;
  var dirty = true;
  var lastPage = "";
  var lastAvatar = null;
  var watching = { id: null, seconds: 0, at: 0, from: -1, ended: false };
  var sponsors = { id: null, list: [] };
  var lastLeft = null;

  function send(message) {
    try {
      if (window.doseAndroid) window.doseAndroid.postMessage(JSON.stringify(message));
      else window.webkit.messageHandlers.dose.postMessage(message);
    } catch (e) { /* hors de l'appli */ }
  }

  // --- Mode ambiant toujours activé : YouTube note son arrêt dans le cookie PREF (f7, bit 0x40) ---

  function ambient() {
    var found = /(?:^|;\s*)PREF=([^;]*)/.exec(document.cookie);
    var next = found && withAmbient(found[1]);
    if (next) document.cookie = "PREF=" + next + ";domain=.youtube.com;path=/;max-age=31536000;secure";
  }
  ambient();

  // --- Pubs dans les vidéos : enlevées des réponses de YouTube ---

  var parse = JSON.parse;
  JSON.parse = function () {
    var data = parse.apply(this, arguments);
    return config.ads ? withoutAds(data) : data;
  };
  var readJson = Response.prototype.json;
  Response.prototype.json = function () {
    return readJson.call(this).then(function (data) { return config.ads ? withoutAds(data) : data; });
  };
  var firstResponse = window.ytInitialPlayerResponse;
  try {
    Object.defineProperty(window, "ytInitialPlayerResponse", {
      configurable: true,
      get: function () { return firstResponse; },
      set: function (data) { firstResponse = config.ads ? withoutAds(data) : data; }
    });
  } catch (e) { /* déjà défini par la page */ }

  // --- Aperçus des listes : YouTube n'en garde pas trace dans l'historique tant qu'on n'a pas touché la vidéo ---

  function isSecret(address) {
    if (videoId(location.pathname, location.search)) return false;
    var id = viewOf(address);
    return !!id && !opened[id];
  }
  var opened = {}; // les vidéos vraiment ouvertes : la fin de leur lecture doit encore partir
  var send204 = "/generate_204"; // une adresse vide de YouTube
  var openRequest = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (method, address) {
    var all = Array.from(arguments);
    if (isSecret(String(address))) { all[0] = "GET"; all[1] = send204; }
    return openRequest.apply(this, all);
  };
  var realFetch = window.fetch;
  window.fetch = function (request) {
    if (isSecret(String(request && request.url || request))) return Promise.resolve(new Response(null, { status: 204 }));
    return realFetch.apply(this, arguments);
  };
  var beacon = navigator.sendBeacon;
  if (beacon) navigator.sendBeacon = function (address) {
    return isSecret(String(address)) || beacon.apply(navigator, arguments);
  };

  // Si une pub passe quand même : on va à sa fin.
  function skipAd(video) {
    var button = document.querySelector(".ytp-ad-skip-button,.ytp-ad-skip-button-modern,.ytp-skip-ad-button");
    if (button) button.click();
    if (isFinite(video.duration) && video.currentTime < video.duration - 0.2) video.currentTime = video.duration;
  }

  // --- Apparence et éléments masqués ---

  var style = document.createElement("style");
  function paint() { style.textContent = css(config); }

  // YouTube change le nom de ses couleurs : on les reconnaît à leur teinte.
  var blues = document.createElement("style"), bluesKey = "";
  function paintBlues() {
    if (!document.body) return;
    var dark = matchMedia("(prefers-color-scheme:dark)").matches;
    var key = dark + " " + document.styleSheets.length;
    if (key === bluesKey) return;
    bluesKey = key;
    blues.textContent = "";
    var names = {}, now = getComputedStyle(document.documentElement), out = "";
    Array.from(document.styleSheets).forEach(function (sheet) {
      var rules;
      try { rules = sheet.cssRules; } catch (e) { return; } // feuille d'un autre site
      Array.from(rules).forEach(function (rule) {
        if (!rule.style || !/(^|,)\s*(:root|html|\[)/.test(rule.selectorText || "")) return;
        for (var i = 0; i < rule.style.length; i++) if (rule.style[i].slice(0, 2) === "--") names[rule.style[i]] = true;
      });
    });
    Object.keys(names).forEach(function (name) {
      var other = withoutBlue(now.getPropertyValue(name), dark);
      if (other) out += name + ":" + other + "!important;";
    });
    blues.textContent = "html{" + out + "}";
  }

  function titleOf(item) {
    var node = item.querySelector("h3,.media-item-headline");
    return node ? node.textContent : "";
  }
  // Le nom affiché et l'adresse @ de la chaîne.
  function channelsOf(item) {
    var names = [];
    var byline = item.querySelector(".ytmBadgeAndBylineRendererItemByline");
    if (byline) names.push(byline.textContent);
    var link = item.querySelector("a[href^='/@']");
    if (link) names.push(decodeURIComponent(link.getAttribute("href").slice(2).split(/[/?]/)[0]));
    return names;
  }

  // Pubs reconnues à leur étiquette, mots et chaînes à masquer.
  function scan() {
    // Tes playlists restent entières.
    showReused();
    hideNotes();
    var filtering = (config.words.length || config.channels.length) && location.pathname !== "/playlist";
    document.querySelectorAll(ITEMS).forEach(function (item) {
      var ad = !!filtering && unwanted(titleOf(item), channelsOf(item), config);
      if (config.ads) {
        item.querySelectorAll("span,badge-shape,ytm-badge").forEach(function (node) {
          if (!ad && node.textContent.length < 20 && AD_WORDS.indexOf(clean(node.textContent)) >= 0) ad = true;
        });
      }
      if (ad) item.setAttribute("data-dose-hide", "");
      else if (item.hasAttribute("data-dose-hide")) item.removeAttribute("data-dose-hide");
      addSave(item);
    });
    document.querySelectorAll("yt-video-metadata-carousel-view-model").forEach(function (box) {
      var title = box.querySelector("h2");
      var hide = config.comments && !!title && /^(commentaires|comments)/.test(clean(title.textContent));
      box.toggleAttribute("data-dose-hide", hide);
    });
    document.querySelectorAll(OFFERS).forEach(function (row) {
      if (isOffer(row.textContent)) row.setAttribute("data-dose-hide", "");
    });
  }

  // --- Enregistrer dans « À regarder plus tard », sans ouvrir le menu ---

  var SAVE = ["M6 4h12v16l-6-4.500L6 20z"];
  function addSave(item) {
    if (isLater(location.pathname, location.search) || item.querySelector(".dose-save")) return;
    var menu = item.querySelector(".media-item-menu,.YtmCompactMediaItemMenu,ytm-menu-renderer,.ytLockupMetadataViewModelMenuButton");
    var open = menu && menu.querySelector("button");
    if (!open || !item.querySelector("a[href*='/watch?']")) return;
    var node = button("Enregistrer dans À regarder plus tard", [icon(SAVE)], false, function (e) {
      e.preventDefault();
      e.stopPropagation();
      save(open, node);
    });
    node.className = "dose-save";
    menu.parentElement.insertBefore(node, menu);
  }

  // On passe par le menu de YouTube, caché le temps du geste : c'est lui qui enregistre ou supprime.
  // Un menu à la fois ; les gestes suivants attendent leur tour. `then` reçoit vrai si le choix a été trouvé.
  var waiting = [], choosing = false;
  function choose(open, wanted, then) {
    waiting.push([open, wanted, then]);
    nextChoice();
  }
  function nextChoice() {
    if (choosing || !waiting.length) return;
    choosing = true;
    var job = waiting.shift(), root = document.documentElement, tries = 0;
    var done = function () { choosing = false; root.removeAttribute("data-dose-quiet"); nextChoice(); };
    root.setAttribute("data-dose-quiet", "");
    job[0].click();
    var wait = setInterval(function () {
      var row = Array.from(document.querySelectorAll("bottom-sheet-container button,bottom-sheet-container yt-list-item-view-model"))
        .filter(function (n) { return job[1](n.textContent); }).pop();
      if (!row && ++tries < 25) return;
      clearInterval(wait);
      if (row) row.click();
      job[2](!!row);
      // Introuvable : le menu de YouTube s'affiche, et on choisit soi-même.
      if (row) setTimeout(done, 400); else done();
    }, 100);
  }

  function save(open, node) {
    if (node.hasAttribute("data-on")) return;
    choose(open, function (text) { return /regarder plus tard|watch later/.test(clean(text)); }, function (found) {
      // Sans compte, YouTube propose de se connecter : rien n'est enregistré.
      if (!found || window.ytcfg && window.ytcfg.get && window.ytcfg.get("LOGGED_IN") === false) return;
      node.setAttribute("data-on", "");
      node.setAttribute("aria-label", "Enregistré dans À regarder plus tard");
    });
  }

  // --- Historique et À regarder plus tard : glisser une vidéo vers la gauche la supprime ---

  function canRemove() {
    return /^\/feed\/history\/?$/.test(location.pathname) || isLater(location.pathname, location.search);
  }
  function linkOf(item) {
    var link = item.querySelector("a[href*='/watch?'],a[href^='/shorts/']");
    return link ? videoId(new URL(link.href).pathname, new URL(link.href).search) : null;
  }
  function menuOf(item) {
    var menu = item.querySelector(".media-item-menu,.YtmCompactMediaItemMenu,ytm-menu-renderer,.ytLockupMetadataViewModelMenuButton,ytm-bottom-sheet-renderer");
    return menu && menu.querySelector("button");
  }
  var swipe = null;
  function endSwipe(back) {
    if (!swipe) return;
    var s = swipe;
    swipe = null;
    if (s.trash) s.trash.remove();
    s.item.style.transition = back ? "transform .2s ease-out" : "";
    s.item.style.transform = "";
  }
  window.addEventListener("touchstart", function (e) {
    endSwipe(true);
    if (e.touches.length !== 1 || !canRemove() || !e.target.closest) return;
    var item = e.target.closest(ITEMS + ",ytm-playlist-video-renderer");
    if (!item || item.matches("ytm-shorts-lockup-view-model") || !linkOf(item) || !menuOf(item)) return;
    swipe = { item: item, x: e.touches[0].clientX, y: e.touches[0].clientY, by: 0, trash: null };
  }, { passive: true, capture: true });
  window.addEventListener("touchmove", function (e) {
    if (!swipe) return;
    var x = e.touches[0].clientX - swipe.x, y = e.touches[0].clientY - swipe.y;
    if (!swipe.trash) {
      if (Math.abs(x) < 8 && Math.abs(y) < 8) return;
      if (x > 0 || Math.abs(y) * 1.3 > Math.abs(x) || e.touches.length !== 1) { swipe = null; return; }
      var place = swipe.item.getBoundingClientRect();
      swipe.trash = document.createElement("div");
      swipe.trash.id = "dose-trash";
      swipe.trash.appendChild(icon(TRASH));
      swipe.trash.style.top = place.top + scrollY + 4 + "px";
      swipe.trash.style.height = place.height - 8 + "px";
      document.body.appendChild(swipe.trash);
      swipe.item.style.transition = "none";
    }
    if (e.cancelable) e.preventDefault();
    e.stopPropagation();
    swipe.by = Math.min(0, x);
    swipe.item.style.transform = "translateX(" + swipe.by + "px)";
    swipe.trash.style.width = Math.max(0, -swipe.by - 14) + "px";
    swipe.trash.toggleAttribute("data-on", -swipe.by > innerWidth * 0.3);
  }, { passive: false, capture: true });
  window.addEventListener("touchend", function (e) {
    if (!swipe || !swipe.trash) { swipe = null; return; }
    e.stopPropagation(); // ce n'est pas un toucher sur la vidéo
    if (e.cancelable) e.preventDefault();
    var item = swipe.item, id = linkOf(item), far = -swipe.by > innerWidth * 0.3;
    endSwipe(!far);
    if (far) remove(item, id);
  }, { passive: false, capture: true });
  window.addEventListener("touchcancel", function () { endSwipe(true); }, true);

  // La vidéo disparaît tout de suite. Si YouTube ne propose pas de la supprimer, elle revient.
  function remove(item, id) {
    item.setAttribute("data-dose-gone", id);
    choose(menuOf(item), isRemove, function (found) {
      if (found) return hush();
      item.removeAttribute("data-dose-gone");
      say("YouTube n’a pas pu la supprimer");
    });
  }
  var hushing = 0;
  function hush() {
    clearTimeout(hushing);
    document.documentElement.setAttribute("data-dose-hush", "");
    hushing = setTimeout(function () { document.documentElement.removeAttribute("data-dose-hush"); }, 9000);
  }
  // YouTube réutilise les mêmes cases pour d'autres vidéos : seule celle supprimée reste cachée.
  function showReused() {
    document.querySelectorAll("[data-dose-gone]").forEach(function (item) {
      var id = linkOf(item); // rien : YouTube y a mis son message, la case reste cachée
      if (id && id !== item.getAttribute("data-dose-gone")) item.removeAttribute("data-dose-gone");
    });
  }

  // Le message de YouTube n'a pas toujours le même nom de balise : on le reconnaît à son texte.
  var LISTS = "html,body,ytm-app,ytm-browse,lazy-list,ytm-item-section-renderer,ytm-section-list-renderer," +
    "ytm-single-column-browse-results-renderer,ytm-tab-renderer,ytm-playlist-video-list-renderer";
  function hideNotes() {
    if (!canRemove() || !document.body) return;
    document.querySelectorAll("[data-dose-note]").forEach(function (n) {
      if (linkOf(n) || !isNote(n.textContent)) n.removeAttribute("data-dose-note"); // case réutilisée
    });
    var texts = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), found = [];
    while (texts.nextNode()) if (/supprim|retir|effac|removed|deleted/i.test(texts.currentNode.data)) found.push(texts.currentNode.parentElement);
    found.forEach(function (n) {
      if (!n || n.closest("[data-dose-note],#dose-say,bottom-sheet-container,button,a,script,style,ytm-playlist-header-renderer")) return;
      var item = n.closest(ITEMS), top = null;
      if (item && linkOf(item)) return; // un titre de vidéo
      // Le plus grand bloc qui ne contient que ce message.
      for (; n && !n.matches(LISTS) && n.textContent.length < 400 && !linkOf(n); n = n.parentElement) if (isNote(n.textContent)) top = n;
      if (top) top.setAttribute("data-dose-note", "");
    });
  }
  // Juste après une suppression : caché avant d'être dessiné.
  new MutationObserver(function () {
    if (document.documentElement.hasAttribute("data-dose-hush")) hideNotes();
  }).observe(document, { childList: true, characterData: true, subtree: true });

  function say(text) {
    var old = document.getElementById("dose-say");
    if (old) old.remove();
    var node = document.createElement("div");
    node.id = "dose-say";
    node.setAttribute("role", "status");
    node.textContent = text;
    document.body.appendChild(node);
    setTimeout(function () { node.remove(); }, 2200);
  }
  var TRASH = ["M4.500 6.500h15M9.500 6.500V5a1.500 1.500 0 0 1 1.500-1.500h2A1.500 1.500 0 0 1 14.500 5v1.500",
    "M6 9.500l.7 9a2.200 2.200 0 0 0 2.200 2h6.200a2.200 2.200 0 0 0 2.200-2l.7-9", "M10.200 12.500v4.500", "M13.800 12.500v4.500"];

  // --- Vidéos : comptées une fois par jour, après 3 secondes de lecture ---

  // Gardées dans localStorage : le petit lecteur et la page derrière partagent le même compte.
  function counted() {
    try {
      var saved = JSON.parse(localStorage.getItem("dose-counted"));
      return saved.day === new Date().toDateString() ? saved.ids : [];
    } catch (e) { return []; }
  }
  function isCounted(id) { return counted().indexOf(id) >= 0; }

  function playing(e) {
    var video = e.target;
    if (!video || video.tagName !== "VIDEO") return;
    var id = videoId(location.pathname, location.search);
    var preview = id ? null : previewOf(video);
    if (config.paused || (!config.videosLeft && !((id || preview) && isCounted(id || preview)))) {
      video.pause();
      return;
    }
    drawSeen();
    if (!id) {
      if (sound && video.muted) unmute(video);
      return;
    }
    if (video.closest(".ad-showing")) { // le temps d'une pub ne compte pas comme une vidéo vue
      if (config.ads) skipAd(video);
      return;
    }
    if (watching.id !== id) {
      watching = { id: id, seconds: 0, at: video.currentTime, from: start(video.currentTime), ended: false };
      loadSponsors(id);
      tunePlayer(video);
    }
    if (e.type === "playing") {
      tunePlayer(video);
      if (video.currentTime < video.duration - 1) watching.ended = false;
    }
    var end = config.sponsors && sponsors.id === id && sponsorEnd(sponsors.list, watching.from, video.currentTime);
    if (end) {
      watching.from = end;
      moveTo(video, Math.min(end, (video.duration || end) - 0.3));
      note("Sponsor passé");
      return;
    }
    var step = video.currentTime - watching.at;
    watching.at = video.currentTime;
    if (video.muted) tunePlayer(video);
    showTime(video);
    if (step > 0 && step < 3) watching.seconds += step;
    if (watching.seconds >= 3) count(id);
  }

  function count(id) {
    if (isCounted(id)) return;
    keep("counted", JSON.stringify({ day: new Date().toDateString(), ids: counted().concat(id) }));
    send({ type: "video" });
  }

  // La vidéo d'un aperçu, que YouTube lance tout seul dans une liste. Elle ne compte jamais : il faut la toucher.
  function previewOf(video) {
    var box = video.closest("ytm-video-preview,#video-preview-portal") || video.closest(ITEMS);
    var link = box && box.querySelector("a[href*='/watch?'],a[href^='/shorts/']");
    if (!link) return null;
    var url = new URL(link.getAttribute("href"), location.href);
    return videoId(url.pathname, url.search);
  }
  // Le son activé sur une vidéo de l'accueil reste activé pour les suivantes.
  var sound = keep("sound") === "on";
  function unmute(video) {
    // Sans ce bouton (musique), YouTube impose le silence : insister ferait grésiller.
    var list = video.closest("ytm-video-preview,#video-preview-portal");
    if (!list || !list.querySelector(".ytmMuteButtonButton")) return;
    var p = video.closest(".html5-video-player");
    if (p && p.unMute) p.unMute();
    video.muted = false;
  }
  window.addEventListener("click", function (e) {
    if (!e.target.closest || !e.target.closest(".ytmMuteButtonButton,.ytp-unmute")) return;
    var list = e.target.closest("ytm-video-preview,#video-preview-portal");
    var video = list && list.querySelector("video");
    if (!video) return;
    sound = video.muted; // coupé avant le toucher : il va s'activer
    keep("sound", sound ? "on" : "off");
  }, true);
  ["play", "playing", "timeupdate"].forEach(function (name) {
    document.addEventListener(name, playing, true); // ces évènements ne remontent pas : capture
  });

  // --- Passages sponsorisés, signalés par la communauté SponsorBlock ---

  function start(time) { return time < 1.5 ? -1 : time; }

  // Un toucher sur la barre : la lecture repart de là, même au milieu d'un sponsor.
  document.addEventListener("seeking", function (e) {
    if (e.target.tagName === "VIDEO") watching.from = e.target.currentTime < 0.5 ? -1 : e.target.currentTime;
  }, true);

  function loadSponsors(id) {
    sponsors = { id: id, list: [] };
    if (!config.sponsors) return;
    // On n'envoie que le début d'une empreinte : le service ne sait pas quelle vidéo est regardée.
    crypto.subtle.digest("SHA-256", new TextEncoder().encode(id)).then(function (hash) {
      var prefix = Array.from(new Uint8Array(hash).slice(0, 2)).map(function (n) {
        return n.toString(16).padStart(2, "0");
      }).join("");
      return fetch("https://sponsor.ajay.app/api/skipSegments/" + prefix + "?category=sponsor&actionType=skip",
        { credentials: "omit", referrerPolicy: "no-referrer" });
    }).then(function (answer) { return answer.ok ? answer.json() : []; }).then(function (videos) {
      if (sponsors.id !== id) return;
      var found = videos.filter(function (v) { return v.videoID === id; })[0];
      sponsors.list = found ? joined(found.segments.map(function (s) { return s.segment; })) : [];
      drawSponsors();
    }).catch(function () { /* service injoignable : la vidéo se lit normalement */ });
  }

  function drawSponsors() {
    var video = document.querySelector("#movie_player video");
    var length = video && isFinite(video.duration) ? video.duration : 0;
    var id = videoId(location.pathname, location.search);
    var list = config.sponsors && length && sponsors.id === id ? sponsors.list : [];
    document.querySelectorAll(".ytProgressBarLineProgressBarLine,yt-chaptered-progress-bar-line").forEach(function (line) {
      var key = list.length ? id + length + list.join() : "";
      if ((line.getAttribute("data-dose") || "") === key) return;
      line.setAttribute("data-dose", key);
      line.querySelectorAll(".dose-sponsor").forEach(function (n) { n.remove(); });
      list.forEach(function (part) {
        var mark = document.createElement("div");
        mark.className = "dose-sponsor";
        mark.style.left = part[0] / length * 100 + "%";
        mark.style.width = (Math.min(part[1], length) - part[0]) / length * 100 + "%";
        line.appendChild(mark);
      });
    });
  }

  // La partie vue, sur toute la barre. Elle suit le rond de YouTube, et s'arrête donc toujours dessus.
  var heads = new MutationObserver(function (changes) { changes.forEach(function (c) { follow(c.target); }); });
  function follow(head) {
    var bar = head.closest("yt-progress-bar");
    var mark = bar && bar.querySelector(".dose-seen");
    if (mark && mark.style.width !== head.style.marginLeft) mark.style.width = head.style.marginLeft;
  }
  function drawSeen() {
    document.querySelectorAll("yt-chaptered-progress-bar-line:not(:has(.dose-seen))").forEach(function (line) {
      var bar = line.closest("yt-progress-bar");
      var head = bar && bar.querySelector("yt-progress-bar-playhead");
      if (!head) return;
      var mark = document.createElement("div");
      mark.className = "dose-seen";
      line.appendChild(mark);
      heads.observe(head, { attributes: true, attributeFilter: ["style"] });
      follow(head);
    });
  }

  function note(text) {
    var box = document.querySelector("ytm-custom-control");
    if (!box) return;
    var old = document.getElementById("dose-note");
    if (old) old.remove();
    var node = document.createElement("div");
    node.id = "dose-note";
    node.setAttribute("role", "status");
    node.textContent = text;
    box.appendChild(node);
    setTimeout(function () { node.remove(); }, 2000);
  }

  // --- Boutons du lecteur : enchaîner, vitesse, qualité ---

  function keep(name, value) {
    try {
      if (value !== undefined) localStorage.setItem("dose-" + name, value);
      return localStorage.getItem("dose-" + name);
    } catch (e) { return null; }
  }
  var repeat = keep("repeat") || "next"; // next : vidéo suivante, one : la même en boucle, off : s'arrêter
  var quality = keep("quality");
  if (!QUALITIES.some(function (q) { return q[1] === quality; })) quality = "hd1440";
  var speed = window.__doseSpeed || 1; // gardée par l'appli, revient à x1 à chaque ouverture

  function player() { return document.getElementById("movie_player"); }

  // Passer par le lecteur de YouTube : sinon il ne charge pas la suite et reste bloqué.
  function moveTo(video, time) {
    var p = player();
    if (p && p.seekTo) p.seekTo(time, true);
    else video.currentTime = time;
  }

  function setQuality() {
    var p = player();
    if (!p || !p.getAvailableQualityLevels || !p.setPlaybackQualityRange) return false;
    var available = p.getAvailableQualityLevels();
    if (!available.length) return false;
    var level = qualityFor(quality, available);
    p.setPlaybackQualityRange(level, level);
    return true;
  }

  var tuned = "";
  function tunePlayer(video) {
    if (video.playbackRate !== speed) video.playbackRate = speed;
    if (tuned !== watching.id && setQuality()) tuned = watching.id;
    // YouTube démarre parfois sans le son, avec un gros bouton blanc.
    var p = player();
    if (watching.seconds < 4 && p && p.unMute && (p.isMuted() || video.muted)) {
      p.unMute();
      video.muted = false;
    }
  }

  // L'appui long de YouTube (x2) ne doit jamais rester bloqué dans le petit lecteur.
  document.addEventListener("ratechange", function (e) {
    if (document.documentElement.hasAttribute("data-dose-mini") && e.target.playbackRate !== speed &&
      e.target.closest("#movie_player")) e.target.playbackRate = speed;
  }, true);

  // --- Miniature affichée pendant que la vidéo charge ---

  var shownCover = "";
  function drawCover() {
    var id = /^\/watch\/?$/.test(location.pathname) ? videoId(location.pathname, location.search) : "";
    if (id === shownCover) return;
    var place = id && document.querySelector("#player-container-id .player-size");
    if (id && !place) return;
    hideCover();
    shownCover = id;
    if (!id || !/^[\w-]{6,20}$/.test(id) || document.documentElement.hasAttribute("data-dose-mini")) return;
    var cover = document.createElement("div");
    cover.id = "dose-cover";
    cover.style.backgroundImage = "url(https://i.ytimg.com/vi/" + id + "/hq720.jpg),url(https://i.ytimg.com/vi/" + id + "/hqdefault.jpg)";
    place.appendChild(cover);
    // Une erreur de YouTube (vidéo indisponible…) doit rester visible.
    var tries = 0, wait = setInterval(function () {
      if (++tries < 30 && cover.isConnected && !document.querySelector("#movie_player.ytp-error,#movie_player .ytp-error,ytm-player-error-message-renderer")) return;
      clearInterval(wait);
      cover.remove();
    }, 500);
  }
  function hideCover() {
    var cover = document.getElementById("dose-cover");
    if (cover) cover.remove();
  }
  document.addEventListener("playing", function (e) {
    if (e.target.closest("#movie_player")) hideCover();
  }, true);

  // --- Plein écran : la page prend tout l'écran, l'appli tourne le téléphone ---

  var full = false;
  function setFull(on) {
    on = !!on && /^\/watch\/?$/.test(location.pathname);
    if (on === full) return;
    full = on;
    var video = document.querySelector("#movie_player video");
    [document.documentElement, document.body].forEach(function (node) {
      if (on) node.setAttribute("faux-fullscreen", "true"); else node.removeAttribute("faux-fullscreen");
    });
    document.documentElement.toggleAttribute("data-dose-full", on);
    send({ type: "full", on: on, wide: !video || !video.videoHeight || video.videoWidth >= video.videoHeight });
    [50, 400, 900].forEach(function (time) { setTimeout(function () { window.dispatchEvent(new Event("resize")); }, time); });
  }
  window.addEventListener("click", function (e) {
    if (!e.target.closest || !e.target.closest(".fullscreen-icon,.ytp-fullscreen-button")) return;
    if (!/^\/watch\/?$/.test(location.pathname)) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    setFull(!full);
  }, true);
  if (window.HTMLVideoElement && HTMLVideoElement.prototype.webkitEnterFullscreen) {
    HTMLVideoElement.prototype.webkitEnterFullscreen = HTMLVideoElement.prototype.webkitEnterFullScreen =
      function () { setFull(true); };
  }

  // --- Lecture en arrière-plan, au choix dans le lecteur ---

  var background = keep("background") === "on";
  var reallyHidden = Object.getOwnPropertyDescriptor(Document.prototype, "hidden").get;
  var pausedAt = 0, hiddenAt = 0;
  Object.defineProperty(document, "hidden", { configurable: true, get: function () { return !background && reallyHidden.call(document); } });
  Object.defineProperty(document, "visibilityState", { configurable: true,
    get: function () { return document.hidden ? "hidden" : "visible"; } });
  // Le téléphone coupe la vidéo en quittant l'appli : on la relance une fois. Une pause choisie reste une pause.
  // Android ferme la vidéo flottante : là, c'est une pause choisie.
  function halt() {
    var video = document.querySelector("#movie_player video");
    hiddenAt = pausedAt = 0;
    halted = Date.now();
    if (video) video.pause();
  }
  var halted = 0;
  // iPhone : la vidéo flotte au-dessus des autres applis, puis reprend sa place.
  // iOS ne l'accepte que dans l'appli, sur un vrai toucher : pas au moment où elle se ferme.
  function isFloating(video) { return video.webkitPresentationMode === "picture-in-picture"; }
  function float(on) {
    var video = document.querySelector("#movie_player video");
    if (!video || !video.webkitSetPresentationMode) return;
    if (!on) {
      if (isFloating(video)) video.webkitSetPresentationMode("inline");
      return;
    }
    if (config.paused) return;
    video.disablePictureInPicture = false;
    video.removeAttribute("disablepictureinpicture");
    if (video.webkitSupportsPresentationMode("picture-in-picture")) video.webkitSetPresentationMode("picture-in-picture");
  }
  window.addEventListener("webkitpresentationmodechanged", function (e) {
    if (background) e.stopImmediatePropagation(); // sinon YouTube la referme
  }, true);
  function resume() {
    var video = document.querySelector("#movie_player video");
    if (background && !config.paused && video && video.paused && !video.ended && Date.now() - pausedAt < 2500) {
      pausedAt = 0;
      video.play().catch(function () { /* le téléphone refuse */ });
    }
  }
  window.addEventListener("visibilitychange", function (e) {
    if (!background) return;
    e.stopImmediatePropagation();
    if (reallyHidden.call(document)) { hiddenAt = Date.now(); resume(); }
  }, true);
  document.addEventListener("pause", function (e) {
    if (!e.target.closest || !e.target.closest("#movie_player")) return;
    if (Date.now() - halted < 1000) return;
    pausedAt = Date.now();
    if (background && reallyHidden.call(document) && pausedAt - hiddenAt < 2500) setTimeout(resume, 80);
  }, true);

  // YouTube ne voit la fin d'une vidéo que s'il doit enchaîner. S'il ne le fait pas, on passe à la suite.
  window.addEventListener("ended", function (e) {
    var video = e.target;
    var id = videoId(location.pathname, location.search);
    if (!id || video.tagName !== "VIDEO" || video.closest(".ad-showing")) return;
    if (repeat === "next" && !config.last) {
      setTimeout(function () {
        var p = player();
        if (video.ended && !config.paused && videoId(location.pathname, location.search) === id && p && p.nextVideo) p.nextVideo();
      }, 1500);
      return;
    }
    e.stopImmediatePropagation();
    if (repeat === "one" && !config.last) {
      moveTo(video, 0);
      video.play();
    } else {
      watching.ended = true;
      check();
    }
  }, true);

  // YouTube interdit innerHTML : les icônes sont dessinées une par une.
  function icon(paths) {
    var svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("aria-hidden", "true");
    paths.forEach(function (d) {
      var path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("d", d);
      svg.appendChild(path);
    });
    return svg;
  }

  function button(label, content, on, action) {
    var node = document.createElement("button");
    node.type = "button";
    node.setAttribute("aria-label", label);
    if (on) node.setAttribute("data-on", "");
    content.forEach(function (c) { node.append(c); });
    node.addEventListener("click", action);
    return node;
  }

  // Un toucher sur nos boutons ne doit pas atteindre ceux de YouTube.
  function shield(node) {
    ["touchstart", "touchend", "pointerdown", "pointerup", "mousedown", "mouseup", "click"].forEach(function (name) {
      node.addEventListener(name, function (e) { e.stopPropagation(); });
    });
    return node;
  }

  var LOOP = ["M17 2l4 4-4 4", "M3 11V9a3 3 0 0 1 3-3h15", "M7 22l-4-4 4-4", "M21 13v2a3 3 0 0 1-3 3H3"];
  function drawTools() {
    var place = document.querySelector("#player-control-overlay .player-controls-top");
    if (!place || document.getElementById("dose-tools")) return;
    var box = shield(document.createElement("div"));
    box.id = "dose-tools";
    var redraw = function () { box.remove(); drawTools(); };

    var names = { next: "Enchaîner la vidéo suivante", one: "Relire cette vidéo en boucle", off: "S’arrêter à la fin" };
    box.append(button(names[repeat], [icon(repeat === "one" ? LOOP.concat("M11 10.500l1.500-1v5") : LOOP)], repeat !== "off",
      function () {
        repeat = { next: "one", one: "off", off: "next" }[repeat];
        keep("repeat", repeat);
        note(names[repeat]);
        redraw();
      }));

    // L'aiguille du compteur monte avec la vitesse.
    var turn = (-60 + (speed - 1) / 2 * 130) * Math.PI / 180;
    var needle = "M12 14L" + (12 + 6 * Math.sin(turn)).toFixed(1) + " " + (14 - 6 * Math.cos(turn)).toFixed(1);
    box.append(button("Vitesse : x" + speed, [icon(["M5 19.500a9.500 9.500 0 1 1 14 0", "M12 4.600v1.600", "M4.200 9.600l1.400.7",
      "M19.800 9.600l-1.400.7", needle]), "x" + speed], speed !== 1, function () {
      openPanel(SPEEDS.map(function (v) { return ["x" + v, v]; }), speed, "Vitesse", function (value) {
        speed = value;
        send({ type: "speed", value: value });
        var video = document.querySelector("#movie_player video");
        if (video) video.playbackRate = value;
        redraw();
      });
    }));

    var name = QUALITIES.filter(function (q) { return q[1] === quality; })[0][0];
    box.append(button("Qualité : " + name, [name], quality === "hd1440", function () {
      openPanel(QUALITIES, quality, "Qualité", function (value) {
        quality = value;
        keep("quality", value);
        setQuality();
        redraw();
      });
    }));
    var floating = button("Garder la vidéo à l’écran hors de l’appli", [icon(FLOATING)], background, function () {
      var video = document.querySelector("#movie_player video");
      var canFloat = video && video.webkitSetPresentationMode;
      background = canFloat ? !isFloating(video) : !background;
      if (canFloat) float(background);
      if (canFloat && background) setTimeout(function () {
        if (!isFloating(video)) note("L’iPhone n’a pas pu faire flotter cette vidéo");
      }, 1500);
      keep("background", background ? "on" : "off");
      note(background ? "La vidéo flotte, tu peux quitter l’appli" : "S’arrête hors de l’appli");
      check();
      redraw();
    });
    floating.className = "dose-floating";
    box.append(floating);
    place.parentElement.appendChild(box);
  }
  // Un écran, et la petite vidéo dans son coin.
  var FLOATING = ["M21 10V7a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h5", "M14.500 13.500h5.500a1 1 0 0 1 1 1V18a1 1 0 0 1-1 1h-5.500a1 1 0 0 1-1-1v-3.500a1 1 0 0 1 1-1z"];

  // Grille de choix par-dessus la vidéo. `items` : [texte, valeur].
  function openPanel(items, chosen, label, pick) {
    var box = document.querySelector("ytm-custom-control");
    if (!box || document.getElementById("dose-panel")) return;
    var panel = shield(document.createElement("div"));
    panel.id = "dose-panel";
    items.forEach(function (item) {
      panel.append(button(label + " " + item[0], [item[0]], item[1] === chosen, function () {
        panel.remove();
        pick(item[1]);
      }));
    });
    panel.addEventListener("click", function (e) { if (e.target === panel) panel.remove(); });
    box.appendChild(panel);
  }

  // Le temps restant, à côté de 21:41 / 43:46.
  function showTime(video) {
    if (!isFinite(video.duration)) return;
    var rest = video.duration - video.currentTime;
    var pill = document.querySelector("#player-control-overlay .ytwPlayerTimeDisplayTimeChunks > div");
    if (pill) {
      var node = pill.querySelector(".dose-left");
      if (!node) {
        node = document.createElement("span");
        node.className = "dose-left";
        pill.appendChild(node);
      }
      var text = "-" + clock(rest);
      if (node.textContent !== text) node.textContent = text;
    }
  }

  // L'appli prévient quand la vidéo dépasse le temps du jour.
  function sendLeft(id) {
    var video = id && document.querySelector("#movie_player video");
    var left = video && watching.id === id && isFinite(video.duration)
      ? Math.round((video.duration - video.currentTime) / (video.playbackRate || 1) / 5) * 5 : 0;
    if (left !== lastLeft) {
      lastLeft = left;
      send({ type: "left", seconds: left });
    }
  }

  // --- Petit lecteur : glisser la vidéo vers le bas ---

  var drag = null;
  function box() { return document.getElementById("player-container-id"); }
  // YouTube a déjà vu le doigt se poser : sans cela, il croit à un appui long et passe en x2.
  function letGo(e) {
    var t = e.changedTouches[0];
    try {
      e.target.dispatchEvent(new TouchEvent("touchcancel", { bubbles: true, cancelable: true, touches: [], targetTouches: [], changedTouches: [t] }));
    } catch (x) { /* vieux navigateur */ }
    [0, 300, 700].forEach(function (time) {
      setTimeout(function () {
        var video = document.querySelector("#movie_player video");
        if (video && video.playbackRate !== speed) video.playbackRate = speed;
      }, time);
    });
  }
  function release() {
    if (drag && drag.on && box()) box().style.transform = "";
    drag = null;
  }
  window.addEventListener("touchstart", function (e) {
    release();
    var t = e.target;
    if (e.touches.length !== 1 || !t.closest || !t.closest("#player-container-id")) return;
    if (t.closest("yt-progress-bar,#dose-tools,#dose-panel") || document.fullscreenElement) return;
    // La dernière vidéo du jour reste en grand.
    if (config.last || config.paused || !/^\/watch\/?$/.test(location.pathname)) return;
    drag = { x: e.touches[0].clientX, y: e.touches[0].clientY, by: 0, on: false };
  }, { passive: true, capture: true });
  window.addEventListener("touchmove", function (e) {
    if (!drag) return;
    if (e.touches.length !== 1) return release();
    var x = e.touches[0].clientX - drag.x, y = e.touches[0].clientY - drag.y;
    if (!drag.on) {
      if (Math.abs(x) < 4 && Math.abs(y) < 4) { if (y > 0 && e.cancelable) e.preventDefault(); return; }
      if (Math.abs(y) <= Math.abs(x) || (y < 0 && full)) { drag = null; return; }
      drag.on = true;
      drag.up = y < 0;
    }
    if (drag.up || full) { // vers le haut : plein écran ; vers le bas en plein écran : on en sort
      drag.by = y;
      if (e.cancelable) e.preventDefault();
      e.stopPropagation();
      return;
    }
    drag.by = Math.max(0, y);
    if (e.cancelable) e.preventDefault(); // sinon la page se recharge en tirant
    e.stopPropagation();
    box().style.transform = "translateY(" + drag.by + "px) scale(" + Math.max(0.7, 1 - drag.by / 900) + ")";
  }, { passive: false, capture: true });
  window.addEventListener("touchend", function (e) {
    if (!drag || !drag.on) { drag = null; return; }
    var far = drag.by > 70, up = drag.up, high = drag.by < -50;
    e.stopPropagation(); // ce n'est pas un toucher sur la vidéo
    if (e.cancelable) e.preventDefault();
    release();
    letGo(e);
    if (up) { if (high) setFull(true); } else if (far && full) setFull(false); else if (far) send({ type: "mini" });
  }, { passive: false, capture: true });
  window.addEventListener("touchcancel", function (e) { if (e.isTrusted) release(); }, true);

  // --- Un seul Short : pas de passage au suivant ---

  function commentsUnder(node) {
    for (var n = node; n && n !== document.body && n.nodeType === 1; n = n.parentElement) {
      var flow = getComputedStyle(n).overflowY;
      if ((flow === "auto" || flow === "scroll") && n.scrollHeight > n.clientHeight + 1) {
        return !n.querySelector("video");
      }
    }
    return false;
  }
  function hold(e) {
    if (config.reels !== "single" || !shortId(location.pathname)) return;
    if (e.target.closest && e.target.closest("yt-progress-bar,bottom-sheet-container,panel-container")) return;
    if (commentsUnder(e.target)) return;
    if (e.cancelable) e.preventDefault();
    e.stopImmediatePropagation();
  }
  window.addEventListener("touchmove", hold, { passive: false, capture: true });
  window.addEventListener("wheel", hold, { passive: false, capture: true });

  // --- Suivi de la page : YouTube change d'adresse sans recharger ---

  // Un menu ou les commentaires occupent le bas de l'écran : la barre de l'appli doit s'effacer.
  function bottomTaken() {
    var node = document.elementFromPoint(innerWidth / 2, innerHeight - 40);
    if (!node) return false;
    // Seulement de vrais panneaux : sur une page ordinaire, la barre reste toujours là.
    return !!node.closest("bottom-sheet-container,panel-container,ytm-engagement-panel,[role=dialog]");
  }

  function sendAvatar() {
    var url = null;
    document.querySelectorAll("ytm-pivot-bar-renderer img,ytm-mobile-topbar-renderer img," +
      "ytm-active-account-header-renderer img").forEach(function (img) {
      if (!url && isAvatar(img.src)) url = img.src;
    });
    if (!url) {
      // Pas de photo : on ne l'efface que si YouTube dit que personne n'est connecté.
      var signedIn = window.ytcfg && window.ytcfg.get && window.ytcfg.get("LOGGED_IN");
      if (signedIn !== false) return;
      url = "";
    }
    if (url !== lastAvatar) {
      lastAvatar = url;
      send({ type: "avatar", url: url });
    }
  }

  function stopped() {
    var video = document.querySelector("#movie_player video");
    return !video || video.paused;
  }

  // Un fondu à chaque changement de page.
  var address = "";
  function turnPage() {
    var next = location.pathname + location.search, root = document.documentElement;
    if (next === address) return;
    root.removeAttribute("data-dose-turn");
    void root.offsetWidth;
    root.setAttribute("data-dose-turn", "");
    address = next;
    since = Date.now();
  }

  // Changer de page sans tout recharger, comme quand on touche un lien. Répond non si ce n'est pas possible.
  function go(to) {
    var before = location.pathname + location.search, app = document.querySelector("ytm-app");
    if (!app || to === before) return false;
    setFull(false);
    var link = document.createElement("a");
    link.href = to;
    link.hidden = true;
    app.appendChild(link);
    link.click();
    link.remove();
    setTimeout(function () {
      if (location.pathname + location.search === before) location.href = to;
    }, 1200);
    return true;
  }

  // L'accueil se charge encore : l'appli montre des cartes vides à la place.
  var since = 0;
  function filling(path) {
    if (!/^\/(feed\/subscriptions\/?)?$/.test(path) || Date.now() - since > 9000) return false;
    return !Array.from(document.querySelectorAll(ITEMS + ",ytm-feed-nudge-renderer,ytm-background-promo-renderer,ytm-message-renderer"))
      .some(function (n) { return n.offsetHeight > 40; });
  }

  function check() {
    var root = document.documentElement;
    if (!root) return;
    if (!style.isConnected) { root.appendChild(style); root.appendChild(blues); }
    turnPage();
    paintBlues();
    root.toggleAttribute("data-dose-lists", canRemove());
    root.toggleAttribute("data-dose-mix", /[?&]list=RD/.test(location.search));

    var path = location.pathname;
    var short = shortId(path);
    var go = redirect(path, config, firstShort);
    if (go) {
      if (go !== path) location.replace(go);
      return;
    }
    firstShort = short;
    if (full && !/^\/watch\/?$/.test(path)) setFull(false);
    drawCover();

    if (dirty) {
      dirty = false;
      scan();
      sendAvatar();
    }
    var id = videoId(path, location.search);
    if (id) opened[id] = true;
    drawTools();
    drawSponsors();
    sendLeft(id);
    var page = {
      type: "page", path: path, address: path + location.search, stopped: stopped(), reel: !!short, later: isLater(path, location.search),
      covered: bottomTaken(), waiting: filling(path), background: background, video: id || "",
      ended: !!id && watching.id === id && watching.ended, noVideo: !!id && !config.videosLeft && !isCounted(id)
    };
    var key = JSON.stringify(page);
    if (key !== lastPage) {
      lastPage = key;
      send(page);
    }
  }

  // Une page retrouvée avec « retour » n'est pas relancée : elle doit redire où on est.
  window.addEventListener("pageshow", function (e) {
    if (!e.persisted) return;
    lastPage = "";
    lastLeft = null;
    dirty = true;
    check();
  });

  window.__dose = {
    apply: function (next) {
      config = next;
      dirty = true;
      paint();
      if (config.paused) document.querySelectorAll("video,audio").forEach(function (m) { m.pause(); });
      check();
    },
    go: go,
    full: setFull,
    resume: resume,
    halt: halt,
    float: float,
    mini: function (on) {
      setFull(false);
      var panel = document.getElementById("dose-panel");
      if (panel) panel.remove();
      document.documentElement.toggleAttribute("data-dose-mini", on);
      lastPage = "";
      lastLeft = null;
      check();
    },
    toggle: function () {
      var video = document.querySelector("#movie_player video");
      if (video) { if (video.paused) video.play(); else video.pause(); }
      check();
    }
  };

  new MutationObserver(function (changes) {
    drawTools();
    drawSponsors();
    drawCover();
    // Le lecteur bouge sans arrêt : il ne demande pas de refiltrer les listes.
    if (!dirty) dirty = changes.some(function (c) {
      var node = c.target.nodeType === 1 ? c.target : c.target.parentElement;
      return !node || !node.closest("#player-container-id");
    });
  })
    .observe(document, { childList: true, subtree: true, characterData: true });
  paint();
  check();
  setInterval(check, 300);
})();
