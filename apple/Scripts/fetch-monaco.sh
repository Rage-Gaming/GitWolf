#!/usr/bin/env bash
# Downloads the Monaco editor (the editor core of VS Code, MIT licence) into Resources/monaco/vs.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="0.52.2"
INTEGRITY="sha512-GEQWEZmfkOGLdd3XK8ryrfWz3AIP8YymVXiPHEdewrUq7mh0qrKrfHLNCXcbB6sTnMLnOZ3ztSiKcciFUkIJwQ=="
DEST="Resources/monaco/vs"
[ -f "$DEST/loader.js" ] && exit 0
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
(cd "$WORK" && npm pack "monaco-editor@$VERSION" --silent --ignore-scripts >/dev/null)
ARCHIVE="$WORK/monaco-editor-$VERSION.tgz"
ACTUAL="sha512-$(openssl dgst -sha512 -binary "$ARCHIVE" | openssl base64 -A)"
[ "$ACTUAL" = "$INTEGRITY" ] || { echo "Monaco checksum mismatch" >&2; exit 1; }
tar -xzf "$ARCHIVE" -C "$WORK"
rm -rf "$DEST"
mkdir -p "$DEST"
cp "$WORK/package/min/vs/loader.js" "$DEST/"
for dir in base basic-languages editor language; do cp -R "$WORK/package/min/vs/$dir" "$DEST/$dir"; done
cp "$WORK/package/LICENSE" Resources/monaco/LICENSE.txt
echo "Monaco $VERSION installed in $DEST"
