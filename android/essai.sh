# Essai sur l'Android virtuel de GitHub. S'arrête si l'appli plante ou si un écran manque.
set -eE
# Se lit sur la page de la fabrication, sans ouvrir le journal.
trap 'echo "::error::essai Android, ligne $LINENO : $BASH_COMMAND"' ERR
APP=org.dose.youtube
mkdir -p captures
rate() { trap - ERR; echo "::error::essai Android : $1%0A$(adb logcat -d -s Dose | tail -12 | cut -c1-300 | sed "s/$/%0A/" | tr -d "\r\n")"; adb logcat -d -b crash; adb logcat -d -s Dose; exit 1; }
photo() { sleep "$2"; adb exec-out screencap -p > "captures/$1.png"; adb shell pidof $APP > /dev/null || rate "l'appli s'est fermée"; }
etat() {
  adb forward tcp:9222 "localabstract:webview_devtools_remote_$(adb shell pidof $APP | tr -d '\r')" > /dev/null
  node android/etat.js "$@" || true
}
milieu() {
  NOM="$1" node -e '
    const x = require("fs").readFileSync("captures/ecran.xml", "utf8").split("<node").find(n => n.includes(`"${process.env.NOM}"`));
    const b = x.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]/).slice(1).map(Number);
    console.log((b[0] + b[2]) >> 1, (b[1] + b[3]) >> 1)'
}
# Android tue parfois cet outil quand il manque de mémoire : on réessaie.
ecran() {
  for essai in 1 2 3 4; do
    adb shell rm -f /sdcard/ecran.xml || true
    if adb shell uiautomator dump /sdcard/ecran.xml > /dev/null && adb pull /sdcard/ecran.xml captures/ecran.xml > /dev/null; then
      # L'accueil du téléphone virtuel rame parfois et affiche un message par-dessus : on le ferme. Pas ceux de Dose.
      if grep -q "isn't responding\|isn&apos;t responding" captures/ecran.xml && ! grep -q "Dose YT isn" captures/ecran.xml; then
        adb shell input tap $(milieu "Wait")
        sleep 4
        continue
      fi
      return 0
    fi
    sleep 3
  done
  rate "écran illisible"
}
# L'écran virtuel est parfois en retard, ou couvert par un message d'Android : on regarde plusieurs fois.
voit() {
  for fois in 1 2 3 4; do
    ecran
    if grep -q "$1" captures/ecran.xml; then echo "OK : $2"; return 0; fi
    sleep 5
  done
  rate "$2, vu : $(grep -oE '(text|content-desc)="[^"]+"' captures/ecran.xml | head -14 | cut -c1-70 | tr '\n' ' ')"
}
# Touche le milieu de l'élément qui porte ce nom.
touche() {
  ecran
  adb shell input tap $(NOM="$1" node -e '
    const x = require("fs").readFileSync("captures/ecran.xml", "utf8").split("<node").find(n => n.includes(`"${process.env.NOM}"`));
    const b = x.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]/).slice(1).map(Number);
    console.log((b[0] + b[2]) >> 1, (b[1] + b[3]) >> 1)')
}

adb shell setprop log.tag.Dose DEBUG
# Internet met parfois du temps à arriver sur le téléphone virtuel.
for essai in $(seq 30); do adb shell ping -c 1 -W 2 m.youtube.com > /dev/null 2>&1 && break; sleep 3; done
# Le message « Vous êtes en plein écran » qu'Android montre la première fois avale la touche Retour.
adb shell settings put secure immersive_mode_confirmations confirmed
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
adb shell am start -W -n $APP/.MainActivity
photo 1-accueil 15
voit "Ouvrir YouTube" "écran d'accueil"
adb shell am force-stop $APP
# Passe l'accueil, sans blocage de nuit.
echo '<?xml version="1.0" encoding="utf-8"?><map><boolean name="welcomed" value="true"/><boolean name="night" value="false"/></map>' > dose.xml
adb push dose.xml /data/local/tmp/dose.xml
adb shell "run-as $APP sh -c 'mkdir -p shared_prefs && cat /data/local/tmp/dose.xml > shared_prefs/dose.xml'"
adb shell am start -W -n $APP/.MainActivity
photo 0-chargement 1
photo 2-youtube 30
etat accueil
voit "À regarder plus tard" "barre du bas"
# Plusieurs liens de suite : chacun doit ouvrir sa vidéo.
for video in jNQXAC9IVRw dQw4w9WgXcQ aqz-KE-bpKQ; do
  ecran
  adb shell am start -W -a android.intent.action.VIEW -d "https://www.youtube.com/watch?v=$video" -n $APP/.MainActivity > /dev/null
  sleep 15
  etat "lien $video" | tee captures/lien.txt
  grep -q "v=$video" captures/lien.txt || rate "le lien $video ne s'ouvre pas"
done
photo 3-video 10
etat video signal
photo 4-petit-lecteur 15
etat petit
voit "Fermer le petit lecteur" "petit lecteur"
touche "Agrandir la vidéo"
photo 5-video-agrandie 5
etat agrandie
ecran
! grep -q "Fermer le petit lecteur" captures/ecran.xml || rate "retour en grand"
echo "OK : retour en grand"
# Plein écran : l'écran se couche et la barre disparaît, puis tout revient.
commande() { # exécute du code dans la page de la vidéo
  adb forward tcp:9222 "localabstract:webview_devtools_remote_$(adb shell pidof $APP | tr -d '\r')" > /dev/null
  node android/etat.js "$1" "$2"
}
commande "plein écran" "code:__dose.full(true)" || true
photo 6-plein-ecran 6
ecran
! grep -q "À regarder plus tard" captures/ecran.xml || rate "la barre reste en plein écran"
adb shell dumpsys window displays | grep -oE "cur=[0-9]+x[0-9]+" | head -1 | tee captures/sens.txt
node -e 'const [l, h] = require("fs").readFileSync("captures/sens.txt", "utf8").match(/\d+/g).map(Number); process.exit(l > h ? 0 : 1)' || rate "l'écran ne se couche pas"
adb shell dumpsys window | grep mCurrentFocus | tr -d '\r' | sed 's/^/::notice::avant la sortie /'
adb shell input keyevent BACK
photo 7-sortie 6
etat "après la sortie"
voit "À regarder plus tard" "sortie du plein écran"
# La pastille glisse de la maison jusqu'à l'horloge.
adb shell input swipe $(milieu "Accueil") $(milieu "À regarder plus tard") 800
sleep 12
etat "glissement de la barre" | tee captures/barre.txt
grep -q "list=WL" captures/barre.txt || rate "la pastille ne suit pas le doigt"
echo "OK : pastille glissée"
# Hors de l'appli, la vidéo flotte. YouTube ne lit rien ici : on annonce nous-mêmes une vidéo en lecture.
ecran
adb shell am start -W -a android.intent.action.VIEW -d "https://www.youtube.com/watch?v=aqz-KE-bpKQ" -n $APP/.MainActivity > /dev/null
sleep 12
commande "lecture hors de l'appli" "code:doseAndroid.postMessage(JSON.stringify({type:'page',path:'/watch',address:'/watch?v=aqz-KE-bpKQ',video:'aqz-KE-bpKQ',background:true,stopped:false}))" || true
sleep 2
adb shell input keyevent HOME
photo 10-flottante 6
adb logcat -d -s Dose | grep -q "vidéo flottante true" || rate "la vidéo ne flotte pas"
etat flottante
adb shell am start -W -n $APP/.MainActivity > /dev/null
sleep 6
adb logcat -d -s Dose | grep -q "vidéo flottante false" || rate "la vidéo flottante reste"
etat "retour de la vidéo flottante"
voit "À regarder plus tard" "retour dans l'appli"
echo "OK : vidéo flottante"
touche "Abonnements, historique et listes"
photo 8-menu 3
voit 'text="Historique"' "menu"
adb shell input keyevent BACK
sleep 2
touche "Réglages"
photo 9-reglages 5
voit "Limites par jour" "réglages"
