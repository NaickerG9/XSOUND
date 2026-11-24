/// Artistas conocidos que mostramos con la insignia de verificado.
///
/// YouTube Music no expone de forma fiable el check de "verificado" en los
/// resultados de búsqueda, así que combinamos dos señales: la insignia que a
/// veces llega en el vídeo y esta lista curada de artistas de primer nivel.
class KnownArtists {
  const KnownArtists._();

  static const Set<String> _names = {
    // Latino / urbano
    'bad bunny', 'karol g', 'shakira', 'feid', 'rauw alejandro', 'peso pluma',
    'ozuna', 'j balvin', 'maluma', 'daddy yankee', 'anuel aa', 'myke towers',
    'mora', 'manuel turizo', 'sebastian yatra', 'camilo', 'becky g',
    'natti natasha', 'anitta', 'luis fonsi', 'enrique iglesias',
    'ricky martin', 'marc anthony', 'romeo santos', 'prince royce',
    'natanael cano', 'junior h', 'grupo frontera', 'fuerza regida',
    'los bukis', 'marco antonio solis', 'juan gabriel',
    'vicente fernandez', 'alejandro fernandez', 'christian nodal',
    'bizarrap', 'duki', 'tiago pzk', 'maria becerra', 'tini', 'lali',
    'emilia', 'nicki nicole', 'trueno', 'wos', 'cazzu', 'paulo londra',
    'khea', 'quevedo', 'aitana', 'lola indigo', 'rosalia', 'c tangana',
    'juanes', 'residente', 'calle 13', 'bomba estereo', 'mon laferte',
    'julieta venegas', 'natalia lafourcade', 'zoe', 'cafe tacvba', 'mana',
    // Global
    'taylor swift', 'drake', 'the weeknd', 'ariana grande', 'billie eilish',
    'coldplay', 'ed sheeran', 'bts', 'blackpink', 'jung kook', 'dua lipa',
    'post malone', 'travis scott', 'kendrick lamar', 'eminem', 'rihanna',
    'beyonce', 'nicki minaj', 'cardi b', 'olivia rodrigo', 'harry styles',
    'justin bieber', 'selena gomez', 'adele', 'bruno mars', 'lady gaga',
    'miley cyrus', 'sabrina carpenter', 'doja cat', 'sza', 'lana del rey',
    'imagine dragons', 'maroon 5', 'one direction', 'zayn', 'harry',
    'shawn mendes', 'camila cabello', 'charlie puth', 'sia', 'pink',
    'britney spears', 'madonna', 'michael jackson', 'queen', 'nirvana',
    'metallica', 'linkin park', 'david guetta', 'calvin harris',
    'martin garrix', 'kygo', 'avicii', 'alan walker', 'marshmello',
    'dj snake', 'skrillex', 'zedd', 'tiesto', 'hardwell',
    'alejandro sanz', 'pablo alboran', 'morat',
  };

  /// Minúsculas, sin acentos y sin sufijos de YouTube ("- Topic", "VEVO").
  static String normalize(String value) {
    var out = value.toLowerCase().trim();
    out = out.replaceAll(RegExp(r'\s*-\s*topic$'), '');
    out = out.replaceAll(RegExp(r'vevo$'), '');
    out = out.replaceAll('&', 'and');
    const accents = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    accents.forEach((k, v) => out = out.replaceAll(k, v));
    out = out.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// ¿Es un artista de primer nivel (o un nombre que coincide exactamente)?
  static bool isVerified(String artist) {
    final name = normalize(artist);
    if (name.isEmpty) return false;
    if (_names.contains(name)) return true;
    // "Bad Bunny", "Bad Bunny Oficial" o "Bad Bunny Music" también cuentan.
    for (final known in _names) {
      if (name == known) return true;
      if (name.startsWith('$known ') &&
          (name.endsWith(' oficial') ||
              name.endsWith(' official') ||
              name.endsWith(' music') ||
              name.endsWith(' vevo'))) {
        return true;
      }
    }
    return false;
  }
}
