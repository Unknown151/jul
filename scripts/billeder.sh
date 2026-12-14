#!/usr/bin/env bash
# Gør billederne klar og lægger dem i den private R2-bucket.
#
#   scripts/billeder.sh <billede1> <billede2> ...           # straf-billeder -> 1.jpg, 2.jpg, ...
#   scripts/billeder.sh --vinder <billede1> <billede2> ...  # gave-billeder (vises, når koden er rigtig)
#   scripts/billeder.sh --kun-klar ...                       # kun klargør, upload ikke
#   scripts/billeder.sh --lokal ...                          # upload til den lokale R2 (wrangler dev)
#
# Gave-billederne lægges under en hemmelig sti (vinder/<token>/), som kun står i den
# krypterede besked. Uden den rigtige kode kan man altså ikke finde dem, heller ikke med cookien.
# Tokenet gemmes i foto/vinder-token og genbruges ved næste kørsel. Slet filen for at få et nyt.
#
# Originalerne røres ikke. De færdige filer lander i foto/klar*/ (ignoreret af git).
# Kræver ImageMagick (convert) og Node (npx wrangler).
set -euo pipefail

BUCKET=julegave
UD=foto/klar
PREFIX=
TARGET=--remote
UPLOAD=1
VINDER=0

while [[ ${1:-} == --* ]]; do
  case $1 in
    --kun-klar) UPLOAD=0 ;;
    --lokal)    TARGET=--local ;;
    --vinder)   VINDER=1 ;;
    *) echo "Ukendt flag: $1" >&2; exit 1 ;;
  esac
  shift
done
[[ $# -gt 0 ]] || { sed -n '2,14p' "$0"; exit 1; }

# Stierne til billederne er relative til der, hvor scriptet blev kaldt fra.
SRCS=()
for src in "$@"; do SRCS+=("$(realpath "$src")"); done
cd "$(dirname "$0")/.."

if [[ $VINDER == 1 ]]; then
  UD=foto/klar-vinder
  mkdir -p foto
  [[ -s foto/vinder-token ]] || openssl rand -base64 24 | tr '+/' '-_' | tr -d '=\n' > foto/vinder-token
  PREFIX="vinder/$(cat foto/vinder-token)/"
fi

rm -rf "$UD"
mkdir -p "$UD"

n=0
for src in "${SRCS[@]}"; do
  n=$((n + 1))
  out="$UD/$n.jpg"
  # [0] = første billede i filen (HEIC/GIF kan have flere).
  # -auto-orient FØR -strip, ellers ender telefonbilleder på siden.
  # -strip fjerner EXIF, GPS, XMP, kommentarer og farveprofiler.
  convert "${src}[0]" -auto-orient -colorspace sRGB -strip \
    -resize '1200x1200>' -quality 82 -sampling-factor 4:2:0 -interlace JPEG "$out"
  echo "$n.jpg  <-  $(basename "$src")  ($(identify -format '%wx%h' "$out"), $(du -k "$out" | cut -f1) kB)"
done

# Sikkerhedstjek: der må ikke være nogen metadata tilbage.
if identify -verbose "$UD"/*.jpg | grep -qiE 'exif:|gps|xmp|iptc'; then
  echo "FEJL: der er stadig metadata i et af billederne – stopper." >&2
  exit 1
fi
echo "Ingen EXIF/GPS/XMP tilbage i $n billede(r)."

if [[ $UPLOAD == 1 ]]; then
  for i in $(seq 1 "$n"); do
    npx wrangler r2 object put "$BUCKET/$PREFIX$i.jpg" --file "$UD/$i.jpg" \
      --content-type image/jpeg --cache-control 'private, no-store' "$TARGET"
  done
fi

echo
if [[ $VINDER == 1 ]]; then
  echo "Gave-billeder: $n stk. Stien står i foto/vinder-token (indsæt som 'vinder/<token>' i #setup)."
  echo "Husk: kør #setup med koden, så den krypterede besked peger på stien og har antal = $n."
else
  echo "Husk: CONFIG.photos i src/index.html skal have $n linjer ('billeder/1.jpg' ... 'billeder/$n.jpg')."
fi
