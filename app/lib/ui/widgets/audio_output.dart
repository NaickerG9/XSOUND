import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import 'common.dart';

/// Hoja para elegir por dónde sale la música.
Future<void> showAudioOutputSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: XC.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _AudioOutputSheet(),
  );
}

class AudioOutputButton extends StatelessWidget {
  const AudioOutputButton({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    final speaker = context.select<LibraryStore, bool>(
      (library) => library.audioRoute == 'speaker',
    );
    return IconAction(
      icon: speaker ? Icons.volume_up_rounded : Icons.headphones_rounded,
      tooltip: 'Salida de audio',
      size: size,
      color: Colors.white,
      onPressed: () => showAudioOutputSheet(context),
    );
  }
}

class _AudioOutputSheet extends StatelessWidget {
  const _AudioOutputSheet();

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final player = context.read<PlayerService>();
    final route = library.audioRoute;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'Salida de audio',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Elige por dónde quieres escuchar la música.',
              style: TextStyle(fontSize: 12.5, color: XC.textDim),
            ),
            const SizedBox(height: 18),
            _RouteTile(
              icon: Icons.headphones_rounded,
              title: 'Automático',
              subtitle:
                  'Auriculares, Bluetooth o el altavoz que elija el sistema',
              selected: route != 'speaker',
              onTap: () async {
                await player.setAudioRoute('auto');
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 10),
            _RouteTile(
              icon: Icons.volume_up_rounded,
              title: 'Altavoz del teléfono',
              subtitle:
                  'Fuerza la salida por el altavoz aunque haya auriculares',
              selected: route == 'speaker',
              onTap: () async {
                await player.setAudioRoute('speaker');
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 14),
            const Text(
              'Si conectas unos auriculares con la opción automática, el audio '
              'pasa a ellos al instante.',
              style: TextStyle(fontSize: 11, height: 1.5, color: XC.textDim),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteTile extends StatelessWidget {
  const _RouteTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? XC.accent.withValues(alpha: 0.1)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? XC.accent.withValues(alpha: 0.45)
                : Colors.white.withValues(alpha: 0.07),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: selected
                    ? XC.accent.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 21,
                color: selected ? XC.accent : XC.textSoft,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: XC.textDim,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded, size: 20, color: XC.accent),
          ],
        ),
      ),
    );
  }
}
