#!/usr/bin/env bash
# Flutter con --no-codesign deja el .app dentro del .xcarchive pero NO crea el
# IPA. Este script lo empaqueta manualmente en un IPA sin firmar que ESign puede
# importar y firmar en el iPhone.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHIVE="$ROOT/app/build/ios/archive/Runner.xcarchive"

APP="$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -name '*.app' -print -quit 2>/dev/null || true)"
if [[ -z "$APP" ]]; then
  echo "No se encontró el .app dentro de $ARCHIVE" >&2
  echo "Ejecuta primero: flutter build ipa --release --no-codesign" >&2
  exit 1
fi

OUT_DIR="$ROOT/app/build/ios/ipa"
rm -rf "$OUT_DIR/Payload"
mkdir -p "$OUT_DIR/Payload"
cp -R "$APP" "$OUT_DIR/Payload/"

IPA_NAME="XSOUND-unsigned.ipa"
(
  cd "$OUT_DIR"
  rm -f "$IPA_NAME"
  zip -qry "$IPA_NAME" Payload
)

cp "$OUT_DIR/$IPA_NAME" "$ROOT/$IPA_NAME"
echo "IPA sin firmar listo: $ROOT/$IPA_NAME"
ls -lh "$ROOT/$IPA_NAME"
