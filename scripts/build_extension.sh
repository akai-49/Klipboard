#!/usr/bin/env bash
# Packages the browser extension: a zip people unpack for Chrome and Brave, and one to upload to the stores.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP}"' EXIT
VERSION="$(sed -n 's/.*MARKETING_VERSION: *"\([0-9.]*\)".*/\1/p' project.yml)"
FOLDER="${TMP}/Klipboard Extension"
mkdir -p dist
rsync -a --exclude '*.test.mjs' --exclude .DS_Store extension/ "${FOLDER}/"
python3 - "${FOLDER}/manifest.json" "${VERSION}" <<'P'
import json, sys
path, version = sys.argv[1:]
found = json.load(open(path))["version"]
sys.exit(f"extension/manifest.json says {found}, project.yml says {version}" if found != version else 0)
P
rm -f docs/downloads/klipboard-extension.zip "dist/klipboard-extension-store-${VERSION}.zip"
(cd "${TMP}" && zip -qrX extension.zip "Klipboard Extension")
mv "${TMP}/extension.zip" docs/downloads/klipboard-extension.zip
# Stores give the extension their own ID and refuse a key.
python3 - "${FOLDER}/manifest.json" <<'P'
import json, sys
manifest = json.load(open(sys.argv[1])); manifest.pop("key")
json.dump(manifest, open(sys.argv[1], "w"), indent=2)
P
(cd "${FOLDER}" && zip -qrX "${TMP}/store.zip" .)
mv "${TMP}/store.zip" "dist/klipboard-extension-store-${VERSION}.zip"
echo "docs/downloads/klipboard-extension.zip and dist/klipboard-extension-store-${VERSION}.zip"
