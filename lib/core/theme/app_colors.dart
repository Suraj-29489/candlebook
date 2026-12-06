import 'package:material_ui/material_ui.dart';

/// Editorial vintage notebook palette for Trading Journal.
class AppColors {
  AppColors._();

  // Primary Brand Palette
  static const Color warmCream = Color(0xFFF4E9D9);
  static const Color deepBrown = Color(0xFF704628);
  static const Color paperBeige = Color(0xFFE9D6BD);
  static const Color notebookWhite = Color(0xFFFFF9F0);
  static const Color textBrown = Color(0xFF68472E);

  // Supporting Vintage Paper & Ink Tones
  static const Color darkEspresso = Color(0xFF432815);
  static const Color mutedInk = Color(0xFF8C6B51);
  static const Color faintInk = Color(0xFFB3987E);
  static const Color subtleBorder = Color(0xFFD6BE9F);
  static const Color warmDivider = Color(0xFFE1CCB0);
  static const Color ruledLine = Color(0xFFE6D5BE);
  static const Color marginRule = Color(0xFFD99B93);
  static const Color parchmentShadow = Color(0x22704628);
  static const Color cardHover = Color(0xFFF0E1CC);
  static const Color selectedTint = Color(0xFFE2CAAB);
  static const Color badgeNeutral = Color(0xFF8B5E3C);
  static const Color sageInk = Color(0xFF5D6F4B);
  static const Color terracottaAlert = Color(0xFFA64B3A);
  static const Color amberSync = Color(0xFFB57C36);

  /// Parses a `#RRGGBB` hex string safely, falling back to [deepBrown].
  static Color fromHex(String? hex, {Color fallback = deepBrown}) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      if (value != null) return Color(value);
    } else if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }
}
