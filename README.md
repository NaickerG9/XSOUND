# XSOUND

Reproductor de música estilo Spotify para Android y iPhone: busca canciones en
YouTube, las reproduce al instante y, cuando te gusta una, la guarda en el
teléfono para escucharla sin internet.

**La app funciona sola.** No necesita PC, servidor ni estar en la misma red:
habla directamente con YouTube. Para llevar tus listas a otro dispositivo hay
un respaldo JSON que se exporta e importa desde Ajustes. Sin cuentas ni nube.

```
Teléfono (Flutter + just_audio + youtube_explode)  -->  YouTube
        |-- búsqueda      (youtubei/v1/search)
        |-- audio         (youtubei/v1/player)
        '-- descargas     almacenamiento interno de la app

Dispositivo A  -- archivo .json -->  Dispositivo B   (sin red, sin cuenta)
```

## Novedades de la 1.7.1

- **El mismo blur en toda la app**: las cabeceras ya no llevan una capa opaca
  encima. Son transparentes sobre el fondo difuminado, así que Inicio,
  Biblioteca, artista, listas y álbum comparten el mismo ambiente sin bandas
  de otro color.
- **Biblioteca vuelve a decir «Tu biblioteca»**, tanto en la cabecera como en
  el estado vacío.
- **Álbum con cabecera fija de verdad**: la carátula, el nombre y todas las
  opciones se quedan arriba. Solo la lista de canciones se desplaza por debajo,
  en su propia capa.
- **Memoria de escucha**, la función nueva: XSOUND recuerda el punto exacto de
  cada canción y lo retoma al volver a ella, incluso después de cerrar la app.
  Inicio estrena la estantería «Continúa donde lo dejaste» con el progreso de
  cada canción. Se puede desactivar en Ajustes o reiniciar una canción desde su
  menú. Ninguna de las apps de música habituales guarda la posición de cada
  tema.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.
- **Actualizaciones desde GitHub**: la app ya no depende de Netlify. Lee
  `web/version.json` del repositorio y descarga el APK desde GitHub; si el
  repositorio sigue privado, raw devuelve 404 y el móvil no puede actualizarse
  sin cuenta.

## Novedades de la 1.7.0

- **Cabeceras que se quedan arriba**: Inicio, Biblioteca, álbum, artista y
  listas mantienen su cabecera visible mientras pasas las canciones. En el
  álbum, la carátula y el nombre se compactan en una barra al bajar, y las
  canciones pasan por debajo.
- **Sin choques con el notch**: las cabeceras respetan la barra de estado;
  al hacer scroll, el texto ya no tapa la hora ni la batería.
- **Biblioteca**: ahora dice «Completa tu biblioteca» en la cabecera y en el
  estado vacío.
- **Inicio**: la barra superior muestra el nombre completo «XSOUND» junto al
  logo y la etiqueta BETA.
- **Carátula del álbum sin conexión**: la portada original se guarda en el
  teléfono y se usa también offline, en la cabecera y en el fondo.
- **Monedas XSOUND**: Ajustes estrena un monedero local que empieza en 0, con
  la X en el centro de una moneda. Todavía no se gastan.
- **Regalo de Navidad**: desde el 25 de diciembre, al abrir la app aparece una
  animación con nieve y un regalo que hay que desenvolver. Al abrirlo se suman
  365 monedas, una sola vez al año.
- **Web más ligera**: secciones que no se ven no se renderizan, animaciones más
  económicas y la nueva sección de monedas con demostración del regalo.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.7

- **Artista correcto en la búsqueda**: si YouTube pone el título de la canción
  como si fuera el artista, XSOUND deduce el dueño real desde el título (por
  ejemplo, “Perreo Pesau - Rauw Alejandro” se muestra como canción “Perreo
  Pesau” de Rauw Alejandro). Si no puede identificar un artista claro, deja el
  campo de artista vacío en vez de inventarlo.
- **Títulos limpios**: la lista de canciones quita el nombre del artista del
  título para mostrar solo la canción.
- **Sección de artistas solo cuando aplica**: si buscas una canción, no aparece
  la sección de artistas con resultados ambiguos.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.6

- **Búsqueda sin artistas falsos**: cuando la consulta parece ser una canción,
  XSOUND ya no muestra nombres de canciones como artistas ni rellena la sección
  de artistas con coincidencias ambiguas. La sección de artistas solo aparece
  cuando la búsqueda parece ser por artista.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.5

- **Búsqueda: artista correcto**: si la consulta coincide con el nombre de una
  canción y los metadatos no identifican claramente al dueño, la búsqueda ya no
  muestra ese título como “artista”; prioriza la canción y oculta artistas
  ambiguos.
- **Incluye mejoras de 1.6.4**: vista de búsqueda ordenada (Todo/canciones/
  artistas/álbumes), búsqueda más resistente y gestión de álbumes guardados.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.4

- **Búsqueda más ordenada y resistente**: la pantalla de búsqueda ahora tiene
  vista "Todo" con secciones de mejor resultado, artistas, canciones y álbumes,
  además de las pestañas por tipo. La búsqueda combina fuentes de YouTube,
  reintenta con respaldo cuando hay pocos resultados y evita perder canciones
  válidas por coincidencias estrictas.
- **Gestión de álbumes en biblioteca**: desde la página de un álbum guardado se
  puede renombrar, eliminar de la biblioteca y borrar sus descargas. Las
  canciones del álbum muestran el menú contextual para quitarlas de la lista u
  otras acciones.
- **Nota sobre versiones de audio**: XSOUND usa fuentes de YouTube; puede
  priorizar y mostrar mejor las versiones disponibles en YouTube, pero no puede
  reemplazar el audio por una versión exclusiva de Spotify.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.3

- **Firma de release configurada**: el build de Android usa configuración de
  firma por `key.properties` (ignorado por git), con R8/minify/shrink y
  ofuscación de Dart. Para no romper las actualizaciones de instalaciones ya
  existentes, la versión publicada mantiene la firma de continuidad compatible;
  el repositorio deja preparada la plantilla para keystore propia.
- **Incluye las correcciones de 1.6.2**: persistencia atómica con respaldo,
  artista más escuchado persistente, crossfade fluido, búsqueda sin filtro
  oficial duro y Ajustes visible en modo offline.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.2

- **Biblioteca protegida ante actualizaciones**: el estado local (likes,
  playlists, descargas, historial, artista más escuchado y ajustes) ahora se
  guarda con escritura atómica y copia de respaldo `.bak`. Si un guardado se
  interrumpe durante una actualización o cierre forzado, la app recupera el
  respaldo en lugar de arrancar vacía.
- **Artista más escuchado persistente**: se guarda también la canción de
  referencia de cada artista, así el perfil de Inicio no desaparece aunque
  falten metadatos en caché tras reiniciar.
- **Crossfade más fluido**: el relevo entre canciones silencia la pista
  principal, pasa la canción saliente al segundo reproductor en la posición
  actual y solo después carga la nueva. Se elimina el corte y el salto atrás
  que se oía al cambiar de canción.
- **Búsquedas sin filtro duro**: los resultados ya no se ocultan cuando no se
  detectan como “oficiales”; los canales oficiales siguen priorizados, pero
  también aparecen otras versiones válidas. Se mantiene el perfil de artista.
- **Ajustes visible sin conexión**: el encabezado de Biblioteca ya no empuja
  fuera de pantalla el icono de configuración cuando aparece el chip de modo
  offline.
- **Auditoría y endurecimiento Android**: backup en nube desactivado, reglas de
  extracción de datos, `MainActivity` no exportada, R8/minify/shrink activados
  en release y build con ofuscación de Dart/símbolos separados.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.1

- **Un solo QR para toda la playlist**: se eliminaron las partes. El QR vuelve
  a ser único incluso en listas importadas de Spotify con cientos de canciones.
  Para que quepan, el enlace viaja compactado: los IDs de YouTube siempre y,
  si hay sitio, títulos, artistas, duración y carátula. En las listas grandes
  los títulos se completan desde YouTube en segundo plano al importar, sin
  bloquear la app. El dibujo crece con el tamaño del enlace para que los módulos
  sigan siendo legibles con la cámara.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.6.0

- **Canción sonando con borde blanco**: en álbumes y playlists numeradas, la
  fila activa lleva un rectángulo blanco alrededor para identificarla de un
  vistazo, siga sonando o esté en pausa.

## Novedades de la 1.5.9

- **Álbum de vuelta al concepto original**: se quitó la portada gigante, los
  degradados y el blur locales que causaban la raya y el descuadre. Vuelve la
  carátula pequeña a la izquierda, el nombre y el artista a la derecha, sobre
  el fondo ambiental de siempre. La cabecera baja entera al scrollear: las
  canciones no se meten encima.
- **Duración conservada**: junto al artista, sin contador en la cabecera.
- **Lo demás se mantiene**: filas grandes, reordenar playlist con pulsación
  larga, búsqueda del canal original y ahorro de datos solo con datos móviles.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.8

- **Álbum estable y limpio**: la carátula ya no se comporta como un appbar
  flotante: baja con el scroll sin paralaje y las canciones no suben encima de
  ella. Sin línea divisora, con la duración junto a «TU BIBLIOTECA».
- **Canciones más grandes**: las filas del álbum tienen portada de 52 px,
  título de 15,5 y más aire, para que se lean de un vistazo.
- **Reordenar playlist**: deja presionada una canción de una lista y aparece
  «Cambiar orden» para subirla, bajarla o mandarla al inicio o al final.
- **Búsqueda del canal original**: primero busca en VEVO/sello/canal oficial;
  si no hay nada oficial, entonces sí muestra otros canales.
- **Ahorro de datos**: nuevo interruptor en Ajustes. Con datos móviles baja la
  calidad del streaming al máximo que no pasa de 96 kbps; en Wi-Fi y en las
  descargas la calidad no cambia.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.7

- **Álbum sin raya y con duración**: la portada nítida se apaga poco a poco y el
  blur corre hacia abajo hasta fundirse con la interfaz. Se conserva la duración
  junto a «TU BIBLIOTECA»; el contador de canciones sigue abajo.
- **Compartir álbumes y playlists**: botón «Compartir» en el álbum y opción en
  el menú de la playlist. Genera un QR y un enlace que contiene la lista; también
  se puede copiar o enviar por otras apps.
- **Escanear QR**: en Biblioteca → + aparece «Escanear QR». Al leerlo se añade
  la playlist o el álbum a la biblioteca; también se puede pegar el enlace.
- **Carátulas animadas**: las listas y álbumes muestran el preview animado de
  YouTube cuando la canción lo tiene (o la copia descargada, sin conexión).
- **Texto de actualización**: «corrección de bugs y mejoras, más fluidez.
  Actualización pequeña al bolsillo, grande a tus oídos».
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.6

- **Álbum más limpio**: se quitó el «23 canciones · duración» que aparecía a la
  derecha de «TU BIBLIOTECA», bajo el nombre del disco. El conteo sigue
  mostrándose abajo, donde sí queda bien.
- **Inicio con blur real**: la tarjeta de «TU ARTISTA MÁS ESCUCHADO» ahora lleva
  un desenfoque de fondo en vez de un simple degradado.
- **Blanco sobre el color**: el texto, el icono, la línea de progreso y los
  botones de esa tarjeta son blancos para que no se tiñan de azul.
- **El color manda la canción que suena**: el blur del Inicio toma el color de la
  carátula en reproducción (verde, rojo, amarillo…) y cambia al cambiar de
  canción, en vez de quedarse fijo en el artista más escuchado.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.5

- **Álbum sin raya de corte**: la portada se ve nítida arriba y se va difuminando
  hacia abajo hasta fundirse con el degradado y el fondo ambiental. Se quitó la
  línea que separaba la imagen de los controles.
- **Adiós al verde fijo**: play, repetir, búsqueda, chips y acentos son blancos;
  la jerarquía se marca con peso y opacidad, no con color. La línea de
  reproducción del reproductor también es blanca.
- **Logo solo con la X**: desaparecieron el círculo y el fondo negro; queda la X
  blanca recortada sobre la pantalla.
- **Color según la carátula**: en Inicio el halo, el botón, la línea y el aviso
  «sin conexión» toman el color de la portada (verde, rojo, amarillo…). El rayo
  del chip «Sin conexión» de Biblioteca hace lo mismo con la canción que suena.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.4

- **Álbum como antes**: vuelve el estilo original de la 1.5.2: portada nítida a
  sangre, título y procedencia encima, controles y chips en sus bloques de
  siempre y el degradado clásico. Se quitan el blur a pantalla completa y el
  panel único que llegaron en la 1.5.3.
- **El resto no cambia**: la X blanca sobre negro sigue en Biblioteca, Inicio y
  Ajustes; el badge del álbum vuelve a su forma original. El Inicio continúa
  tomando el color de cada carátula y las reglas nuevas de recomendaciones
  siguen activas.
- **iOS sigue en su propia versión** (1.4.7 / 21). Solo cambia la APK de Android.

## Novedades de la 1.5.3

- **Álbum conectado con el resto de la app**: la portada ahora se difumina a
  pantalla completa y se funde con el fondo ambiental, sin franjas ni rayas de
  separación. El degradado termina transparente para que la lista parezca una
  sola superficie.
- **Panel único de controles**: reproducir, aleatorio, buscar, guardar, ordenar
  y descargar están juntos en una tarjeta translúcida en vez de dos bloques
  cortados.
- **Logo unificado**: la X blanca sobre negro (badge de XSOUND) sustituye al
  logo verde en Biblioteca, Inicio, Ajustes y el álbum. Nada de la «M» de
  Spotify dentro de la app.
- **Inicio a juego con la carátula**: el halo y los acentos se calculan con el
  color real de la portada del artista; se acabó el verde fijo que chirriaba con
  carátulas rojas, azules o moradas. El punto «BETA» conserva el verde.
- **Recomendaciones más listas**: las reglas de búsqueda y radio viven en
  `app/lib/services/track_ranking.dart`. Priorizan canales oficiales/VEVO,
  bajan covers, karaokes y parodias, descartan clips de 30 s y mixes de una
  hora, quitan duplicados y reparten las semillas entre artistas distintos para
  que la radio suene a ti sin repetir al mismo artista. «Music» suelto ya no
  cuenta como oficial.
- **iOS sigue en su propia versión** (1.4.7 / 21). Estos cambios van solo en la
  APK de Android.

## Novedades de la 1.5.2

- **Perfil con foto real de Spotify**: el perfil del artista abre con su retrato
  a sangre, no con la carátula de un disco. La foto se busca en el perfil público
  de Spotify (con respaldo de otras fuentes públicas) y se guarda en el teléfono
  para que también funcione sin conexión.
- **Álbumes y perfil al estilo de las maquetas**: portada o retrato a sangre que
  se funde con el fondo, controles y detalles encima, lista de canciones debajo.
  En el álbum manda la carátula del disco; en el perfil manda la foto del artista.
  El badge del álbum lleva el logo de XSOUND, nunca la «M» de Spotify.
- **Inicio con retrato**: la tarjeta del artista más escuchado usa también su foto
  de perfil. Si no hay conexión, sigue mostrando la portada elegida a mano.
- **Nuevos controles del perfil**: botón de seguir artista (se guarda en el
  teléfono), tarjeta de RADIO, reproducción en aleatorio y discografía.
- **iOS sigue en su propia versión** (1.4.7 / 21). Estos cambios van solo en la
  APK de Android.

## Novedades de la 1.5.1

- **Inicio hecho perfil, no reproductor**: desaparece la tarjeta de reproducción
  y el buscador del Inicio. Ahora manda tu artista más escuchado: su foto, su
  nombre, las horas que llevas escuchándolo y botones para reproducirlo o abrir
  su perfil.
- **Tiempo de escucha real**: el reproductor cuenta el tiempo por artista y se
  guarda en el teléfono, sin cuentas ni nube.
- **La carátula elegida se aplica de verdad**: se invalidaba por ruta y Flutter
  seguía mostrando la imagen vieja. Ahora cada portada tiene versión y se
  recarga al instante; la elegida por ti gana también dentro de los álbumes.
- **Búsqueda más limpia**: primero salen las canciones del canal oficial, VEVO
  o disquera verificada; los covers, karaokes y parodias quedan detrás.
- **Álbumes guardados con diseño de álbum**: al abrirlos ya no sale la pantalla
  de colección antigua. Se ven grandes la portada y el nombre, y debajo las
  canciones con la carátula del disco.
- **iOS sigue en su propia versión** (1.4.7 / 21). Estos cambios se probarán en
  el IPA cuando se compile; la APK de Android va por separado.

## Novedades de la 1.5.0

- **Inicio con más vida y menos noche**: la tarjeta principal se tiñe con el
  color real de la portada, tiene un mini disco que gira mientras suena y
  muestra la cola y el tiempo de un vistazo. El buscador queda a un toque desde
  la cabecera.
- **Álbum estilo Apple Music**: portada grande y centrada, título y artista
  debajo, acciones redondas (reproducir, aleatorio, descargar y guardar) y una
  lista de canciones más limpia y ordenada.
- **Corregir carátulas con una pulsación larga**: mantén pulsada la portada de
  una canción (en la lista, en Inicio o en el reproductor) y elige otra de las
  que ya tienes descargadas. También puedes restaurar la original.
- **Más fluido en gama baja**: se quitan desenfoques que se recalculaban en cada
  frame (mini reproductor y barra inferior) y el cambio de pestañas ya no anima
  opacidad ni escala; las transiciones son más cortas.
- **Crossfade más estable**: no arranca en canciones cortas ni al reanudar cerca
  del final, se cancela al pausar, buscar o cambiar de cola y ya no deja tres
  pistas sonando a la vez.
- **iOS sigue en su propia versión** (1.4.7 / 21). Estos cambios se probarán en
  el IPA cuando se compile; la APK de Android va por separado.

## Novedades de la 1.4.6

- **Reconocimiento de canciones arreglado**: al terminar de escuchar ya no queda
  una pantalla negra. Si Shazam encuentra la canción, se muestra su portada,
  título y artista con opciones de buscarla o reproducirla; si no la entiende,
  aparece un mensaje claro: «Ups, no te entendí muy bien», con *Intentar de
  nuevo* y *Cerrar*.
- **Cancelar el reconocimiento**: el diálogo de escucha tiene un botón
  *Cancelar* que corta la grabación y la consulta en curso sin avisos ni hojas
  de error.
- El resultado se abre solo después de que se cierre el diálogo de escucha,
  para que no quede el velo oscuro de la transición anterior.

## Novedades de la 1.4.5

- **Buscar canción con un botón bonito**: el texto «¿Qué canción es?» se cambia
  por un botón circular de cristal con el icono de ecualizador y un anillo de
  progreso mientras Shazam escucha.
- **Animaciones más rápidas y pulidas**: entrar en un álbum, artista, lista o
  letras tarda ~210 ms con fundido y desplazamiento mínimo; el cambio de
  pestañas y la subida/bajada del reproductor también se acortan.
- **iOS puesto a punto**: la sesión de audio se activa al arrancar, se inicia
  el servicio de reproducción para la pantalla de bloqueo y las URLs de audio
  llevan las cabeceras que AVFoundation necesita. La barra de estado y los
  márgenes quedan cuadrados. Todo para compilar el IPA en `ios/` con Codemagic.

## Novedades de la 1.4.4

- **Transiciones entre pestañas**: leve fundido y escala al pasar de Inicio a
  Buscar, de Buscar a Biblioteca y entre todas las pestañas, tanto al tocar la
  barra inferior como al deslizar. El contenido de cada pantalla no se
  reconstruye: solo se animan opacidad y transformación.
- **Reproductor más fluido**: al subirlo o bajarlo se mueve solo la capa
  visual (transform/opacidad), sin repintar la página completa ni el fondo
  difuminado. El gesto continúa la animación de apertura y el cierre acompaña
  al dedo hasta desaparecer, sin saltos.
- Llega como **microactualización interna**: desde la 1.4.3 la app descarga e
  instala la 1.4.4 sin volver a buscar un APK por internet.

## Novedades de la 1.4.3

- **Microactualizaciones dentro de la app**: cuando hay una versión nueva,
  XSOUND avisa con una notificación y un panel propio. La descarga ocurre
  dentro de la app, se comprueba el tamaño y el SHA-256 del APK y se abre el
  instalador de Android. Al terminar, XSOUND intenta reabrirse sola; si el
  sistema bloquea el arranque en segundo plano, deja una notificación para
  abrirla con un toque. Ya no hay que buscar y descargar APK sobre APK.
- **Letras más precisas**: la búsqueda exige que coincida el título (no vale
  una canción cualquiera del mismo artista), entiende acentos y alfabetos no
  latinos, descarta versiones con una duración muy distinta y usa una caché
  nueva para no reutilizar letras equivocadas de antes.
- **Reproductor de Inicio renovado**: tarjeta con marco degradado y brillo,
  portada con entrada animada y ecualizador, barra de progreso que se puede
  tocar o arrastrar para saltar, botón de *Me gusta* y controles de cristal.
  Mantiene la fluidez: las animaciones se aíslan y no reconstruyen la página.

## Novedades de la 1.4.2

- **Letras ajustables**: en la pantalla de letras hay botones `−` / `+` para
  retrasar o adelantar la sincronización de cada canción 0,5 s. El ajuste se
  guarda en el teléfono. La búsqueda usa también la duración de LRCLIB para
  elegir la versión correcta.
- **Audio espacial**: interruptor en *Ajustes → Audio* que activa el realce de
  sonoridad y una curva de graves/presencia con los efectos nativos de Android.
  No hay que descargar nada: ya viene en la APK.
- **Crossfade real**: dos reproductores solapan las canciones; la que termina
  baja de volumen mientras la que entra sube, también al pulsar "siguiente".
- **Fluidez**: la transición del reproductor completo anima solo su
  transformación (sin reconstruir toda la página 60 veces por segundo), el
  progreso se actualiza a 8 Hz y los fondos con blur quedan aislados con
  `RepaintBoundary`.

## Novedades de la 1.4.1

- **Letras corregidas**: se limpian las marcas de palabra (`<00:12.34>`) que
  LRCLIB devuelve en algunas canciones, se ignoran las líneas duplicadas y se
  evita que la letra de la canción anterior se pinte al saltar de tema.
- **Traspaso por respaldo JSON**: en *Ajustes → Traspaso* puedes exportar tus
  *Me gusta*, playlists, álbumes y búsquedas a un archivo `.json` y abrirlo en
  otro teléfono para importarlos. Las listas se unen sin duplicar canciones.
  No sale nada a internet ni hace falta que los dispositivos estén juntos.
- **IPA para iPhone**: el proyecto incluye el runner de iOS y la carpeta `ios/`
  con `codemagic.yaml` e instrucciones para generar un `.ipa` sin firmar en la
  nube, listo para importar en ESign y firmar con tu certificado corporativo.
  La versión de iOS usa el mismo código que Android, con `AVAudioSession`
  activado para que la música suene también con la pantalla bloqueada.
- **Sin versión de escritorio ni QR**: se eliminaron el AppImage, el panel de
  escritorio, el escáner de QR y el servidor local. La app móvil sigue siendo
  autónoma y no pide permiso de cámara.

## Novedades de la 1.3.6

- **Barra inferior neutra**: el desenfoque de *Inicio / Buscar / Biblioteca* ya
  no tiene resplandor verde; usa el color de la base y el brillo de la píldora
  activa es blanco, para que el blur concuerde con el fondo oscuro.

## Novedades de la 1.3.5

- **Barra de estado translúcida**: dejó de mostrarse como un velo verde sobre el
  blur ambiental. Ahora es transparente con un velo neutro debajo y se desliza
  con un gesto para abrir los ajustes rápidos de Android.
- **Salida de audio en las opciones**: el icono de audio bajó al reproductor
  completo, junto a *Letras*, *Descargar*, *Me gusta*, *Añadir* y *Sueño*; ya no
  descuadra los controles de reproducción.
- **Aviso de versión nueva**: además del panel dentro de la app, sale una
  notificación en la bandeja de Android. Si la web todavía no publica
  `version.json`, la app detecta un APK más grande que el instalado y avisa
  igualmente, sin proponer versiones más antiguas.

## Novedades de la 1.3.4

- **Modo negro mate**: en *Ajustes* puedes desactivar el blur ambiental. La app
  queda en negro sólido y el acento toma el color del icono elegido (blanco para
  el clásico, verde neón, morado aurora, oro, hielo o rubí).
- **Reconocimiento de canciones**: el botón *¿Qué canción es?* en *Buscar*
  escucha unos segundos con el micrófono y, sin servidor propio ni claves,
  identifica el tema estilo Shazam. Después puedes buscarlo o reproducirlo.
- **Biblioteca aún más limpia**: una sola lista continua con *Me gusta* anclado,
  playlists y álbumes mezclados por fecha y *Descargas* al final, cada fila con
  una sola etiqueta (“Playlist” o “Álbum”) y su número de canciones.
- **Descargas sin bug**: el botón *Volver* siempre aparece y tocar la pestaña
  Biblioteca regresa a la lista completa.
- **Reproductor y estado**: el corazón duplicado junto al icono de audio desapareció,
  la salida de audio bajó a los controles y la barra de estado ya no tiñe de verde:
  puedes deslizarla para abrir los ajustes rápidos.
- **Búsqueda más fluida**: resultados deduplicados y ordenados por relevancia,
  con descarte de respuestas atrasadas cuando escribes rápido.

## Novedades de la 1.3.3

- **Actualizaciones internas**: la app consulta `version.json` en GitHub
  (desde la 1.7.1; antes se alojaba en Netlify) al arrancar, al volver del
  segundo plano y al recuperar la conexión.
  Si hay un APK más nuevo, muestra un aviso con las novedades y abre la página
  de descarga. También puedes buscar actualizaciones desde *Ajustes*.
- **“Hecho para ti” en Inicio**: las recomendaciones calculadas con tus gustos
  (lo último que escuchaste, tus me gusta y tus descargas) ahora viven en la
  pantalla de Inicio, en lugar de “Música recomendada”.
- **Búsqueda estilo Spotify**: nueva pestaña *Artistas*. Si buscas a un artista
  conocido aparece el resultado principal con la insignia de **verificado**;
  al abrirlo ves su perfil con foto, botón *Reproducir*, discografía completa y
  *Últimos estrenos*.
- **Blur uniforme**: se eliminó el desenfoque local del álbum que dejaba una
  raya/rectángulo distinto. Ahora el fondo ambiental global difumina toda la
  pantalla de la misma forma en álbumes, playlists y *Me gusta*.
- **Barra inferior más limpia**: la píldora del apartado activo cubre icono y
  texto completos, con un degradado translúcido y una sombra suave.
- **Reproductor ordenado**: el título de la canción ya no se descuadra con el
  corazón y la salida de audio; ahora van en su propia fila centrada.
- **Animaciones más fluidas**: las pestañas ocultas pausan sus animaciones
  (`TickerMode`) y se recortaron reconstrucciones innecesarias.

## Novedades de la 1.3.2

- **Fondo sin cortes**: el ambiente difuminado ocupa toda la pantalla con
  `TileMode.clamp`. Se acabó la banda de otro color que partía la cabecera de
  *Me gusta* y las playlists.
- **Biblioteca de una sola vista**: *Me gusta* anclado arriba, después tus
  playlists, tus álbumes y las descargas. Sin filtros ni submenús.
- **Arranque sin internet**: si no hay red, la app abre directamente en
  Biblioteca y muestra solo lo descargado. Al volver la conexión regresa sola
  a Inicio.
- **Radio automática estilo Spotify**: al tocar una sola canción en Buscar se
  encolan parecidas y la música no se corta al terminar. Se combinan varias
  semillas (lo último que oíste, tus me gusta y tus descargas).
- **Carátulas offline y animadas**: al descargar se guarda la portada y, si
  YouTube la ofrece, su preview animado en WebP. Ninguna canción se queda sin
  carátula: al arrancar se rellenan las que falten.
- **Temporizador de sueño abajo**: la luna ya no ocupa la cabecera (ahora
  centrada de verdad); el temporizador vive en los accesos del reproductor.
- **Barra inferior flotante de cristal**: blur real, bordes redondeados,
  sombra y píldora deslizante. El indicador de gestos de Android se oculta.

## Novedades de la 1.3.1

- **Temporizador de sueño**: 15, 30, 45 o 60 minutos, o *fin de la canción*.
  La música baja poco a poco y se detiene sola. Está en el reproductor completo
  (icono de luna) y, más rápido, **manteniendo pulsado el mini reproductor**.
- **Más fluida que nunca**: el fondo ambiental se difumina una sola vez y se
  reutiliza al hacer scroll, el progreso de las barras se actualiza aparte (sin
  reconstruir media app) y las tarjetas solo se repintan si cambia *su* canción.
- **Píldora del menú inferior** colocada justo debajo del icono, con el tamaño
  exacto de la ranura.
- **Letras más ligeras**: la letra ya no se reconstruye 60 veces por segundo,
  solo cuando cambia la línea que suena.
- Las tres pestañas se crean una sola vez: cambiar de pestaña no reconstruye
  Inicio, Buscar y Biblioteca.

## Novedades de la 1.3.0

- **Fondo ambiente con la portada**: el color de la app se tiñe y se difumina
  con la carátula de la canción que suena. También en álbumes y playlists.
- **Sin avisos por cada descarga**: la canción aparece con el icono de
  descargado en la biblioteca, sin molestar con un mensaje cada vez.
- **Una sola palomita por canción** y un icono de descargado más limpio.
- **Cabecera nueva**: la X del logo + *SOUND*, sin repetir la X.
- **Más fluida**: se eliminaron animaciones pesadas, las listas solo se
  repintan cuando cambia su canción y las transiciones entre pantallas son
  más suaves.
- **Notificación con controles**: anterior, pausa y siguiente reales, además
  de la carátula y el título.
- **Ecualizador** con presets y bandas, **crossfade** y **salida de audio**
  (altavoz o automática).
- **Seis iconos** de la X: clásico, neón, aurora, oro, hielo y rubí.
- **Búsquedas recientes** guardadas y recomendaciones en la biblioteca.
- **Sin radio** y sin el aviso de "sin conexión": nada descuadra la pantalla.

## Novedades de la 1.2.0

- **Tu biblioteca estilo Spotify**: *Me gusta* queda fijado arriba y debajo
  aparecen tus playlists y tus álbumes, con filtros *Playlists / Álbumes /
  Descargas*.
- **Álbumes de verdad en Buscar**: nueva pestaña *Álbumes* con portada,
  artista y año. Abre uno para ver sus canciones, **guardarlo en tu
  biblioteca** y elegir si **descargarlo entero** o no.
- **Desliza entre pestañas** (Inicio ↔ Buscar ↔ Biblioteca) con el dedo, como
  en iOS, o usa la barra flotante de cristal.
- **Minimiza el reproductor**: en la pantalla completa, arrastra hacia abajo y
  vuelves exactamente a la pestaña donde estabas.
- **Inicio renovado**: ambiente con halos que respiran, tarjeta *Sigue
  escuchando* con la portada difuminada, accesos rápidos y estantes.
- **Logo nuevo**: cuadro negro redondeado, X blanca recortada y textura de
  puntos. También en el icono, el arranque y la notificación.
- Blur y animaciones suaves en la barra de navegación y el mini reproductor.

## 1. Instalar en Android (APK)

El APK ya compilado está en la raíz del proyecto:

```
XSOUND-1.7.1.apk
```

1. Copia el `.apk` al teléfono (cable, Telegram, Drive…).
2. Ábrelo y permite "instalar apps desconocidas" cuando lo pida el sistema.
3. Al abrir XSOUND acepta las notificaciones: se usan para los controles del
   reproductor en segundo plano y para avisar de versiones nuevas.

Requiere Android 7.0 o superior y conexión a internet para buscar y escuchar.

Desde la **1.7.1** las actualizaciones se leen directamente de GitHub
(`raw.githubusercontent.com/NaickerG9/XSOUND/main/web/version.json`). El
repositorio debe ser **público** para que el teléfono pueda consultar el
manifiesto y descargar el APK sin iniciar sesión. Si es privado, cambia su
visibilidad en GitHub: *Settings → General → Danger Zone → Change visibility*.

### Instalar en iPhone (.ipa firmado con ESign)

Desde Linux **no se puede compilar un IPA**: Xcode solo corre en macOS. El
proyecto trae dos formas de compilarlo gratis en la nube y obtener un `.ipa`
**sin firmar**:

1. **GitHub Actions**: abre *Actions → Compilar IPA sin firmar (para ESign) →
   Run workflow*. Al terminar, descarga el artefacto `XSOUND-unsigned-ipa` y
   extrae `XSOUND-unsigned.ipa`. El workflow está en
   `.github/workflows/build-unsigned-ipa.yml` y también se dispara al subir un
   tag `v*`.
2. **Codemagic**: importa `codemagic.yaml`; compila en un `mac_mini_m2` con
   Flutter 3.50 y deja el IPA en `app/build/ios/ipa/`.

Si tienes un Mac, también puedes correr `tools/build_unsigned_ipa.sh`.

Luego, en el iPhone:

1. Envía el `.ipa` al teléfono (Telegram, iCloud Drive, Google Drive o cable).
2. Abre **ESign → Archivos (Files) → ⋯ → Importar** y selecciona el IPA.
3. Toca el IPA → **Firmar (Signature)** → elige el certificado corporativo
   → **Firmar** y después **Instalar**.

El IPA se entrega sin firma a propósito: ESign lo firma en el teléfono con el
certificado que ya tienes configurado. Mantén activo el perfil DNS mientras
uses ese certificado, tal como indica tu configuración.

### Pasar tus playlists a otro dispositivo

1. En el dispositivo de origen: **Ajustes → Traspaso → Exportar respaldo**.
   Se crea un archivo tipo `xsound-respaldo-20261123-2030.json` y se abre el
   menú para guardarlo en Drive, enviarlo por Telegram o compartirlo por
   AirDrop.
2. En el otro dispositivo: **Ajustes → Traspaso → Importar respaldo** y elige
   ese JSON.
3. XSOUND muestra cuántas listas y canciones nuevas se añadieron.

Incluye *Me gusta*, playlists, álbumes y búsquedas. **No incluye el audio
descargado**: esos archivos se vuelven a bajar al reproducirlos. Importar el
mismo respaldo dos veces no duplica nada. Admite también los JSON antiguos con
formato `xsound-link`.

## 2. Qué hace la app

## 2. Qué hace la app

- **Inicio**: tarjeta *Sigue escuchando* con la portada difuminada, accesos
  rápidos, tu música guardada y **Hecho para ti** con recomendaciones según tus
  gustos. Fondo ambiental difuminado que cambia con la canción.
- **Buscar**: resultados de YouTube con reproducción inmediata, pestañas de
  **canciones, artistas y álbumes** reales de YouTube Music. Los artistas
  conocidos salen **verificados** y su perfil muestra discografía y últimos
  estrenos.
- **Tu biblioteca**: *Me gusta* anclado arriba; después tus playlists, tus
  álbumes y tus descargas, todo en una sola vista continua.
- **Playlists y álbumes propios**: crea una lista desde cero o guarda cualquier
  canción con *Añadir a playlist* / *Guardar en álbum* (menú ⋯ de cada canción).
- **Importar de Spotify**: pega un enlace público de playlist o álbum y XSOUND
  busca cada canción en YouTube. Muestra el progreso canción por canción.
- **Descarga por álbum**: dentro de un álbum o playlist hay un botón
  *Descargar todo* que guarda audio y portada de todas sus canciones para
  escucharlas sin internet.
- **Letras estilo Apple Music**: fondo con la portada desenfocada, tipografía
  grande y la línea que suena resaltada. Se obtienen de LRCLIB, se sincronizan
  con la reproducción y se guardan en disco.
- **Crossfade**: fundido de salida al terminar un tema y de entrada al empezar
  el siguiente (1–12 s, se activa en Ajustes).
- **Radio y recomendaciones**: al acabar la cola sigue con canciones parecidas
  y del mismo artista (relacionados de YouTube), filtradas por duración.
- **Me gusta = descarga**: al marcar el corazón se baja el audio (m4a) y la
  portada al almacenamiento interno; se puede desactivar en Ajustes.
- **Reproductor**: mini reproductor de cristal; pantalla completa con portada
  desenfocada, cola de reproducción y controles en la notificación. Desliza
  hacia abajo en la pantalla completa para minimizarla y volver a tu pestaña.
- **Sin conexión**: con el modo activado solo se muestra la música descargada.
- **Ajustes**: se abren con el engranaje de la esquina de *Tu biblioteca*:
  descarga automática, modo sin conexión, crossfade, radio automática,
  respuesta de audio, espacio usado, borrar descargas y traspaso por respaldo.

## 3. Compilar desde el código

Requisitos: Flutter 3.50 (stable), SDK de Android para el APK y macOS/Xcode
(o la nube) para el IPA.

### APK (en Linux)

```bash
cd app
flutter pub get
flutter build apk --release
# APK: build/app/outputs/flutter-apk/app-release.apk
```

Instalar con cable:

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### Publicar una actualización (GitHub)

1. Sube `version` y `build` en `app/pubspec.yaml` (el `build` debe ser mayor
   que el instalado en el teléfono).
2. Compila el APK y copia el resultado a la raíz como
   `XSOUND-<versión>.apk`.
3. Actualiza `web/version.json`: `version`, `build`, las `notes` exactas, el
   nombre del `apk`, su `sha256`, su `size` y `url`.
4. Haz commit y `git push` a `main`. La app lee el manifiesto desde
   `raw.githubusercontent.com/NaickerG9/XSOUND/main/web/version.json` y
   descarga el APK indicado en el campo `apk`.

No hace falta publicar nada en Netlify ni en otro hosting: GitHub es la única
fuente de actualizaciones. El repositorio debe ser público (raw no sirve
archivos de repositorios privados sin token).

### IPA sin firmar (para ESign)

```bash
# En macOS, o desde Actions/Codemagic en la nube:
cd app
flutter build ipa --release --no-codesign
# IPA: build/ios/ipa/*.ipa
```

El runner de iOS está en `app/ios/`, con permiso de micrófono, modo de audio en
segundo plano y la opción de compartir archivos para el respaldo JSON. El
workflow completo está en `.github/workflows/build-unsigned-ipa.yml`.

### Pruebas

```bash
cd app
flutter test test/backup_transfer_test.dart
flutter analyze
```

## 4. Cómo consigue el audio

YouTube limita las URLs de sus clientes clásicos: ANDROID/IOS solo permiten los
primeros ~1 MB (después responden 403) y WEB/TV exigen resolver un reto en
JavaScript. XSOUND usa el cliente **VISIONOS** (Apple Vision Pro) con un
`visitorData` reciente, que entrega URLs completas y sin token PO.

- Búsqueda y datos: `youtubei/v1/search` y `youtubei/v1/player`.
- Resolución de audio: `lib/services/vision_client.dart`.
- Si ese camino falla, se intenta el respaldo con `youtube_explode_dart`
  (`lib/services/youtube_service.dart`).

### Spotify (solo lectura)

XSOUND no pide cuenta ni token de Spotify: abre la página de incrustación
pública `https://open.spotify.com/embed/{playlist|album|track}/{id}` y lee el
JSON `__NEXT_DATA__`. Después busca cada canción en YouTube (de 3 en 3) y arma
la playlist o el álbum dentro de la app. Las listas privadas no se pueden leer.

### Letras

Se consultan en [LRCLIB](https://lrclib.net) (`/api/get` y `/api/search`), que
devuelve la letra sincronizada en formato LRC. El parser y la caché en disco
están en `lib/services/lyrics_service.dart`.

### Recomendaciones

La radio usa `youtubei/v1/next` (la misma lista de "relacionados" de YouTube)
con el cliente VISIONOS. Se descartan videos de menos de 90 s y mixes de más de
15 min, y se deduplica por id.

## 5. Estructura

```
app/lib/                    app Flutter (ui, services, models, core)
app/lib/services/backup_service.dart   exportar/importar respaldo JSON
app/android/                audio_service, iconos y permisos
app/ios/                    runner iOS (AVAudioSession, background audio, permisos)
ios/                        guía y codemagic.yaml listos para Codemagic
.github/workflows/          GitHub Actions que compila el IPA en macOS
codemagic.yaml             la misma compilación en Codemagic
tools/build_unsigned_ipa.sh  atajo para compilar el IPA en un Mac
server/                     servidor Python antiguo (opcional, ya no se usa)
```

## 6. Problemas conocidos y solución

**La app se cerraba sola al abrir (versión 1.0.0).** La pantalla de arranque
usaba `@mipmap/ic_launcher` dentro de un `<bitmap>`; en Android 8+ ese recurso
es un icono adaptativo, no un PNG, y el sistema lanzaba
`Resources$NotFoundException` antes de dibujar la app. Corregido en 1.0.1 con
`res/drawable-nodpi/launch_logo.png`.

**No salían los controles en la notificación.** Dos causas, ambas corregidas en
1.0.1:

- Android 13+ exige pedir `POST_NOTIFICATIONS` en tiempo de ejecución
  (`MainActivity.kt` expone el canal `xsound/permissions`).
- El build release renombraba los recursos y `audio_service` los busca por
  nombre; se desactivó con `android.enableResourceOptimizations=false`.

**MIUI / HyperOS cierra la música al bloquear el teléfono.** Es el ahorro de
batería de Xiaomi. Solución en el teléfono:

1. Ajustes → Aplicaciones → XSOUND → **Ahorro de batería** → *Sin restricciones*.
2. En la pantalla de apps recientes, mantén XSOUND y pulsa el candado para
   fijarla.
3. Ajustes → Batería → **Inicio automático** → activa XSOUND.

## Notas

- Uso personal: descarga únicamente contenido que tengas derecho a escuchar
  según las condiciones de YouTube.
- Si YouTube vuelve a cambiar sus restricciones, actualiza la app: el punto
  sensible está en `vision_client.dart`.
- El logo y los iconos se pueden regenerar con `python3 tools/make_logo.py`.
