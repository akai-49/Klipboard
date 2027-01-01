#!/usr/bin/env bash
# Rebuilds background.tiff and DS_Store, the look of the install window.
# Run it only after changing background.html or the numbers below. Releases use the saved files.
set -euo pipefail
cd "$(dirname "$0")"

CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

for SCALE in 1 2; do
  "${CHROME}" --headless --user-data-dir="${TMP}/chrome" --hide-scrollbars --force-device-scale-factor="${SCALE}" \
    --window-size=660,500 --virtual-time-budget=5000 --screenshot="${TMP}/${SCALE}.png" "file://${PWD}/background.html" 2>/dev/null
done
sips -s dpiWidth 144 -s dpiHeight 144 "${TMP}/2.png" >/dev/null
tiffutil -cathidpicheck "${TMP}/1.png" "${TMP}/2.png" -out background.tiff

python3 -m venv "${TMP}/venv"
"${TMP}/venv/bin/pip" install -q --disable-pip-version-check dmgbuild==2.0.0
mkdir -p "${TMP}/Klipboard.app"
cat > "${TMP}/settings.py" <<EOF
format = "UDZO"
files = ["${TMP}/Klipboard.app"]
symlinks = {"Applications": "/Applications"}
background = "${PWD}/background.tiff"
window_rect = ((300, 220), (660, 472))
icon_locations = {"Klipboard.app": (185, 232), "Applications": (475, 232)}
icon_size = 112
text_size = 14
EOF
"${TMP}/venv/bin/dmgbuild" -s "${TMP}/settings.py" Klipboard "${TMP}/layout.dmg"
mkdir "${TMP}/mount"
hdiutil attach "${TMP}/layout.dmg" -mountpoint "${TMP}/mount" -nobrowse -readonly -quiet
cp "${TMP}/mount/.DS_Store" DS_Store
hdiutil detach "${TMP}/mount" -quiet
