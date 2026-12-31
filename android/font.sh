#!/bin/bash
# Text that names no font is drawn with the system's one, and an app may not change that. For the iPhone look every such
# place in Telegram's files asks AstraGram instead. 400 of them would drown the patch, so they are replaced here.
# usage: android/font.sh on|off DIR   (off puts Telegram's own text back, before the patch is written)
set -euo pipefail
SRC="$2/TMessagesProj/src/main/java/org/telegram"
if [ "$1" = on ]; then
  S='s/new TextPaint\(/new org.astragram.AstraTextPaint(/g; s/(?<![\w.])Typeface\.DEFAULT\b/org.astragram.AstraIOS.regular()/g; s/setTypeface\(null\)/setTypeface(org.astragram.AstraIOS.none())/g'
else
  S='s/new org\.astragram\.AstraTextPaint\(/new TextPaint(/g; s/org\.astragram\.AstraIOS\.regular\(\)/Typeface.DEFAULT/g; s/setTypeface\(org\.astragram\.AstraIOS\.none\(\)\)/setTypeface(null)/g'
fi
{ grep -rlE 'new TextPaint\(|Typeface\.DEFAULT\b|setTypeface\(null\)|AstraTextPaint|AstraIOS\.(regular|none)\(\)' "$SRC" || true; } | tr '\n' '\0' | xargs -0 -r perl -pi -e "$S"
