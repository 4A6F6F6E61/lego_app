import 'dart:ui' as ui;

/// A Rebrickable color (only the subset of fields the app needs).
///
/// Named `LegoColor` so it does not shadow Flutter's own [ui.Color].
class LegoColor {
  final int id;
  final String name;
  final String rgb;
  final bool isTransparent;

  const LegoColor({
    required this.id,
    required this.name,
    required this.rgb,
    required this.isTransparent,
  });

  factory LegoColor.fromJson(Map<String, dynamic> json) {
    return LegoColor(
      id: json['id'] as int,
      name: json['name'] as String,
      rgb: json['rgb'] as String,
      isTransparent: json['is_trans'] as bool? ?? false,
    );
  }

  /// The swatch color, parsed once from the 6-digit hex [rgb] value.
  ui.Color get color {
    final value = int.tryParse(rgb, radix: 16);
    if (value == null) return const ui.Color(0xFF9CA3AF);
    final opaque = ui.Color(0xFF000000 | value);
    return isTransparent ? opaque.withValues(alpha: 0.6) : opaque;
  }

  /// Normalized name used for fuzzy comparisons ("Light Bluish Gray" == "light-bluish_gray").
  String get normalizedName => normalizeColorName(name);
}

String normalizeColorName(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[-_]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
