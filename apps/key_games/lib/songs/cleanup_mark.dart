import 'dart:convert';

import 'song.dart';
import 'song_ref.dart';

class CleanupMark {
  const CleanupMark({this.id, required this.title, required this.group});
  factory CleanupMark.fromJson(Map<String, dynamic> json) {
    final title = json['title'];
    final group = json['group'];
    final id = json['id'];
    if (title is! String || title.trim().isEmpty || group is! String ||
        (id != null && id is! String)) {
      throw const FormatException('Invalid cleanup mark.');
    }
    return CleanupMark(id: id as String?, title: title, group: group);
  }
  static CleanupMark? decode(String text) {
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? CleanupMark.fromJson(value) : null;
    } on FormatException {
      return null;
    }
  }
  factory CleanupMark.forSong(Song song) =>
      CleanupMark(id: song.id, title: song.title, group: song.group);
  final String? id;
  final String title;
  final String group;

  bool matches(Song song) =>
      (id != null && SongRef.id(id!).matches(song)) || SongRef.title(title).matches(song);
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'group': group};
}
