# Montre de petites captures dans les messages de la fabrication, lisibles sans compte GitHub.
# bash .github/vignettes.sh <capture.png>…   (4 au plus par étape)
n=0
for png in "$@"; do
  [ -s "$png" ] || continue
  nom=$(basename "$png" .png)
  if command -v sips > /dev/null; then
    sips -Z 460 -s format jpeg -s formatOptions 35 "$png" --out petit.jpg > /dev/null
  else
    convert "$png" -resize 460x460 -quality 40 petit.jpg
  fi
  i=0
  base64 < petit.jpg | tr -d '\n' | fold -w 3800 > morceaux
  echo >> morceaux
  while read -r bout; do
    [ -n "$bout" ] || continue
    # GitHub garde 10 messages de chaque sorte par étape.
    if [ $n -lt 10 ]; then sorte=notice; else sorte=warning; fi
    echo "::$sorte::IMG $nom $i $bout"
    i=$((i + 1)); n=$((n + 1))
  done < morceaux
done
