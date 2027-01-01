# Essai sur l'Android virtuel de GitHub. S'arrête si l'appli plante ou si un écran manque.
set -e
APP=org.dose.youtube
mkdir -p captures
rate() { echo "ÉCHEC : $1"; adb logcat -d -b crash; adb logcat -d -s Dose; exit 1; }
photo() { sleep "$2"; adb exec-out screencap -p > "captures/$1.png"; adb shell pidof $APP > /dev/null || rate "l'appli s'est fermée"; }
etat() {
  adb forward tcp:9222 "localabstract:webview_devtools_remote_$(adb shell pidof $APP | tr -d '\r')" > /dev/null
  node android/etat.js "$@" || true
}
ecran() { adb shell uiautomator dump /sdcard/ecran.xml > /dev/null; adb pull /sdcard/ecran.xml captures/ecran.xml > /dev/null; }
voit() { ecran; grep -q "$1" captures/ecran.xml && echo "OK : $2" || { grep -oE '(text|content-desc)="[^"]+"' captures/ecran.xml; rate "$2"; }; }
# Touche le milieu de l'élément qui porte ce nom.
touche() {
  ecran
  adb shell input tap $(NOM="$1" node -e '
    const x = require("fs").readFileSync("captures/ecran.xml", "utf8").split("<node").find(n => n.includes(`"${process.env.NOM}"`));
    const b = x.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]/).slice(1).map(Number);
    console.log((b[0] + b[2]) >> 1, (b[1] + b[3]) >> 1)')
}

adb shell setprop log.tag.Dose DEBUG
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
# La pastille glisse de la maison jusqu'à l'horloge.
milieu() {
  NOM="$1" node -e '
    const x = require("fs").readFileSync("captures/ecran.xml", "utf8").split("<node").find(n => n.includes(`"${process.env.NOM}"`));
    const b = x.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]/).slice(1).map(Number);
    console.log((b[0] + b[2]) >> 1, (b[1] + b[3]) >> 1)'
}
adb shell input swipe $(milieu "Accueil") $(milieu "À regarder plus tard") 800
sleep 12
etat "glissement de la barre" | tee captures/barre.txt
grep -q "list=WL" captures/barre.txt || rate "la pastille ne suit pas le doigt"
echo "OK : pastille glissée"
touche "Réglages"
photo 6-reglages 5
voit "Limites par jour" "réglages"
