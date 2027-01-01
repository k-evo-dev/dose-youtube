# Essai sur l'Android virtuel de GitHub. S'arrête si l'appli plante.
set -e
APP=org.dose.youtube
mkdir -p captures
photo() { sleep "$2"; adb exec-out screencap -p > "captures/$1.png"; }
etat() { adb forward tcp:9222 localabstract:webview_devtools_remote_$(adb shell pidof $APP | tr -d '\r') > /dev/null; node android/etat.js "$1" || true; }
vivante() { adb shell pidof $APP > /dev/null || { echo "L'appli s'est fermée"; adb logcat -d -b crash; exit 1; }; }

adb install -r android/app/build/outputs/apk/debug/app-debug.apk
adb shell am start -W -n $APP/.MainActivity
photo 1-accueil 15; vivante
adb shell am force-stop $APP
# Passe l'accueil, sans blocage de nuit.
echo '<?xml version="1.0" encoding="utf-8"?><map><boolean name="welcomed" value="true"/><boolean name="night" value="false"/></map>' > dose.xml
adb push dose.xml /data/local/tmp/dose.xml
adb shell "run-as $APP sh -c 'mkdir -p shared_prefs && cat /data/local/tmp/dose.xml > shared_prefs/dose.xml'"
adb shell am start -W -n $APP/.MainActivity
photo 2-youtube 30; vivante; etat accueil
adb shell am start -W -a android.intent.action.VIEW -d "https://www.youtube.com/watch?v=aqz-KE-bpKQ" -n $APP/.MainActivity
photo 3-video 35; vivante; etat video
adb shell input swipe 540 520 560 1300 400
photo 4-petit-lecteur 15; vivante; etat petit
adb shell dumpsys window | grep -E "mCurrentFocus" || true
adb shell uiautomator dump /sdcard/ecran.xml && adb pull /sdcard/ecran.xml captures/petit.xml
grep -q "Fermer le petit lecteur" captures/petit.xml && echo "PETIT LECTEUR : oui" || echo "PETIT LECTEUR : non"
adb shell am start -W -n $APP/.SettingsActivity 2>/dev/null || true
adb shell run-as $APP am start -n $APP/.SettingsActivity 2>/dev/null || true
photo 5-reglages 5; vivante
adb logcat -d | grep -iE "AndroidRuntime|chromium.*dose|Uncaught" | tail -20 || true
