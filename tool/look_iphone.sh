#!/bin/bash
# Opens the website in this Mac's simulated iPhone, takes a picture and says whether anything is drawn (PROD-180:
# on 29 Dec 2026 the site was white on every iPhone for 37 minutes, while computers showed it).
#   tool/look_iphone.sh [address] [picture.png]      without an address: UAT
# Run it on UAT before the website goes to production, and on production right after. It signs in nowhere.
# An empty page is looked at up to three times: on 1 Jan 2027 the phone had only just been started, and its first
# picture was white although the site was fine.
set -euo pipefail
URL="${1:-https://inteshar-uat.azimuth-iraq.com/}"; OUT="${2:-${TMPDIR:-/tmp}/look-iphone.png}"
ID=$(xcrun simctl list devices available | grep -m1 'iPhone 1[0-9] (' | grep -oE '[0-9A-F-]{36}') || { echo "no simulated iPhone on this Mac (Xcode)"; exit 2; }
xcrun simctl list devices booted | grep -q "$ID" || { xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" >/dev/null; }
SMALL="$(mktemp -d)/s.bmp"
look() {
  xcrun simctl openurl "$ID" "$URL"; sleep "$1"
  xcrun simctl io "$ID" screenshot "$OUT" >/dev/null 2>&1
  sips -Z 400 -s format bmp "$OUT" --out "$SMALL" >/dev/null
  python3 -I - "$SMALL" "$URL" "$OUT" <<'PY'
import struct, sys
b = open(sys.argv[1], 'rb').read()
start, w, h, bits = struct.unpack('<I', b[10:14])[0], *struct.unpack('<ii', b[18:26]), struct.unpack('<H', b[28:30])[0]
n, row = bits // 8, (abs(w) * bits // 8 + 3) // 4 * 4
px = lambda x, y: b[start + (y if h < 0 else abs(h) - 1 - y) * row + x * n:][:3]
# only the page itself: below the clock, above the address bar and the keyboard
page = [px(x, y) for y in range(int(abs(h) * .09), int(abs(h) * .38)) for x in range(abs(w))]
most = max(page.count(c) for c in set(page)) / len(page)
print(f"{'WHITE PAGE' if most > .995 else 'the page is drawn'}: {sys.argv[2]} (one colour covers {most:.1%}; picture {sys.argv[3]})")
sys.exit(most > .995)
PY
}
for S in "${WAIT:-20}" "${AGAIN:-15}" "${AGAIN:-15}"; do SAID=$(look "$S") && break; done
echo "$SAID"; case "$SAID" in *"the page is drawn"*) ;; *) exit 1 ;; esac
