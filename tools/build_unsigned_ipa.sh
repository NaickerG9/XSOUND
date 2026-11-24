#!/usr/bin/env bash
# Solo en macOS: crea el IPA sin firmar que después se firma en ESign.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/app"

flutter pub get
# Con --no-codesign Flutter crea el .xcarchive pero NO el .ipa.
flutter build ipa --release --no-codesign

bash "$ROOT/tools/package_unsigned_ipa.sh"
