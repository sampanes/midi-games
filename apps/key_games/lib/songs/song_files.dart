import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'song_pack.dart';

class SongFiles {
  static const _channel = MethodChannel('key_games/song_files');

  static Future<Directory> libraryDirectory() async {
    final path = await _channel.invokeMethod<String>('libraryDirectory');
    if (path == null || path.isEmpty) {
      throw const FileSystemException('Song library storage is unavailable.');
    }
    return Directory(path);
  }

  // On Android this is readable through wireless ADB; on Windows it stays
  // beside the local song library. The main settings remain in preferences.
  static Future<Directory> cleanupDirectory() async {
    if (!Platform.isAndroid) return libraryDirectory();
    final path = await _channel.invokeMethod<String>('cleanupDirectory');
    if (path == null || path.isEmpty) {
      throw const FileSystemException('Cleanup export storage is unavailable.');
    }
    return Directory(path);
  }

  static Future<SongPack?> pickPack() async {
    final selection = await _channel.invokeMethod<Object>(
      'pickSongPack',
      maxSongPackBytes,
    );
    if (selection == null) return null;
    final Uint8List bytes;
    if (selection is String) {
      final file = await File(selection).open();
      try {
        bytes = await file.read(maxSongPackBytes + 1);
      } finally {
        await file.close();
      }
    } else if (selection is Uint8List) {
      bytes = selection;
    } else {
      throw const FormatException('Could not read that song pack.');
    }
    if (bytes.length > maxSongPackBytes) {
      throw const FormatException('This song pack is too large.');
    }
    return SongPack.decode(utf8.decode(bytes));
  }
}
