// A menu screen of big tiles, each wearing a note letter (C D E F G A B):
// tap it or press that note on the keyboard. Used for the home menu, the
// game lists inside a category, the difficulty pickers and Settings.
//
// Tiles are cards, not billboards: a tile is never wider than a hand-sized
// card scaled to the screen (uiScale), nor much taller than it is wide, and
// everything drawn on it (badge, icon, title) scales with the tile. So one
// game on a TV is one big card in the middle, not a wall of gradient with a
// small icon lost in it.

import 'dart:math';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import 'game_page.dart';
import 'key_badge.dart';
import 'keyboard_status.dart' show narrowHeaderWidth;

// The white-key letters C D E F G A B as pitch classes.
const menuLetters = [0, 2, 4, 5, 7, 9, 11];

// The tile's design size: its contents are drawn for a 300 x 300 tile and
// scaled from there. A tile is never wider than this times uiScale.
const _tileDesign = 300.0;

class MenuItem {
  const MenuItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onPick,
    this.badge,
    this.letter,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  // A gold pill in the tile's top right corner: a best score.
  final String? badge;

  // Two colors, top-left to bottom-right.
  final List<Color> colors;
  final void Function(BuildContext context) onPick;

  // A header button's own letter (a pitch class) instead of the next white
  // one: a black key, for a button small children should not land on.
  final int? letter;
}

class MenuPage extends StatelessWidget {
  const MenuPage({
    super.key,
    required this.title,
    required this.items,
    this.actions = const [],
    this.footer,
    this.hideDisconnectedKeyboard = false,
  });

  final String title;
  final List<MenuItem> items;

  // Small buttons in the header instead of tiles (Settings on the home
  // menu). They take the letters after the tiles.
  final List<MenuItem> actions;

  // A line under the tiles. By default the home menu says how to pick and
  // the other menus say nothing.
  final String? footer;
  final bool hideDisconnectedKeyboard;

  // The letter of each header button: its own, or the next white one after
  // the tiles and the buttons before it.
  static List<int> actionLetters(List<MenuItem> items, List<MenuItem> actions) {
    var next = items.length;
    return [for (final action in actions) action.letter ?? menuLetters[next++]];
  }

  @override
  Widget build(BuildContext context) {
    assert(items.length + actions.where((action) => action.letter == null).length <=
        menuLetters.length);
    final scale = uiScale(context);
    final letters = actionLetters(items, actions);
    final hint = footer ??
        (hasPageBelow(context) ? null : 'Press a letter on the keyboard to pick.');
    return GamePage(
      hideDisconnectedKeyboard: hideDisconnectedKeyboard,
      headerPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      header: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
          ),
        ),
        for (var i = 0; i < actions.length; i++)
          _HeaderAction(item: actions[i], pc: letters[i]),
      ],
      navigationLabels: {
        for (var i = 0; i < items.length; i++) menuLetters[i]: items[i].title,
        for (var i = 0; i < actions.length; i++) letters[i]: actions[i].title,
      },
      picks: {
        for (var i = 0; i < items.length; i++) menuLetters[i]: () => items[i].onPick(context),
        for (var i = 0; i < actions.length; i++) letters[i]: () => actions[i].onPick(context),
      },
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8) * scale,
        child: _Grid(items: items),
      ),
      footer: [
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12) * scale,
            child: Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15 * scale, color: Colors.white60),
            ),
          ),
      ],
    );
  }
}

// Rows of equal tiles, centered. One row of up to five when wide; six or
// seven go in two rows when that makes the tiles clearly bigger (a TV) and
// stay in one row when it does not (a phone on its side). On a tall screen,
// two columns once there are four or more tiles.
class _Grid extends StatelessWidget {
  const _Grid({required this.items});

  final List<MenuItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = uiScale(context);
        final count = items.length;
        final wide = constraints.maxWidth > constraints.maxHeight;
        final gap = 12 * scale;
        // The tile [columns] across gives: as wide as its cell up to a
        // hand-sized card, and never much taller, or wider, than a square.
        Size tile(int columns) {
          final rows = (count / columns).ceil();
          final cellWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
          final cellHeight = (constraints.maxHeight - gap * (rows - 1)) / rows;
          final width = min(cellWidth, _tileDesign * scale);
          final height = min(cellHeight, width * 1.25);
          return Size(min(width, height * 1.25), height);
        }

        var columns = wide ? min(count, 5) : (count >= 4 ? 2 : 1);
        if (wide && count > 5) {
          final half = (count / 2).ceil();
          columns = tile(half).shortestSide > tile(count).shortestSide * 1.15 ? half : count;
        }
        final rows = (count / columns).ceil();
        final width = tile(columns).width;
        final height = tile(columns).height;
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < rows; r++)
                Padding(
                  padding: EdgeInsets.only(top: r == 0 ? 0 : gap),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < columns; c++)
                        if (r * columns + c < count)
                          Padding(
                            padding: EdgeInsets.only(left: c == 0 ? 0 : gap),
                            child: SizedBox(
                              width: width,
                              height: height,
                              child: _MenuTile(
                                item: items[r * columns + c],
                                pc: menuLetters[r * columns + c],
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, required this.pc});

  final MenuItem item;
  final int pc;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Everything on the tile is drawn for a 300 x 300 tile and scaled.
        final k = (min(constraints.maxWidth, constraints.maxHeight) / _tileDesign).clamp(0.5, 4.0);
        final radius = BorderRadius.circular(28 * k.clamp(0.7, 1.5));
        return Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: NavigationSelection.isSelected(context, pc)
                ? Border.all(color: Colors.white, width: 4 * k)
                : null,
          ),
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 16 * k, offset: Offset(0, 6 * k)),
            ],
          ),
          child: Material(
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [for (final c in item.colors) c.withValues(alpha: 0.9)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: InkWell(
                onTap: () => item.onPick(context),
                focusColor: Colors.white24,
                hoverColor: Colors.white10,
                child: Stack(
                  children: [
                    Positioned(top: 12 * k, left: 12 * k, child: KeyBadge(pc: pc, size: 52 * k)),
                    if (item.badge != null)
                      Positioned(
                        top: 20 * k,
                        right: 14 * k,
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 12 * k, vertical: 4 * k),
                          decoration: BoxDecoration(
                            color: AppColors.starGold,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.emoji_events_rounded, size: 22 * k, color: AppColors.ink),
                              SizedBox(width: 4 * k),
                              Text(
                                item.badge!,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontSize: 20 * k,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Below the badge; shrinks as a block on a short tile.
                    Padding(
                      padding: EdgeInsets.fromLTRB(16 * k, 68 * k, 16 * k, 14 * k),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: constraints.maxWidth - 32 * k,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(item.icon, size: 96 * k, color: Colors.white),
                                SizedBox(height: 8 * k),
                                // A long name shrinks to fit rather than cutting off.
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    item.title,
                                    maxLines: 1,
                                    style: TextStyle(fontSize: 40 * k, fontWeight: FontWeight.w900, height: 1.1),
                                  ),
                                ),
                                SizedBox(height: 4 * k),
                                Text(
                                  item.subtitle,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: max(12, 18 * k), color: Colors.white70, height: 1.25),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// A header button: the letter badge, the icon and the name in a pill (badge
// and icon only on a narrow phone).
class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.item, required this.pc});

  final MenuItem item;
  final int pc;

  @override
  Widget build(BuildContext context) {
    final scale = uiScale(context);
    final narrow = MediaQuery.sizeOf(context).width < narrowHeaderWidth;
    return Padding(
      padding: EdgeInsets.only(left: 8 * scale),
      child: Material(
        color: Colors.white10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: NavigationSelection.isSelected(context, pc)
              ? BorderSide(color: Colors.white, width: 3 * scale)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: () => item.onPick(context),
          borderRadius: BorderRadius.circular(999),
          focusColor: Colors.white24,
          hoverColor: Colors.white10,
          child: Padding(
            padding: EdgeInsets.fromLTRB(8 * scale, 8 * scale, (narrow ? 12 : 18) * scale, 8 * scale),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeyBadge(pc: pc, size: 32 * scale),
                SizedBox(width: 8 * scale),
                Icon(item.icon, color: Colors.white70),
                if (!narrow) ...[
                  SizedBox(width: 6 * scale),
                  Text(item.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
