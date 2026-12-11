/// GitHub es la única fuente de actualizaciones de XSOUND.
///
/// El repositorio publica `web/version.json` y el APK de cada versión en la
/// rama `main`. La app lee el manifiesto desde GitHub y, si el `build` remoto
/// es mayor que el instalado, descarga el APK desde el mismo repositorio.
/// No hay Netlify, servidor propio ni cuentas de por medio.
const String kRepoOwner = 'NaickerG9';
const String kRepoName = 'XSOUND';
const String kRepoBranch = 'main';

/// Página pública del proyecto (respaldo para abrir en el navegador).
const String kRepoUrl = 'https://github.com/$kRepoOwner/$kRepoName';

/// Base de archivos sin procesar de la rama principal.
const String kRawBase =
    'https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$kRepoBranch/';

/// Manifiesto pequeño con la última versión publicada.
const String kUpdateManifestUrl = '${kRawBase}web/version.json';

/// APK de respaldo. `version.json` siempre indica el nombre exacto del APK;
/// esta constante solo se usa si el manifiesto no trae el campo `apk` y debe
/// apuntar al APK de la versión que se está publicando.
const String kUpdateApkUrl = '${kRawBase}XSOUND-1.7.1.apk';

/// Sección de descarga del proyecto.
const String kDownloadPageUrl = '$kRepoUrl#descargar';
