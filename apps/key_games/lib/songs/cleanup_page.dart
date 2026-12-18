import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../widgets/game_page.dart';
import '../widgets/parent_tools.dart';
import 'cleanup_mark.dart';
import 'cleanup_mirror.dart';
import 'song.dart';

Future<void> toggleSongCleanup(BuildContext context, Song song) async {
  try {
    await AppServices.of(context).settings.toggleCleanup(song);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save cleanup mark.')));
    }
  }
}

class CleanupButton extends StatelessWidget {
  const CleanupButton({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    return ParentToolsOnly(child: ValueListenableBuilder<List<CleanupMark>>(
      valueListenable: settings.cleanupMarks,
      builder: (context, _, _) {
        final marked = settings.needsCleanup(song);
        return IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          padding: EdgeInsets.zero,
          tooltip: marked ? 'Unmark ${song.title} for cleanup' : 'Mark ${song.title} for cleanup',
          onPressed: () => unawaited(toggleSongCleanup(context, song)),
          icon: Icon(marked ? Icons.flag_rounded : Icons.outlined_flag_rounded,
              color: marked ? AppColors.starGold : Colors.white70),
        );
      },
    ));
  }
}

class CleanupListButton extends StatelessWidget {
  const CleanupListButton({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = AppServices.of(context).settings;
    return ParentToolsOnly(child: ValueListenableBuilder<List<CleanupMark>>(
      valueListenable: settings.cleanupMarks,
      builder: (context, marks, _) => TextButton.icon(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CleanupListPage())),
        icon: const Icon(Icons.outlined_flag_rounded),
        label: Text('Cleanup (${marks.length})'),
      ),
    ));
  }
}

class CleanupListPage extends StatelessWidget {
  const CleanupListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    return GamePage(
      title: 'Songs to clean up',
      hideDisconnectedKeyboard: true,
      body: ValueListenableBuilder<List<CleanupMark>>(
        valueListenable: services.settings.cleanupMarks,
        builder: (context, marks, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Flag songs you want to fix or replace. This list is saved on this device.'),
            if (marks.isEmpty) const Padding(
              padding: EdgeInsets.symmetric(vertical: 20), child: Text('No songs marked yet.')),
            for (final mark in marks)
              ListTile(
                title: Text(mark.title),
                subtitle: Text(mark.group),
                trailing: IconButton(
                  tooltip: 'Remove ${mark.title} from cleanup list',
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    try { await services.settings.removeCleanup(mark); }
                    catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Could not save cleanup list.')));
                      }
                    }
                  },
                ),
              ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: cleanupText(marks)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Cleanup list copied.')));
                }
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy list'),
            ),
            if (services.cleanupMirror case final mirror?)
              ValueListenableBuilder<String?>(
                valueListenable: mirror.error,
                builder: (_, error, _) => error == null ? const SizedBox.shrink() : Text(error),
              ),
          ],
        ),
      ),
    );
  }
}
