import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/instruments.dart';

/// The playback controls along the bottom of a page.
class PlayerBar extends StatelessWidget {
  const PlayerBar({
    super.key,
    required this.progress,
    required this.playing,
    required this.onPlay,
    required this.onPause,
    required this.speed,
    required this.onSpeed,
    required this.onSpeedChosen,
    required this.program,
    required this.onProgram,
    required this.natural,
    required this.onNatural,
    this.top,
  });

  /// Up to 1, or null before starting.
  final ValueListenable<double?> progress;
  final bool playing;

  /// Null when there's nothing to play.
  final VoidCallback? onPlay;
  final VoidCallback onPause;
  final double speed;
  final ValueChanged<double> onSpeed;
  final VoidCallback onSpeedChosen;
  final int program;
  final ValueChanged<int> onProgram;

  /// Whether to play as a person might, and not exactly as written.
  final bool natural;
  final ValueChanged<bool> onNatural;

  /// More controls, above the others.
  final Widget? top;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder(
            valueListenable: progress,
            builder: (_, value, _) => LinearProgressIndicator(value: (value ?? 0).clamp(0, 1), minHeight: 3),
          ),
          ?top,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                IconButton.filled(
                  tooltip: playing ? 'Pause' : 'Play',
                  iconSize: 32,
                  onPressed: playing ? onPause : onPlay,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
                Expanded(
                  child: Slider(
                    min: 0.5,
                    max: 2,
                    divisions: 15,
                    value: speed,
                    label: 'Speed ${(speed * 100).round()}%',
                    semanticFormatterCallback: (value) => 'Speed ${(value * 100).round()}%',
                    onChanged: onSpeed,
                    onChangeEnd: (_) => onSpeedChosen(),
                  ),
                ),
                SizedBox(width: 48, child: Text('${(speed * 100).round()}%')),
                PopupMenuButton<int>(
                  tooltip: 'Instrument',
                  initialValue: program,
                  onSelected: onProgram,
                  itemBuilder: (_) => [
                    for (final MapEntry(:key, :value) in instruments.entries)
                      PopupMenuItem(value: key, child: Text(value)),
                    const PopupMenuDivider(),
                    CheckedPopupMenuItem(
                      checked: natural,
                      onTap: () => onNatural(!natural),
                      child: const Text('Natural playing'),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [Text(instruments[program] ?? ''), const Icon(Icons.arrow_drop_up)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
