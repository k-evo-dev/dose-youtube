# Dose YouTube

YouTube sur iPhone et Android, avec tes limites. Gratuit et open source (licence MIT).
Le site officiel de YouTube s'ouvre dans l'appli, qui applique tes réglages.
Dose n'est pas liée à YouTube ni à Google.

**[Télécharger](https://github.com/k-evo-dev/dose-youtube/releases/latest)** · **[Manuel d'installation](INSTALLATION.md)**

![Aperçu](apercu/dose-youtube.png)
![Réglages](apercu/dose-reglages.png)

Ces images sont des maquettes (`apercu/dose.html`), avec des chaînes inventées.
Photos : picsum.photos (Unsplash). Police sur Android : Nunito (licence OFL).

## Options

- Shorts : tout bloquer, un seul à la fois, ou ne rien bloquer.
- Limite de temps et de vidéos par jour. Une vidéo compte après 3 secondes de lecture,
  seulement si tu l'as ouverte. Les aperçus des listes ne comptent pas et n'entrent pas dans l'historique.
- Rallonge de 5 minutes, une fois par jour. Blocage de nuit.
- La vidéo en cours peut se finir quand le temps est écoulé. Un sablier prévient si elle est trop longue.
- Pubs enlevées, dans les listes et dans les vidéos. Passages sponsorisés sautés (SponsorBlock).
- Commentaires masqués, vidéos masquées selon tes mots ou tes chaînes.
- Suggestions gardées, ou masquées si tu veux.
- Dans le lecteur : enchaîner ou boucle, vitesse de x1 à x3, qualité au choix (MAX = 1440p), temps restant,
  vidéo flottante hors de l'appli (l'icône du petit écran). Glisser vers le haut : plein écran.
- Barre de lecture rouge sur toute la vidéo, chapitres compris. Passages sponsorisés repérés en rouge très foncé.
- Des cartes animées pendant que l'accueil se charge.
- Mode ambiant toujours activé autour de la vidéo.
- Un signet à côté de chaque vidéo l'enregistre dans À regarder plus tard.
- Dans l'historique et À regarder plus tard : glisse une vidéo vers la gauche pour la supprimer.
- Dans l'accueil, active le son une fois : il reste activé pour les vidéos suivantes. Coupe-le, il reste coupé.
  (YouTube passe toujours la musique sans le son dans les listes.)
- Petit lecteur : glisse la vidéo vers le bas, elle continue dans un coin pendant que tu navigues.
- Thème clair, sombre ou couleur au choix, images en noir et blanc.
- Temps restant à l'écran et bilan de la semaine, gardés sur le téléphone.

En bas, des icônes qui suivent ton doigt : Accueil, menu (abonnements, historique, J’aime, playlists), À regarder plus tard. Le profil s'ouvre avec ta photo, en haut.
La barre est en Liquid Glass à partir d'iOS 26, en verre dépoli avant (iOS 16 minimum). Sur Android, elle est translucide.

## Construire soi-même

Mets ce dossier dans un dépôt GitHub **public**, avec le dossier caché `.github`. À chaque envoi, GitHub fabrique
`DoseYouTube.ipa` (iPhone) et `DoseYouTube.apk` (Android), les essaie, puis les publie dans **Releases**.

Les filtres (`Web/dose.js`) sont communs. L'iPhone est dans `Sources/`, Android dans `android/`.
La clé de signature Android vient des secrets `DOSE_CLE` (fichier PKCS12 en base64) et `DOSE_CLE_MOT`. Sans eux,
l'APK a une clé jetable : il faut alors désinstaller avant une mise à jour.

Liens reconnus sur iPhone : `doseyt://youtube`, `doseyt://later`, `doseyt://open?u=` suivi d'un lien YouTube encodé.

## Limites connues

- YouTube peut changer son site à tout moment et faire revenir des pubs, ou refuser la lecture sans elles.
- Les passages sponsorisés sont signalés par des bénévoles : une vidéo récente peut ne pas en avoir.
  Dose n'envoie à SponsorBlock que le début d'une empreinte de la vidéo, jamais son adresse.
- Google peut refuser la connexion dans une appli comme celle-ci. Sans connexion : pas d'abonnements,
  de suggestions personnelles ni de playlist À regarder plus tard.
- Pas de notifications ni de téléchargement de vidéos. Le petit lecteur reste dans Dose.
- Les limites ne comptent que le temps passé dans Dose.

## Essayer les filtres

`node Web/test.js`

Passages sponsorisés : données de [SponsorBlock](https://sponsor.ajay.app), licence CC BY-NC-SA 4.0.

## Licence MIT

Copyright (c) 2027 les contributeurs de Dose

Permission is hereby granted, free of charge, to any person obtaining a copy of this
software and associated documentation files (the "Software"), to deal in the Software
without restriction, including without limitation the rights to use, copy, modify, merge,
publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons
to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or
substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE
FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
