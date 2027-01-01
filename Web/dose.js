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

  // Boutons et barre du lecteur. Vu : rouge foncé. Pas encore vu : gris. Sponsor : rouge vif.
  var PLAYER = "player-autonav-toggle{display:none!important}" +
    ".ytProgressBarLineProgressBarPlayed,.ytChapteredProgressBarChapteredPlayerBarFill{background:#8c1a2b!important}" +
    ".ytProgressBarLineProgressBarBackground,.ytChapteredProgressBarChapteredPlayerBarChapter{background:#8d8d8d!important}" +
    ".ytProgressBarLineProgressBarLoaded,.ytChapteredProgressBarChapteredPlayerBarLoaded{background:#a6a6a6!important}" +
    ".ytProgressBarPlayheadProgressBarPlayheadDot{background:#fff!important}" +
    "yt-chaptered-progress-bar-line{position:relative}" +
    ".dose-sponsor{position:absolute;top:0;bottom:0;min-width:3px;background:#ff0033;z-index:1;pointer-events:none}" +
    "#dose-tools{position:absolute;left:10px;top:6px;z-index:5;display:flex;gap:6px;pointer-events:auto}" +
    "#dose-tools button,#dose-panel button{all:unset;box-sizing:border-box;cursor:pointer;color:#fff;text-align:center;" +
      "font:600 13px/1 -apple-system,Roboto,sans-serif;-webkit-tap-highlight-color:transparent}" +
    "#dose-tools button{height:40px;min-width:40px;padding:0 9px;border-radius:20px;background:#0008;display:flex;" +
      "align-items:center;justify-content:center;gap:5px}" +
    "#dose-tools button[data-on]{background:#e6002e}" +
    "#dose-tools svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}" +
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
    "html[data-dose-mini] ytm-custom-control,html[data-dose-mini] #player-control-overlay{display:none!important}";

  // Toutes les règles de style, selon les réglages.
  function css(config) {
    var hide = "{display:none!important}";
    // La barre du bas est celle de l'appli. Celle du site reste en place, invisible, pour y lire la photo de profil.
    var out = "ytm-pivot-bar-renderer{visibility:hidden!important;pointer-events:none!important}" +
      "ytm-app{padding-bottom:120px!important}" +
      "ytm-button-renderer:has(a[href^='vnd.youtube']),ytm-button-renderer:has(a[href^='intent:'])" + hide + "[data-dose-hide]" + hide;
    if (config.ads) out += ADS + hide;
    if (config.reels === "block") out += SHORTS + hide;
    if (config.suggestions) out += SUGGESTIONS + hide;
    if (config.comments) out += COMMENTS + hide;
    out += PLAYER;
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
      unwanted: unwanted, withoutAds: withoutAds, joined: joined, sponsorEnd: sponsorEnd, qualityFor: qualityFor, clock: clock };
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

  // Si une pub passe quand même : on va à sa fin.
  function skipAd(video) {
    var button = document.querySelector(".ytp-ad-skip-button,.ytp-ad-skip-button-modern,.ytp-skip-ad-button");
    if (button) button.click();
    if (isFinite(video.duration) && video.currentTime < video.duration - 0.2) video.currentTime = video.duration;
  }

  // --- Apparence et éléments masqués ---

  var style = document.createElement("style");
  function paint() { style.textContent = css(config); }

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
    });
  }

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
    // Sans vidéo ouverte, c'est un aperçu muet dans une liste : il n'est pas compté.
    if (config.paused || (!config.videosLeft && !(id && isCounted(id)))) {
      video.pause();
      return;
    }
    if (!id) return;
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
    showTime(video);
    if (step > 0 && step < 3) watching.seconds += step;
    if (watching.seconds >= 3 && !isCounted(id)) {
      keep("counted", JSON.stringify({ day: new Date().toDateString(), ids: counted().concat(id) }));
      send({ type: "video" });
    }
  }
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
  }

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
    place.parentElement.appendChild(box);
  }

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
      if (y <= Math.abs(x)) { drag = null; return; }
      drag.on = true;
    }
    drag.by = Math.max(0, y);
    if (e.cancelable) e.preventDefault(); // sinon la page se recharge en tirant
    e.stopPropagation();
    box().style.transform = "translateY(" + drag.by + "px) scale(" + Math.max(0.7, 1 - drag.by / 900) + ")";
  }, { passive: false, capture: true });
  window.addEventListener("touchend", function (e) {
    if (!drag || !drag.on) { drag = null; return; }
    var far = drag.by > 70;
    e.stopPropagation(); // ce n'est pas un toucher sur la vidéo
    release();
    if (far) send({ type: "mini" });
  }, true);
  window.addEventListener("touchcancel", release, true);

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

  function check() {
    var root = document.documentElement;
    if (!root) return;
    if (!style.isConnected) root.appendChild(style);

    var path = location.pathname;
    var short = shortId(path);
    var go = redirect(path, config, firstShort);
    if (go) {
      if (go !== path) location.replace(go);
      return;
    }
    firstShort = short;

    if (dirty) {
      dirty = false;
      scan();
      sendAvatar();
    }
    var id = videoId(path, location.search);
    drawTools();
    drawSponsors();
    sendLeft(id);
    var page = {
      type: "page", path: path, address: path + location.search, stopped: stopped(), reel: !!short, later: isLater(path, location.search),
      covered: bottomTaken(), video: id || "",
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
    mini: function (on) {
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
