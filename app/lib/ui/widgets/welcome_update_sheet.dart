import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/update_service.dart';

Future<bool> showWelcomeUpdate(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _WelcomeUpdateSheet(),
  );
  return result ?? false;
}

class _WelcomeUpdateSheet extends StatefulWidget {
  const _WelcomeUpdateSheet();

  @override
  State<_WelcomeUpdateSheet> createState() => _WelcomeUpdateSheetState();
}

class _WelcomeUpdateSheetState extends State<_WelcomeUpdateSheet> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final version = context.read<UpdateService>().currentVersion;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + bottom),
      decoration: BoxDecoration(
        color: const Color(0xFF151518),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: _step == 0
            ? _Step(
                key: const ValueKey('welcome'),
                icon: Icons.celebration_rounded,
                accent: XC.accent,
                eyebrow: 'ACTUALIZACIÓN LISTA',
                title: 'Bienvenido a XSOUND ${version.isEmpty ? '' : version}'.trim(),
                text:
                    'La app se actualizó correctamente. Tenemos algo nuevo para ti.',
                primary: 'Ver novedad',
                onPrimary: () => setState(() => _step = 1),
                secondary: 'Ahora no',
                onSecondary: () => Navigator.pop(context, false),
              )
            : _Step(
                key: const ValueKey('travel'),
                icon: Icons.luggage_rounded,
                accent: const Color(0xFF7DD3FC),
                eyebrow: 'NUEVA FUNCIÓN',
                title: 'Prueba Modo Viaje',
                text:
                    'Modo Viaje crea una playlist anclada con música para escuchar sin conexión. '
                    'Elige al menos 4 artistas favoritos y XSOUND llena la lista con tus canciones más escuchadas '
                    'y recomendaciones locales según lo que ya escuchas. También puedes agregar canciones tú mismo.\n\n'
                    'Actívalo desde Ajustes > Modo Viaje.',
                primary: 'Configurar ahora',
                onPrimary: () => Navigator.pop(context, true),
                secondary: 'Luego',
                onSecondary: () => Navigator.pop(context, false),
              ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    super.key,
    required this.icon,
    required this.accent,
    required this.eyebrow,
    required this.title,
    required this.text,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
  });

  final IconData icon;
  final Color accent;
  final String eyebrow;
  final String title;
  final String text;
  final String primary;
  final VoidCallback onPrimary;
  final String secondary;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, color: accent, size: 30),
        ),
        const SizedBox(height: 16),
        Text(
          eyebrow,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: accent,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          text,
          style: const TextStyle(fontSize: 13.5, height: 1.55, color: XC.textSoft),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(primary, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: onSecondary,
            style: TextButton.styleFrom(foregroundColor: XC.textDim),
            child: Text(secondary),
          ),
        ),
      ],
    );
  }
}
