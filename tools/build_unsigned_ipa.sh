#!/usr/bin/env bash
# Solo en macOS: crea el IPA sin firmar que después se firma en ESign.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/app"

flutter pub get
flutter build ipa --release --no-codesign

IPA="$(find build/ios/ipa -maxdepth 1 -name '*.ipa' | head -n 1)"
if [[ -z "$IPA" ]]; then
  echo "No se generó ningún IPA" >&2
  exit 1
fi
cp "$IPA" "$ROOT/XSOUND-unsigned.ipa"
echo "Listo: $ROOT/XSOUND-unsigned.ipa"
