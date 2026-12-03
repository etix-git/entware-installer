#!/bin/sh
# Stages the app and builds the ipk with ares-package (ares-cli-rs). Runs in the build container.
#   sh tools/package.sh <version>
# The package: app/ (appinfo.json with the version filled in) and scripts/ (entware-webos.sh with
# the version filled in, profile.sh, motd.sh).
set -eu
VERSION=$1
ROOT=$(cd "$(dirname "$0")/.." && pwd)
APP_ID=$(sed -n 's/.*"id": *"\([^"]*\)".*/\1/p' "$ROOT/app/appinfo.json")
STAGE=$ROOT/build/pkg/$APP_ID

rm -rf "$ROOT/build/pkg"
mkdir -p "$STAGE/scripts" "$ROOT/dist"
for f in index.html app.js style.css icon.png largeIcon.png splash.png; do
    install -m 644 "$ROOT/app/$f" "$STAGE/$f"
done
sed "s/@VERSION@/$VERSION/" "$ROOT/app/appinfo.json" > "$STAGE/appinfo.json"
sed "s/@VERSION@/$VERSION/" "$ROOT/scripts/entware-webos.sh" > "$STAGE/scripts/entware-webos.sh"
chmod 755 "$STAGE/scripts/entware-webos.sh"
install -m 644 "$ROOT/scripts/profile.sh" "$STAGE/scripts/profile.sh"
install -m 755 "$ROOT/scripts/motd.sh" "$STAGE/scripts/motd.sh"
install -m 644 "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES.md" "$STAGE/"

rm -f "$ROOT/dist/${APP_ID}_"*.ipk
ares-package -o "$ROOT/dist" "$STAGE"
ls -l "$ROOT/dist/${APP_ID}_${VERSION}_"*.ipk
