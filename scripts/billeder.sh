#!/usr/bin/env bash
# Gør billederne klar og lægger dem i den private R2-bucket.
#
#   scripts/billeder.sh <billede1> <billede2> ...     # rækkefølgen her = 1.jpg, 2.jpg, ...
#   scripts/billeder.sh --kun-klar <billede1> ...      # kun klargør, upload ikke
#   scripts/billeder.sh --lokal <billede1> ...         # upload til den lokale R2 (wrangler dev)
#
# Originalerne røres ikke. De færdige filer lander i foto/klar/ (ignoreret af git).
# Kræver ImageMagick (convert) og Node (npx wrangler).
set -euo pipefail

BUCKET=julegave
UD=foto/klar
TARGET=--remote
UPLOAD=1

while [[ ${1:-} == --* ]]; do
  case $1 in
    --kun-klar) UPLOAD=0 ;;
    --lokal)    TARGET=--local ;;
    *) echo "Ukendt flag: $1" >&2; exit 1 ;;
  esac
  shift
done
[[ $# -gt 0 ]] || { sed -n '2,9p' "$0"; exit 1; }

cd "$(dirname "$0")/.."
rm -rf "$UD"
mkdir -p "$UD"

n=0
for src in "$@"; do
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
    npx wrangler r2 object put "$BUCKET/$i.jpg" --file "$UD/$i.jpg" \
      --content-type image/jpeg --cache-control 'private, no-store' "$TARGET"
  done
fi

echo
echo "Husk: CONFIG.photos i public/index.html skal have $n linjer ('billeder/1.jpg' ... 'billeder/$n.jpg')."
