#!/bin/bash
# Puts the FFmpeg libraries of a newer Telegram for Android into the pinned source. 13.5.0 built them from FFmpeg
# release/9.1 (97bfcd7fe3) with 47 repairs of its own against broken and hostile files; 13.4.6 has plain n9.1. The
# public headers and the components are the same, so the JNI code is not touched. The five libraries of an ABI share
# private structures: always replace all of them. x86 is not built by us and keeps the old ones.
# The sources: third_party/ffmpeg, jni/prebuild/patches/ffmpeg and jni/prebuild/build_ffmpeg.sh at the commit in FFMPEG.
# When UPSTREAM moves to 13.5.0 or later, delete this script, FFMPEG and their lines in prepare.sh and export.sh.
# usage: android/ffmpeg.sh DIR
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="$1"
COMMIT="$(sed -n 's/^# commit //p' "$HERE/FFMPEG")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
grep -v '^#' "$HERE/FFMPEG" > "$TMP/SUMS"
FILES=()
while read -r _ f; do
  test -f "$DIR/$f"   # a file that Telegram no longer has would stay unused and hide that
  FILES+=("$f")
done < "$TMP/SUMS"
# a repository of its own that downloads only these files; raw.githubusercontent.com limits the number of requests
mkdir "$TMP/files"
git init -q "$TMP/git"
git -C "$TMP/git" remote add origin "$(sed -n 1p "$HERE/UPSTREAM")"
git -C "$TMP/git" fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git -C "$TMP/git" --work-tree="$TMP/files" checkout -q "$COMMIT" -- "${FILES[@]}"
(cd "$TMP/files" && shasum -a 256 -c "$TMP/SUMS" > /dev/null)
cp -R "$TMP/files/." "$DIR/"
grep -h FFMPEG_VERSION "$DIR/TMessagesProj/jni/prebuild/include/arm64-v8a/libavutil/ffversion.h"
