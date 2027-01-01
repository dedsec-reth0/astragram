#!/bin/bash
# Writes the work done in a checkout made by prepare.sh back into this folder:
# changes to Telegram's files go to astragram.patch, new files to overlay/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="$1"
bash "$HERE/font.sh" off "$DIR"
trap 'bash "$HERE/font.sh" on "$DIR"' EXIT
# the FFmpeg files that ffmpeg.sh brings are not ours to keep
EXCLUDE=()
while read -r sum f; do [ "$sum" = "#" ] || EXCLUDE+=(":!$f"); done < "$HERE/FFMPEG"
git -C "$DIR" diff --binary --ignore-submodules HEAD -- . "${EXCLUDE[@]}" > "$HERE/astragram.patch"
rm -rf "$HERE/overlay"; mkdir -p "$HERE/overlay"
git -C "$DIR" ls-files --others --exclude-standard | while IFS= read -r f; do
  mkdir -p "$HERE/overlay/$(dirname "$f")"
  cp "$DIR/$f" "$HERE/overlay/$f"
done
