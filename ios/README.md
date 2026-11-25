# iOS / IPA de XSOUND

Esta carpeta reúne lo necesario para compilar la versión de iOS **con el mismo
código que Android**. La app Flutter está en `app/`; el runner nativo de iOS,
en `app/ios/`. Desde Linux no se puede crear un IPA (Xcode solo corre en
macOS), así que la compilación se hace en Codemagic.

## Compilar en Codemagic

1. Sube el repositorio a GitHub.
2. En Codemagic: **Add application → Repository → Flutter**.
3. Selecciona el workflow `build-unsigned-ipa`.
   - Si Codemagic no detecta el archivo, copia `ios/codemagic.yaml` a la raíz
     del repo con el nombre `codemagic.yaml`, o pon esa ruta en
     *Configuration → Workflow → Configuration file path*.
4. Elige una máquina `mac_mini_m2`, Flutter `3.50.0` y Xcode `latest`.
5. Inicia la compilación. El artefacto se llama **`XSOUND-unsigned.ipa`**.

El workflow hace exactamente esto:

```bash
cd app && flutter pub get
source ios/version.env
cd app && flutter build ipa --release --no-codesign \
  --build-name "$IOS_VERSION" --build-number "$IOS_BUILD"
bash tools/package_unsigned_ipa.sh
```

`package_unsigned_ipa.sh` convierte el `.app` del `.xcarchive` en un IPA sin
firmar. La firma se hace después en el iPhone con ESign.

## Versiones separadas

Android e iOS llevan **números de versión independientes**:

- Android: `app/pubspec.yaml` (`1.4.6+20`) y `web/version.json`. Solo se
  publica un APK nuevo cuando toca una versión de Android.
- iOS: `ios/version.env` (`IOS_VERSION=1.4.7`, `IOS_BUILD=21`). Codemagic lo
  lee y lo pasa a `flutter build ipa` con `--build-name`/`--build-number`.

Así, un arreglo exclusivo de iOS no obliga a generar ni subir un APK nuevo.
Para cambiar la versión del iPhone, edita solo `ios/version.env`.

## Instalar en el iPhone

1. Pasa `XSOUND-unsigned.ipa` al móvil (AirDrop, Telegram, iCloud Drive…).
2. Abre **ESign → Archivos → ⋯ → Importar** y selecciona el IPA.
3. Toca el IPA → **Firmar (Signature)** → elige tu certificado → **Firmar e
   instalar**.

## Ajustes específicos de iOS ya incluidos

- `app/ios/Runner/AppDelegate.swift` pone la categoría `.playback` desde el
  primer frame, y `audio_session` (en `lib/main.dart`) la configura y activa
  antes de reproducir: sin eso AVFoundation silencia la música o rechaza el
  audio. Si la URL de YouTube caduca, el reproductor la renueva y reintenta
  automáticamente una vez.
- `app/ios/Runner/Info.plist` incluye `UIBackgroundModes = audio`, permiso de
  micrófono para «¿Qué canción es?», barra de estado clara y compartición de
  archivos para el respaldo JSON.
- `lib/main.dart` inicia `AudioService` también en iOS, para los controles de
  la pantalla de bloqueo.
- `lib/services/player_service.dart` añade `Referer` y `User-Agent` móvil a
  las URLs de audio de YouTube, que AVFoundation exige.
- Las canciones, listas, descargas y ajustes son los mismos que en Android.
  No hay cuentas ni nube; el traspaso sigue siendo JSON en *Ajustes → Traspaso*.

> Nota: el actualizador interno es exclusivo de Android (instala APK). En iOS
> las versiones nuevas se instalan con el IPA firmado desde ESign.
