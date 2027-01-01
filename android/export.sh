#!/bin/bash
# Writes the work done in a checkout made by prepare.sh back into this folder:
# changes to Telegram's files go to astragram.patch, new files to overlay/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="$1"
bash "$HERE/font.sh" off "$DIR"
trap 'bash "$HERE/font.sh" on "$DIR"' EXIT
git -C "$DIR" diff --binary --ignore-submodules HEAD -- . > "$HERE/astragram.patch"
rm -rf "$HERE/overlay"; mkdir -p "$HERE/overlay"
git -C "$DIR" ls-files --others --exclude-standard | while IFS= read -r f; do
  mkdir -p "$HERE/overlay/$(dirname "$f")"
  cp "$DIR/$f" "$HERE/overlay/$f"
done
