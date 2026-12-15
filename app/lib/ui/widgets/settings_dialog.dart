import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../../core/app_icons.dart';
import '../../core/device_tweaks.dart';
import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../../services/update_service.dart';
import 'audio_output.dart';
import 'common.dart';
import 'backup_sheet.dart';
import 'travel_mode_sheet.dart';
import 'jukebox_sheet.dart';
import 'update_sheet.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (_) => const SettingsDialog(),
    );
  }

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  List<double> _gains = const [];

  bool get _eqSupported => !Platform.isAndroid ? false : true;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final player = context.read<PlayerService>();

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 720),
        child: Container(
          decoration: BoxDecoration(
            color: XC.bgSoft,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black87,
                blurRadius: 40,
                offset: Offset(0, 20),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 12, 8),
                child: Row(
                  children: [
                    const BrandBadge(size: 34),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: XC.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: XC.accent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        'BETA',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: XC.accent,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded),
                      color: XC.textSoft,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CoinBanner(coins: library.coins),
                      const SizedBox(height: 22),
                      const _SectionLabel('APARIENCIA'),
                      const SizedBox(height: 10),
                      _IconPicker(
                        selected: library.iconVariant,
                        onPick: (variant) async {
                          await DeviceTweaks.setAppIcon(variant.id);
                          library.setIconVariant(variant.id);
                          if (!context.mounted) return;
                          showToast(
                            context,
                            'Icono "${variant.label}" activado. El lanzador puede tardar unos segundos.',
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _SettingSwitch(
                        title: 'Modo negro mate',
                        subtitle: 'Quita el blur de las portadas. Negro sólido y el color del icono que elegiste.',
                        value: library.matteMode,
                        onChanged: library.setMatteMode,
                      ),
                      const SizedBox(height: 22),
                      const _SectionLabel('TRASPASO'),
                      const SizedBox(height: 6),
                      _BackupTile(
                        icon: Icons.backup_rounded,
                        title: 'Exportar / importar respaldo',
                        subtitle: 'Guarda tus playlists en un JSON y llévalas a otro teléfono.',
                        onTap: () => BackupSheet.show(context),
                      ),
                      const SizedBox(height: 22),
                      const _SectionLabel('MODO VIAJE'),
                      const SizedBox(height: 6),
                      _BackupTile(
                        icon: Icons.luggage_rounded,
                        title: 'Modo Viaje',
                        subtitle: library.travelModeEnabled
                            ? 'Activo · ${library.travelPlaylist?.count ?? 0} canciones listas para viajar sin conexión.'
                            : 'Crea una playlist anclada con tus artistas favoritos para escuchar sin conexión.',
                        onTap: () => showTravelModeSheet(context),
                      ),
                      const SizedBox(height: 22),
                      const _SectionLabel('SESIÓN EN VIVO'),
                      const SizedBox(height: 6),
                      _BackupTile(
                        icon: Icons.qr_code_2_rounded,
                        title: 'Jukebox por QR',
                        subtitle: 'Tus amigos escanean un QR y agregan canciones a tu cola en tiempo real (misma Wi-Fi/hotspot).',
                        onTap: () => showJukeboxSheet(context),
                      ),
                      const SizedBox(height: 22),
                      const _SectionLabel('AUDIO'),
                      const SizedBox(height: 6),
                      _AudioRouteTile(
                        route: library.audioRoute,
                        onTap: () => showAudioOutputSheet(context),
                      ),
                      const SizedBox(height: 8),
                      _SettingSwitch(
                        title: 'Memoria de escucha',
                        subtitle: 'La última canción sigue donde la dejaste, incluso al cerrar la app. Inicio te la muestra para continuar.',
                        value: library.resumeEnabled,
                        onChanged: library.setResumeEnabled,
                      ),
                      const SizedBox(height: 8),
                      _SettingSwitch(
                        title: 'Crossfade',
                        subtitle: 'Las canciones se solapan: baja la que termina mientras sube la siguiente.',
                        value: library.crossfade,
                        onChanged: library.setCrossfade,
                      ),
                      if (library.crossfade)
                        _CrossfadeSlider(
                          seconds: library.crossfadeSeconds,
                          onChanged: library.setCrossfadeSeconds,
                        ),
                      const SizedBox(height: 8),
                      _SettingSwitch(
                        title: 'Audio espacial',
                        subtitle: 'Graves y sonoridad reforzados con los efectos de Android. Ya está incluido en la app: no descargas nada.',
                        value: library.spatialAudio,
                        onChanged: (v) => player.setSpatialAudio(v),
                      ),
                      const SizedBox(height: 6),
                      _Equalizer(
                        supported: _eqSupported,
                        enabled: library.eqEnabled,
                        gains: _gains.isEmpty ? library.eqGains : _gains,
                        onToggle: (v) => player.setEqEnabled(v),
                        onGain: (i, v) {
                          setState(() {
                            final gains = List<double>.of(
                              _gains.isEmpty ? library.eqGains : _gains,
                            );
                            while (gains.length <= i) {
                              gains.add(0);
                            }
                            gains[i] = v;
                            _gains = gains;
                          });
                          player.setEqGain(i, v);
                        },
                        onPreset: (gains) {
                          setState(() => _gains = gains);
                          player.setEqPreset(gains);
                        },
                        loadBands: player.equalizerParameters,
                      ),
                      const Divider(height: 34),
                      const _SectionLabel('DESCARGA'),
                      const SizedBox(height: 6),
                      _SettingSwitch(
                        title: 'Descargar al dar Me gusta',
                        subtitle: 'La canción queda guardada y se puede escuchar sin internet.',
                        value: library.autoDownloadOnLike,
                        onChanged: library.setAutoDownload,
                      ),
                      _SettingSwitch(
                        title: 'Ahorro de datos',
                        subtitle: 'Con datos móviles usa audio de menor calidad. En Wi-Fi y en descargas no cambia nada.',
                        value: library.dataSaver,
                        onChanged: library.setDataSaver,
                      ),
                      _SettingSwitch(
                        title: 'Radio automática',
                        subtitle: 'Al acabar una canción sigue con música parecida a tus gustos.',
                        value: library.autoplayRadio,
                        onChanged: library.setAutoplayRadio,
                      ),
                      _SettingSwitch(
                        title: 'Modo sin conexión',
                        subtitle: 'Muestra solo la música descargada.',
                        value: library.offlineMode,
                        onChanged: library.setOfflineMode,
                      ),
                      const SizedBox(height: 10),
                      _StorageRow(library: library),
                      if (Platform.isAndroid) ...[
                        const Divider(height: 34),
                        const _SectionLabel('ACTUALIZACIONES'),
                        const SizedBox(height: 6),
                        const _UpdateRow(),
                      ],
                      const Divider(height: 34),
                      const _SectionLabel('ACERCA DE'),
                      const SizedBox(height: 8),
                      const _AboutText(),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: const Text(
                            'Listo',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Monedero de XSOUND. De momento solo muestra el saldo local; más adelante
/// servirá para desbloquear cosas sin cuentas ni nube.
class _CoinBanner extends StatelessWidget {
  const _CoinBanner({required this.coins});

  final int coins;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2410), Color(0xFF141109)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFFFD76A).withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          const _Coin(size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Monedas XSOUND',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFFE8A8),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  coins == 0
                      ? 'Tu saldo empieza en 0. Muy pronto servirán para desbloquear cosas.'
                      : 'Tu saldo se guarda en este teléfono, sin cuentas ni nube.',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: XC.textDim,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$coins',
                style: const TextStyle(
                  fontSize: 26,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFFE8A8),
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                coins == 1 ? 'moneda' : 'monedas',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: XC.textDim,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Moneda dorada con la X de XSOUND en el centro.
class _Coin extends StatelessWidget {
  const _Coin({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.35, -0.4),
          radius: 0.9,
          colors: [Color(0xFFFFF1B8), Color(0xFFF5B92E), Color(0xFF9A6508)],
          stops: [0, 0.62, 1],
        ),
        border: Border.all(color: const Color(0xFFFFF3C4), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF5B92E).withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: size * 0.64,
          height: size * 0.64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.13),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.34),
              width: 0.9,
            ),
          ),
          child: Center(child: BrandBadge(size: size * 0.36)),
        ),
      ),
    );
  }
}

class _IconPicker extends StatelessWidget {
  const _IconPicker({required this.selected, required this.onPick});

  final String selected;
  final ValueChanged<AppIconVariant> onPick;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final variant in kAppIcons)
          GestureDetector(
            onTap: () => onPick(variant),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 56,
                  height: 56,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: selected == variant.id
                          ? variant.accent
                          : Colors.white.withValues(alpha: 0.08),
                      width: selected == variant.id ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.asset(variant.asset, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  variant.label,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: selected == variant.id
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: selected == variant.id ? Colors.white : XC.textDim,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BackupTile extends StatelessWidget {
  const _BackupTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: XC.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: XC.textDim,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: XC.textDim,
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioRouteTile extends StatelessWidget {
  const _AudioRouteTile({required this.route, required this.onTap});

  final String route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final speaker = route == 'speaker';
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            Icon(
              speaker ? Icons.volume_up_rounded : Icons.headphones_rounded,
              size: 20,
              color: XC.accent,
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Salida de audio',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              speaker ? 'Altavoz' : 'Automática',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: XC.textDim,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: XC.textDim,
            ),
          ],
        ),
      ),
    );
  }
}

class _Equalizer extends StatefulWidget {
  const _Equalizer({
    required this.supported,
    required this.enabled,
    required this.gains,
    required this.onToggle,
    required this.onGain,
    required this.onPreset,
    required this.loadBands,
  });

  final bool supported;
  final bool enabled;
  final List<double> gains;
  final ValueChanged<bool> onToggle;
  final void Function(int index, double gain) onGain;
  final ValueChanged<List<double>> onPreset;
  final Future<AndroidEqualizerParameters?> Function() loadBands;

  @override
  State<_Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<_Equalizer> {
  AndroidEqualizerParameters? _params;
  bool _loading = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _tryLoad();
  }

  @override
  void didUpdateWidget(covariant _Equalizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Al encender el ecualizador (o al volver a abrir Ajustes) se intenta
    // leer las bandas. En Android solo existen cuando hay sesión de audio.
    if (widget.enabled && !oldWidget.enabled) {
      _params = null;
      _tryLoad();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _tryLoad() async {
    if (!widget.enabled || !widget.supported) return;
    _retry?.cancel();
    if (!_loading) setState(() => _loading = true);
    final params = await widget.loadBands();
    if (!mounted) return;
    setState(() {
      _params = params;
      _loading = false;
    });
    // Mientras no haya canción sonando no habrá bandas: reintentamos unos
    // segundos por si el usuario abre Ajustes justo al empezar a reproducir.
    if (params == null) {
      _retry = Timer(const Duration(seconds: 2), () {
        if (mounted && _params == null) _tryLoad();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    final gains = widget.gains;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.equalizer_rounded, size: 20, color: XC.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ecualizador',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Ajusta graves, medios y agudos',
                      style: TextStyle(fontSize: 11.5, color: XC.textDim),
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged: widget.supported ? widget.onToggle : null,
              ),
            ],
          ),
          if (!widget.supported)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Disponible en Android.',
                style: TextStyle(fontSize: 11.5, color: XC.textDim),
              ),
            )
          else if (enabled)
            Builder(
              builder: (context) {
                final params = _params;
                if (params == null) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        if (_loading)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: XC.textDim,
                          ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'El ecualizador se activa al reproducir una canción.',
                            style: TextStyle(fontSize: 11.5, color: XC.textDim),
                          ),
                        ),
                        TextButton(
                          onPressed: _tryLoad,
                          style: TextButton.styleFrom(
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: XC.accent,
                            textStyle: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  );
                }
                return Column(
                  children: [
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final preset in _presets)
                          _PresetChip(
                            label: preset.$1,
                            onTap: () => widget.onPreset(
                              preset.$2.length == params.bands.length
                                  ? preset.$2
                                  : List<double>.generate(
                                      params.bands.length,
                                      (i) =>
                                          preset.$2[(i *
                                                  preset.$2.length ~/
                                                  params.bands.length)
                                              .clamp(0, preset.$2.length - 1)],
                                    ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < params.bands.length; i++)
                      _BandSlider(
                        label: _hz(params.bands[i].centerFrequency),
                        min: params.minDecibels,
                        max: params.maxDecibels,
                        value: (i < gains.length ? gains[i] : 0.0).clamp(
                          params.minDecibels,
                          params.maxDecibels,
                        ),
                        onChanged: (v) => widget.onGain(i, v),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  static const _presets = <(String, List<double>)>[
    ('Plano', [0, 0, 0, 0, 0]),
    ('Graves', [7, 5, 1, -1, -2]),
    ('Vocal', [-2, 0, 3, 4, 1]),
    ('Rock', [4, 2, -1, 2, 4]),
    ('Electrónica', [5, 2, -1, 3, 6]),
  ];

  static String _hz(double hz) {
    if (hz >= 1000) {
      final k = hz / 1000;
      return '${k.toStringAsFixed(k >= 10 ? 0 : 1)}k';
    }
    return '${hz.round()}';
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.label,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: XC.textDim,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: (max - min).round().clamp(1, 48),
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            '${value >= 0 ? '+' : ''}${value.toStringAsFixed(0)}',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: XC.textSoft,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _StorageRow extends StatelessWidget {
  const _StorageRow({required this.library});

  final LibraryStore library;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: XC.surfaceHi,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.sd_storage_rounded,
            size: 20,
            color: XC.textSoft,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${plural(library.downloadsCount, 'canción', 'canciones')} · ${formatBytes(library.downloadsSize)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text(
                'Música disponible sin conexión',
                style: TextStyle(fontSize: 11.5, color: XC.textDim),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: library.downloadsCount == 0
              ? null
              : () async {
                  await library.clearDownloads();
                  if (!context.mounted) return;
                  showToast(context, 'Descargas eliminadas');
                },
          style: TextButton.styleFrom(foregroundColor: XC.danger),
          child: const Text('Borrar'),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
        color: XC.textDim,
      ),
    );
  }
}

class _CrossfadeSlider extends StatelessWidget {
  const _CrossfadeSlider({required this.seconds, required this.onChanged});

  final int seconds;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 2, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Duración del fundido',
                style: TextStyle(
                  fontSize: 12,
                  color: XC.textSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '$seconds s',
                style: TextStyle(
                  fontSize: 12,
                  color: XC.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          Slider(
            value: seconds.toDouble(),
            min: 1,
            max: 12,
            divisions: 11,
            label: '$seconds s',
            onChanged: (v) => onChanged(v.round()),
          ),
        ],
      ),
    );
  }
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: XC.textDim,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Fila de actualizaciones dentro de Ajustes.
class _UpdateRow extends StatefulWidget {
  const _UpdateRow();

  @override
  State<_UpdateRow> createState() => _UpdateRowState();
}

class _UpdateRowState extends State<_UpdateRow> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    // Al abrir Ajustes traemos la versión instalada y, de paso, miramos si la
    // GitHub ya tiene una más nueva (sin esperar al siguiente arranque).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final service = context.read<UpdateService>();
      await service.check();
      if (!mounted) return;
      setState(() => _checked = true);
    });
  }

  Future<void> _check() async {
    final service = context.read<UpdateService>();
    final update = await service.check(force: true);
    if (!mounted) return;
    setState(() => _checked = true);
    if (update != null) {
      await showUpdateSheet(context, update, service);
    } else {
      showToast(
        context,
        service.error == null
            ? 'Ya tienes la última versión'
            : 'No se pudo comprobar. Revisa tu conexión.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<UpdateService>();
    final update = service.available;
    final version = service.currentVersion.isEmpty
        ? 'XSOUND beta'
        : 'XSOUND ${service.currentVersion}';

    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: update != null
                ? XC.accent.withValues(alpha: 0.16)
                : XC.surfaceHi,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            update != null
                ? Icons.system_update_rounded
                : Icons.verified_rounded,
            size: 20,
            color: update != null ? XC.accent : XC.textSoft,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                update != null ? 'Nueva versión ${update.version}' : version,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                service.checking || !_checked
                    ? 'Comprobando en GitHub…'
                    : update != null
                    ? (service.updateReady
                          ? 'Descargada · lista para instalar'
                          : 'Nueva versión disponible')
                    : 'Tienes la última versión',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: update != null ? XC.accent : XC.textDim,
                ),
              ),
            ],
          ),
        ),
        if (update != null)
          TextButton(
            onPressed: () => showUpdateSheet(context, update, service),
            style: TextButton.styleFrom(foregroundColor: XC.accent),
            child: Text(service.updateReady ? 'Instalar' : 'Actualizar'),
          )
        else
          TextButton(
            onPressed: service.checking ? null : _check,
            style: TextButton.styleFrom(foregroundColor: XC.textSoft),
            child: Text(service.checking ? '…' : 'Buscar'),
          ),
      ],
    );
  }
}

/// Línea de versión dentro de "Acerca de".
class _AboutText extends StatelessWidget {
  const _AboutText();

  @override
  Widget build(BuildContext context) {
    final version = context.watch<UpdateService>().currentVersion;
    final label = version.isEmpty ? 'XSOUND beta' : 'XSOUND $version · beta';
    return Text(
      '$label\n'
      'Reproductor de música para Android. Busca, escucha y descarga '
      'directamente en el teléfono, sin PC ni cuentas.\n\n'
      '© Naigoatz Projects · Hecha por Naigoatz Projects',
      style: const TextStyle(fontSize: 11, height: 1.65, color: XC.textDim),
    );
  }
}
