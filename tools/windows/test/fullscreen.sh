#!/bin/bash
# Git Bash, staged Windows build, a local clip and a screen taller than 16:9 (e.g. 16:10):
#   tools/windows/test/fullscreen.sh CLIP
# Opens a muted player on top; checks the composed fullscreen edges, then restoration to a 960x600 client.
set -euo pipefail
T=$(cd "$(dirname "$0")" && pwd)
export STAGE="${STAGE:-$(cd "$T/../../../.." && pwd)/windows-run}"
[ -f "$STAGE/Origin.exe" ] || { echo "stage the Windows build first: tools/windows/stage.sh"; exit 1; }
CLIP=$(cygpath -am "${1:?local clip required}")
[ -f "$CLIP" ] || { echo "clip not found: $CLIP"; exit 1; }
SIZE=$(powershell -NoProfile -Command '
Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;
public static class DisplayPixels {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(System.IntPtr context);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
}
"@
if (![DisplayPixels]::SetProcessDpiAwarenessContext([System.IntPtr](-4))) {
  throw "could not query display pixels with per-monitor DPI awareness"
}
"$([DisplayPixels]::GetSystemMetrics(0)) $([DisplayPixels]::GetSystemMetrics(1))"
' | tr -d '\r')
read -r W H <<< "$SIZE"
(( W * 9 < H * 16 )) || { echo "test needs a display taller than 16:9"; exit 1; }
for mode in first repeat hidden; do
  POST="600:stale,610:key F11"
  [ "$mode" = first ] || POST="$POST,680:key F11,700:stale,710:key F11"
  if [ "$mode" = hidden ]; then
    POST="$POST,760:key UP,780:key DOWN,800:key DOWN"
  else
    POST="$POST,800:key UP"
  fi
  NAME="fullscreen-$mode"
  rm -f "$STAGE/$NAME-screen.png" "$STAGE/$NAME.png"
  SHOW=1 SB_WINDOW=960x600 SB_SKIP_LOGIN=1 SB_PLAY_NOSAVE=1 \
    SB_PLAY_ID="" SB_PLAY_SUBS="," SB_PLAY_TITLE="Fullscreen test" SB_PLAY="$CLIP" SB_PAUSE_AT=1 \
    SB_POST="$POST,940:key F11" SCREEN=920 TIMEOUT=60 \
    bash "$T/../run.sh" "$NAME" 970
  grep -q '\[video\] paused at' "$STAGE/$NAME.log" || { echo "clip did not reach its paused frame"; exit 1; }
  if grep -Eq 'fullscreen.*failed|\[crash\]' "$STAGE/$NAME.log"; then
    echo "fullscreen transition failed"; exit 1
  fi
  python -I - "$STAGE/$NAME-screen.png" "$STAGE/$NAME.png" "$W" "$H" <<'PY'
import sys
from PIL import Image

screen = Image.open(sys.argv[1]).convert("RGB")
expected = tuple(map(int, sys.argv[3:5]))
assert screen.size == expected, f"fullscreen client {screen.size}, monitor {expected}"
w, h = screen.size
# Inspect full edge strips, including the tiny close-button fragment at the top-right.
band = min(16, max(1, (h - w * 9 // 16) // 2))
for y in list(range(band)) + list(range(h - band, h)):
    for x in range(w):
        pixel = screen.getpixel((x, y))
        assert max(pixel) <= 2, f"non-black fullscreen edge at {x},{y}: {pixel}"
window = Image.open(sys.argv[2])
assert window.size == (960, 600), f"restored client is {window.size}"
print(f"PASS {sys.argv[1]}: monitor-sized client, black edges, window restored")
PY
done
