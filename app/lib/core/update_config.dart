/// Dirección pública de la web de XSOUND (Netlify).
///
/// Allí viven `app.apk` y `version.json`. La app consulta ese manifiesto para
/// saber si hay una versión nueva y, si la hay, abre la página de descarga.
const String kSiteUrl = 'https://prismatic-madeleine-bcb25b.netlify.app';

/// Manifiesto pequeño con la última versión publicada.
const String kUpdateManifestUrl = '$kSiteUrl/version.json';

/// APK que descarga la web. Se usa como respaldo si el manifiesto no está
/// publicado: un APK más grande significa que hay una versión nueva.
const String kUpdateApkUrl = '$kSiteUrl/app.apk';

/// Sección de descarga de la web.
const String kDownloadPageUrl = '$kSiteUrl/#descargar';
