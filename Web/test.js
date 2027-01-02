// Lancer avec : node Web/test.js
const assert = require("assert");
const d = require("./dose.js");
const block = { reels: "block", ads: true, suggestions: false };
const single = { ...block, reels: "single" }, all = { reels: "all", ads: false, suggestions: false };
const calm = { ...block, suggestions: true };

assert.equal(d.withAmbient("f6=40000000&tz=Europe.Paris&f7=140"), "f6=40000000&tz=Europe.Paris&f7=100");
assert.equal(d.withAmbient("f7=40"), "f7=0");
assert.equal(d.withAmbient("f6=40000000&f7=100"), null);
assert.equal(d.withAmbient("tz=Europe.Paris"), null);
assert.ok(d.isRemove("Supprimer de l'historique des vidéos regardées"));
assert.ok(d.isRemove("Supprimer de la playlist À regarder plus tard"));
assert.ok(d.isRemove("Retirer de l’historique"));
assert.ok(d.isRemove("Remove from Watch later"));
assert.ok(!d.isRemove("Effacer tout l'historique"));
assert.ok(!d.isRemove("Enregistrer dans À regarder plus tard"));
assert.equal(d.viewOf("https://m.youtube.com/api/stats/playback?ns=yt&docid=AJUPkuSzHBI&ver=2"), "AJUPkuSzHBI");
assert.equal(d.viewOf("/ptracking?html5=1&video_id=AJUPkuSzHBI"), "AJUPkuSzHBI");
assert.equal(d.viewOf("https://m.youtube.com/api/stats/qoe?docid=AJUPkuSzHBI"), null);
assert.equal(d.viewOf("https://m.youtube.com/youtubei/v1/player?videoId=AJUPkuSzHBI"), null);
for (const t of ["Toutes les vues de cette vidéo ont été supprimées", "Toutes les vues de cette vidéo ont été supprimées de l’historique Annuler",
  "All views of this video removed from history", "Vidéo retirée de la playlist"]) assert.equal(d.isNote(t), true, t);
for (const t of ["Effacer tout l’historique des vues", "Supprimer de l’historique des vidéos regardées", "Historique", "Vidéo"]) assert.equal(d.isNote(t), false, t);
assert.equal(d.redirect("/shorts/", block, null), "/");
assert.equal(d.redirect("/shorts/AbC-1_", block, null), "/");
assert.equal(d.redirect("/shorts/AbC", calm, null), "/feed/subscriptions");
assert.equal(d.redirect("/shorts", single, null), "/");
assert.equal(d.redirect("/shorts/AbC", single, null), null);
assert.equal(d.redirect("/shorts/AbC", single, "AbC"), null);
assert.equal(d.redirect("/shorts/Suivant", single, "AbC"), "/shorts/AbC");
assert.equal(d.redirect("/shorts/Suivant", all, "AbC"), null);
assert.equal(d.redirect("/", block, null), null);
assert.equal(d.redirect("/", calm, null), "/feed/subscriptions");
for (const p of ["/watch", "/results", "/playlist", "/feed/subscriptions", "/feed/library", "/@chaine/shorts"])
  assert.equal(d.redirect(p, calm, null), null, p);

assert.equal(d.videoId("/watch", "?v=AbC&list=WL"), "AbC");
assert.equal(d.videoId("/shorts/AbC", ""), "AbC");
assert.equal(d.videoId("/results", "?v=AbC"), null);
assert.equal(d.isLater("/playlist", "?list=WL&ra=m"), true);
assert.equal(d.isLater("/playlist", "?list=PL1"), false);
assert.ok(d.css(block).includes("ytm-reel-shelf-renderer"));
assert.ok(!d.css(single).includes("ytm-reel-shelf-renderer"));
assert.ok(!d.css(block).includes("related-items"));
assert.ok(d.css(calm).includes("related-items"));
assert.equal(d.isAvatar("https://yt3.ggpht.com/abc=s88"), true);
assert.equal(d.isAvatar("https://ggpht.com.exemple.fr/a"), false);
assert.equal(d.palette("#FFF1DC").page, "rgb(255, 241, 220)");
assert.equal(d.clean(" Spon\u200bsorisé\u00a0"), "sponsorisé");

const filters = { words: ["foot", "Télé réalité", " "], channels: ["Chaîne Nulle", "@autre"] };
assert.equal(d.unwanted("Le FOOTBALL en 2027", [], filters), true);
assert.equal(d.unwanted("Un départ", [], { words: ["art"] }), false);
assert.equal(d.unwanted("Tele-realite : le retour", [], filters), true);
assert.equal(d.unwanted("Recette", ["chaine nulle"], filters), true);
assert.equal(d.unwanted("Recette", ["Cuisine", "autre"], filters), true);
assert.equal(d.unwanted("Recette", ["Chaîne nulle bis"], filters), false);

assert.deepEqual(d.withoutAds({ adPlacements: [1], a: 1, playerResponse: { playerAds: [1], b: 2 } }), { a: 1, playerResponse: { b: 2 } });
assert.deepEqual(d.withoutAds([{ adSlots: [1], c: 3 }]), [{ c: 3 }]);
assert.equal(d.withoutAds(null), null);

const parts = d.joined([[100, 130], [0, 10], [130.2, 150]]);
assert.deepEqual(parts, [[0, 10], [100, 150]]);
assert.equal(d.sponsorEnd(parts, -1, 0.2), 10);       // sponsor dès le début
assert.equal(d.sponsorEnd(parts, 10, 50), null);
assert.equal(d.sponsorEnd(parts, 10, 100.1), 150);    // la lecture arrive dessus : on saute
assert.equal(d.sponsorEnd(parts, 120, 121), null);    // on a touché l'intérieur : on regarde
assert.equal(d.sponsorEnd(parts, 90, 101), 150);      // touché juste avant : on saute
const levels = ["hd2160", "hd1440", "hd1080", "hd720", "large", "medium", "small", "tiny", "auto"];
assert.equal(d.qualityFor("hd1440", levels), "hd1440");          // MAX : jamais la 4K
assert.equal(d.qualityFor("hd1440", levels.slice(3)), "hd720");  // pas de 1440p : la meilleure en dessous
assert.equal(d.qualityFor("large", levels), "large");
assert.equal(d.qualityFor("large", ["medium", "small", "auto"]), "medium"); // vieille vidéo
assert.equal(d.isOffer("Obtenir YouTube Premium"), true);
assert.equal(d.isOffer(" Télécharger "), true);
assert.equal(d.isOffer("Enregistrer dans une playlist"), false);
assert.equal(d.withoutBlue("#3ea6ff", true), "#ff7a8a");
assert.equal(d.withoutBlue("#065fd4", false), "#c4001f");
assert.equal(d.withoutBlue("#def1ff", false), "#fde4e8");
assert.equal(d.withoutBlue("#263850", true), "#3a1a20");
assert.equal(d.withoutBlue("rgba(0,0,0,0.1)", true), null);
assert.equal(d.withoutBlue("#0f0f0f", true), null);
assert.equal(d.withoutBlue("#ff0033", true), null);
assert.equal(d.clock(1301), "21:41");
assert.equal(d.clock(3725), "1:02:05");
console.log("Filtres : tous les tests passent.");
