import 'package:flutter/material.dart';

/// Variantes del icono de XSOUND. Solo cambia el fondo y el trazo de la X:
/// el logo es siempre el mismo.
class AppIconVariant {
  const AppIconVariant({
    required this.id,
    required this.label,
    required this.asset,
    required this.accent,
  });

  final String id;
  final String label;
  final String asset;
  final Color accent;
}

const List<AppIconVariant> kAppIcons = [
  AppIconVariant(
    id: 'classic',
    label: 'Clásico',
    asset: 'assets/images/icons/classic.png',
    accent: Colors.white,
  ),
  AppIconVariant(
    id: 'neon',
    label: 'Neón',
    asset: 'assets/images/icons/neon.png',
    accent: Color(0xFF1ED760),
  ),
  AppIconVariant(
    id: 'aurora',
    label: 'Aurora',
    asset: 'assets/images/icons/aurora.png',
    accent: Color(0xFF9C7BFF),
  ),
  AppIconVariant(
    id: 'gold',
    label: 'Oro',
    asset: 'assets/images/icons/gold.png',
    accent: Color(0xFFE9C46A),
  ),
  AppIconVariant(
    id: 'ice',
    label: 'Hielo',
    asset: 'assets/images/icons/ice.png',
    accent: Color(0xFF7FE3FF),
  ),
  AppIconVariant(
    id: 'ruby',
    label: 'Rubí',
    asset: 'assets/images/icons/ruby.png',
    accent: Color(0xFFFF7A9A),
  ),
];
