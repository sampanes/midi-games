// Grown-up controls in the song lists (song search, cleanup flags) show only
// while Parent tools is on in Settings, so a child's lists stay simple and
// there is nothing to mark or type into by accident.

import 'package:flutter/widgets.dart';

import '../app/services.dart';

class ParentToolsOnly extends StatelessWidget {
  const ParentToolsOnly({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: AppServices.of(context).settings.parentTools,
        builder: (context, on, child) => on ? child! : const SizedBox.shrink(),
        child: child,
      );
}
