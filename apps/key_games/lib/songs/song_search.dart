import 'song.dart';

// Keep this independent of plugins so it also works offline on a phone.
String _normalize(String input) {
  const accents = {
    '\u00e1':'a','\u00e0':'a','\u00e2':'a','\u00e4':'a','\u00e3':'a','\u00e5':'a','\u00e6':'ae',
    '\u00e9':'e','\u00e8':'e','\u00ea':'e','\u00eb':'e','\u00ed':'i','\u00ec':'i','\u00ee':'i','\u00ef':'i',
    '\u00f3':'o','\u00f2':'o','\u00f4':'o','\u00f6':'o','\u00f5':'o','\u00f8':'o','\u0153':'oe',
    '\u00fa':'u','\u00f9':'u','\u00fb':'u','\u00fc':'u','\u00f1':'n','\u00e7':'c','\u00df':'ss',
  };
  final text = input.toLowerCase().split('').map((c) => accents[c] ?? c).join();
  return text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');
}

int _distance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final next = <int>[i + 1];
    for (var j = 0; j < b.length; j++) {
      final replace = previous[j] + (a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1);
      final insert = next[j] + 1;
      final delete = previous[j + 1] + 1;
      var best = replace < insert ? replace : insert;
      if (delete < best) best = delete;
      next.add(best);
    }
    previous = next;
  }
  return previous.last;
}

String _squeeze(String value) => value.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);

// Null is no match; lower ranks sort before weaker spelling matches.
int? songSearchRank(Song song, String query) {
  final q = _normalize(query);
  if (q.isEmpty) return 0;
  if (q.length > 120) return null;
  final compact = q.replaceAll(' ', '');
  final fields = [song.title, ...song.previousTitles, ...song.searchTerms, song.group]
      .map(_normalize).where((s) => s.isNotEmpty).toList();
  for (var i = 0; i < fields.length; i++) {
    if (fields[i].replaceAll(' ', '') == compact) return i == 0 ? 0 : 1;
  }
  for (var i = 0; i < fields.length; i++) {
    if (fields[i].replaceAll(' ', '').contains(compact)) return i == 0 ? 2 : 3;
  }
  final words = fields.expand((field) => field.split(' ')).toList();
  bool wordMatches(String part, String word) {
    if (word.startsWith(part)) return true;
    if (part.length < 3) return false;
    final limit = part.length >= 7 ? 2 : 1;
    if ((part.length - word.length).abs() <= limit && _distance(part, word) <= limit) return true;
    final a = _squeeze(part), b = _squeeze(word);
    if (a.length < 3 || b.length < 3) return false;
    return (a.length - b.length).abs() <= limit && _distance(a, b) <= limit;
  }
  if (q.split(' ').every((part) => words.any((word) => wordMatches(part, word)))) return 4;
  if (compact.length < 4) return null;
  final allowance = compact.length >= 7 ? 2 : 1;
  for (final candidate in [...words, ...fields.map((s) => s.replaceAll(' ', ''))]) {
    if ((candidate.length - compact.length).abs() <= allowance &&
        _distance(compact, candidate) <= allowance) {
      return 5;
    }
  }
  return null;
}

List<Song> searchSongs(Iterable<Song> songs, String query) {
  final matches = <({Song song, int rank})>[];
  for (final song in songs) {
    final rank = songSearchRank(song, query);
    if (rank != null) {
      matches.add((song: song, rank: rank));
    }
  }
  matches.sort((a, b) {
    final order = a.rank.compareTo(b.rank);
    return order != 0 ? order : a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase());
  });
  return [for (final result in matches) result.song];
}
