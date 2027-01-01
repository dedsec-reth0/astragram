#!/bin/bash
# Fetches the pinned Telegram for Android source and puts AstraGram on top of it.
# usage: android/prepare.sh DIR   (DIR is created; an existing checkout of the same commit is reset)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="$1"
URL="$(sed -n 1p "$HERE/UPSTREAM")"
COMMIT="$(sed -n 2p "$HERE/UPSTREAM")"
if [ ! -d "$DIR/.git" ]; then
  git init -q "$DIR"
  git -C "$DIR" remote add origin "$URL"
fi
git -C "$DIR" fetch -q --depth 1 origin "$COMMIT"
git -C "$DIR" checkout -q -f "$COMMIT"
git -C "$DIR" submodule update -q --init --recursive --depth 1 --jobs 8
bash "$HERE/ffmpeg.sh" "$DIR"
if [ -s "$HERE/astragram.patch" ]; then
  git -C "$DIR" apply --whitespace=nowarn "$HERE/astragram.patch"
fi
if [ -d "$HERE/overlay" ]; then cp -R "$HERE/overlay/." "$DIR/"; fi
bash "$HERE/font.sh" on "$DIR"
