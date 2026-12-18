import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app/settings.dart';
import 'cleanup_mark.dart';

String cleanupText(List<CleanupMark> marks) => marks.isEmpty
    ? 'No songs marked for cleanup.'
    : 'Songs marked for cleanup:\n${marks.map((m) => '- ${m.title} (${m.group})').join('\n')}';

// Preferences are authoritative. The mirror is for a local user/assistant to
// read without opening app-private preferences, and is refreshed at startup.
class CleanupMirror {
  CleanupMirror({required this.settings, required this.directory});
  final Settings settings;
  final Future<Directory> Function() directory;
  final ValueNotifier<String?> error = ValueNotifier(null);
  Future<void> _pending = Future.value();
  bool _started = false;
  bool _disposed = false;

  void start() {
    if (_started) return;
    _started = true;
    settings.cleanupMarks.addListener(_changed);
    _changed();
  }

  void _changed() {
    final snapshot = settings.cleanupMarks.value.toList();
    _pending = _pending.then((_) async {
      try {
        final dir = await directory();
        await dir.create(recursive: true);
        final file = File('${dir.path}/cleanup-list.json');
        final staged = File('${dir.path}/cleanup-list.json.next');
        await staged.writeAsString(jsonEncode({
          'version': 1,
          'updatedUtc': DateTime.now().toUtc().toIso8601String(),
          'songs': [for (final mark in snapshot) mark.toJson()],
        }), flush: true);
        await staged.rename(file.path);
        if (!_disposed) error.value = null;
      } catch (_) {
        if (!_disposed) error.value = 'Could not update the cleanup file. You can still copy the list.';
      }
    });
  }

  Future<void> get pending => _pending;

  void dispose() {
    if (_started) settings.cleanupMarks.removeListener(_changed);
    _disposed = true;
    error.dispose();
  }
}
