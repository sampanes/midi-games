import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../widgets/game_page.dart';
import 'song.dart';
import 'song_files.dart';

class SongImportPage extends StatefulWidget {
  const SongImportPage({super.key, required this.guide});

  final Widget Function(Song song) guide;

  @override
  State<SongImportPage> createState() => _SongImportPageState();
}

class _SongImportPageState extends State<SongImportPage> {
  List<Song> _songs = const [];
  bool _canUndo = false;
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_run((_) async => null));
  }

  // Use one in-flight action so an undo can't race the file chooser.
  Future<void> _run(
    Future<String?> Function(AppServices services) operation,
  ) async {
    if (_busy) return;
    final services = AppServices.of(context);
    setState(() => _busy = true);
    try {
      final status = await operation(services);
      final songs = await services.songLibrary.importedSongs();
      final canUndo = await services.songLibrary.canUndo();
      if (!mounted) return;
      setState(() {
        _songs = songs..sort((a, b) => a.title.compareTo(b.title));
        _canUndo = canUndo;
        _status = status ?? _status;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _status = error.message);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _status = error.message ?? 'Could not open the file.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Could not read or save the song library.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() {
    final bundle = DefaultAssetBundle.of(context);
    return _run((services) async {
      final pack = await SongFiles.pickPack();
      if (pack == null) return null;
      final count = await services.songLibrary.importPack(pack, bundle);
      return switch (count) {
        0 => 'You already have these versions.',
        1 => '1 song imported.',
        _ => '$count songs imported.',
      };
    });
  }

  Future<void> _undo() => _run((services) async {
    return await services.songLibrary.undo()
        ? 'Previous versions restored.'
        : null;
  });

  @override
  Widget build(BuildContext context) {
    return GamePage(
      hideDisconnectedKeyboard: true,
      title: 'Song imports',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import song pack'),
                onPressed: _busy ? null : _import,
              ),
              if (_canUndo)
                OutlinedButton.icon(
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('Undo last import'),
                  onPressed: _busy ? null : _undo,
                ),
            ],
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(liveRegion: true, child: Text(_status!)),
            ),
          if (!_busy && _songs.isEmpty && _status == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Choose a .keygames.json file exported from the Song Editor.',
              ),
            ),
          for (final song in _songs)
            ListTile(
              title: Text(song.title),
              subtitle: Text(song.group),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => widget.guide(song)),
              ),
            ),
        ],
      ),
    );
  }
}
