# Passation du projet Dose YouTube (1er janvier 2027)

Répondre en français, simplement. Version YouTube de Dose Instagram (dossier voisin `Calme`, même style, même code de base).

## Décisions de l'utilisateur
- Mêmes options que Dose Instagram. Suggestions de YouTube gardées par défaut.
- Pas de bouton Créer. « À regarder plus tard » remplace Profil dans la barre du bas.
- Profil : en touchant sa photo, en haut. Barre du bas en Liquid Glass, icônes seules, sans texte.
- Barre : maison, menu (abonnements, historique, J'aime, playlists), horloge.
- Lecteur : boucle à la Spotify, compteur de vitesse, menu de qualité sur une ligne (480p, 720p, 1080p, MAX = 1440p), temps restant. Barre : vu dans le rouge des boutons (`#e6002e`) sur toute la vidéo, chapitres compris ; pas vu gris, sponsor rouge très foncé.
- Un sponsor est sauté seulement si la lecture arrive dessus, pas si on touche l'intérieur sur la barre.
- Petit lecteur : glisser la vidéo vers le bas. Deux pages web (`Sources/Stage.swift`), car YouTube réutilise son lecteur pour les aperçus des listes.
- Réglages et photo de profil discrets, en haut.
- Couleurs : rouge et noir. Logo proche de celui de YouTube, sans le copier (marque déposée) : rectangle rouge aux bords arrondis (rayon 27 % de la hauteur), pas ovale ni en D ; triangle blanc, fond noir.

- La pastille rouge de la barre se glisse au doigt d'une icône à l'autre (menu compris) ; toucher marche aussi. Le menu est un panneau à nous, car SwiftUI ne sait pas ouvrir un `Menu` tout seul.
- Pas de bleu, police ronde (SF Rounded, Nunito sur Android), pas de thèmes en haut, pas d'offres Premium, pas de texte sous un Short seul.
- Plein écran fait par `dose.js` (`setFull`), pas par iOS : celui d'iOS met en pause en sortant et cache les couleurs de la barre.
- Changement de page par `__dose.go` (sans recharger). L'aperçu d'une liste ne compte jamais, et `dose.js` n'envoie pas ses statistiques de lecture à YouTube : il n'entre pas dans l'historique.
- Menu du milieu : logos rouges, écriture blanche, fond toujours sombre.
- Roue de YouTube cachée dans le lecteur (elle fait double emploi). Mode ambiant toujours activé : cookie `PREF`, `f7`, bit 0x40.
- Historique et À regarder plus tard : glisser à gauche supprime, par le menu trois points de YouTube. Marche avec le compte de l'utilisateur. Aucun message après, sauf si ça échoue : YouTube écrit le sien à la place de la vidéo (`.ytDismissibleItemReplacedContent`), caché ; ça ne suffisait pas sur l'iPhone (1.27), donc `hideNotes` le reconnaît aussi à son texte.
- Hors de l'appli, la vidéo flotte (image dans l'image), si l'icône du petit écran est activée dans le lecteur. iPhone : elle part au toucher de l'icône ; lancée pendant que l'appli se ferme (1.26), ça ne marchait pas. Android : `prepareFloat`.
- Rond de la barre rouge, et le rouge s'arrête pile au rond. Chargement de l'accueil : `Skeleton`, piloté par `waiting` (`dose.js`).
- Pas de barre de chargement rouge en haut, sauf pendant la connexion Google.
- Son activé une fois dans une liste : gardé pour les suivantes. Sauf la musique : YouTube n'y met pas de bouton son et la garde muette.
- Sur GitHub, présenter les fonctions simplement, sans dire que ce sont des modifications.
- Téléchargement de vidéos : pas fait, YouTube l'interdit et il faudrait contourner sa protection.
- Toujours une sortie : flèche retour en haut hors de l'accueil, maison qui rouvre l'accueil, barre cachée seulement par un vrai panneau.

## Code
- `Web/dose.js` : filtres injectés dans m.youtube.com. Les balises à corriger si YouTube change sont en haut.
- `Sources/GlassBar.swift` : barre du bas. Le reste suit Dose Instagram ; `reels` désigne ici les Shorts.
- « Messages toujours ouverts » n'existe pas ici : YouTube n'a pas de messages.

- `android/` : version Android en Java, sans Kotlin. `Store` (réglages), `Page` (YouTube), `MainActivity`, `SettingsActivity`. Garder les mêmes options que l'iPhone.
- Clé de signature Android : jamais dans le dépôt. Secrets GitHub `DOSE_CLE` et `DOSE_CLE_MOT`, pas encore ajoutés.
- `INSTALLATION.md` : manuel, repris comme texte de chaque Release.

## État
- Pour tester la lecture sans fenêtre, se présenter en Android : en mode iPhone, Edge se bloque dès qu'on avance, même sans dose.js.
- Filtres et lecteur essayés sur le vrai site (Edge, **sans compte connecté**) : Shorts, glissement, suggestions, comptage, limite, pubs, sponsors, vitesse, qualité, boucle.
- Jamais essayés : connexion Google, photo de profil, playlist À regarder plus tard.
- Compilé sur GitHub le 1er janvier 2027, du premier coup. L'appli s'ouvre sur l'iPhone virtuel. Jamais essayée sur un vrai iPhone.
- Dépôt public : https://github.com/k-evo-dev/dose-youtube. Jamais de signature Claude dans les commits.
- Android : essayé seulement sur l'Android virtuel de GitHub (accueil, liens, petit lecteur, réglages). Jamais sur un vrai téléphone.
- YouTube refuse de lire les vidéos sur les serveurs de GitHub (« not a bot ») : l'essai envoie lui-même le signal du petit lecteur (`android/etat.js`). Ne pas chercher à contourner.
- v1.18 (2 janvier 2027) : essais iPhone et Android virtuels passés étape par étape (petit lecteur, plein écran couché, sortie, recherche, menu). Pas essayés sur un vrai téléphone : son en arrière-plan, signet avec un compte, rotation à la main, clignotement du menu.
- v1.22 (2 janvier 2027) : publiée et installée sur l'iPhone de l'utilisateur. Essais virtuels iPhone et Android passés. À confirmer avec un compte : glisser pour supprimer (historique, À regarder plus tard).
- v1.26 (2 janvier 2027) : publiée pour iPhone seulement (sans APK) et envoyée sur l'iPhone de l'utilisateur. À confirmer sur le téléphone : vidéo flottante, cartes de chargement (jamais vues en capture), message de suppression caché.
- Android : l'utilisateur ne s'en sert pas, ne pas y passer de temps. L'essai virtuel Android échoue (« écran illisible ») ; l'iPhone sort quand même.
- Les captures se lisent sans compte GitHub : `.github/vignettes.sh` les met dans les messages de la fabrication (`IMG <nom> <n> <base64>`).
- Un envoi sur `main` fabrique tout et publie une Release. La branche `android` ne fabrique que l'APK.
- Le numéro de version (1.N, N = numéro de fabrication) est dans le nom des fichiers et en bas des réglages : le 1er janvier, un ancien fichier avait été réinstallé par erreur.
- Windows Defender met `Web/dose.js` en quarantaine sur ce PC (`Trojan:JS/FakeUpdate.B`, sans doute une fausse alerte). C'est à l'utilisateur de l'autoriser. Ne jamais enregistrer sa suppression dans git.
