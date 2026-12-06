import 'package:material_ui/material_ui.dart';

/// Core product constants for Candlebook (Trading Journal).
class AppConstants {
  AppConstants._();

  static const String productName = 'Candlebook';
  static const String journalPageTitle = 'Trading Journal';
  static const String internalCodename = 'Candlebook';
  static const String appVersion = '1.0.0';
  static const String tagline = 'Quiet pages for deliberate reflection';

  /// Optional highlighted section presets users may insert, edit, or remove.
  static const List<String> optionalSectionPresets = [
    'Market Overview',
    'My Trades',
    'Market Conditions',
    'Psychology',
    'Mistakes',
    'Learnings',
    'Tomorrow\'s Plan',
  ];

  /// Neutral reflection markers (never tied to automatic P&L red/green).
  static const List<String> reflectionMoods = [
    'Focused',
    'Calm',
    'Patient',
    'Reflective',
    'Restless',
    'Uncertain',
  ];

  /// Default curated tag palette matching the warm vintage paper identity.
  static const List<String> tagColorHexes = [
    '#704628', // Deep Brown
    '#9A5B37', // Burnished Sienna
    '#6B7B58', // Sage Olive
    '#8C6D46', // Warm Ochre
    '#5C6B73', // Slate Ink
    '#9B5D5D', // Dusty Terracotta
    '#7D6274', // Muted Plum
  ];

  /// Parchment-compatible text highlight swatches for the rich-text editor.
  static const List<HighlightSwatch> highlightSwatches = [
    HighlightSwatch(label: 'Warm Amber', hex: '#F6DF9F', color: Color(0xFFF6DF9F)),
    HighlightSwatch(label: 'Sage Wash', hex: '#DCE6C8', color: Color(0xFFDCE6C8)),
    HighlightSwatch(label: 'Rose Margin', hex: '#F1CFC4', color: Color(0xFFF1CFC4)),
    HighlightSwatch(label: 'Slate Mist', hex: '#D8E1E8', color: Color(0xFFD8E1E8)),
    HighlightSwatch(label: 'Parched Gold', hex: '#EED2B5', color: Color(0xFFEED2B5)),
  ];

  /// Responsive breakpoint distinguishing website desktop/tablet from mobile.
  static const double desktopBreakpoint = 920.0;
  static const double tabletBreakpoint = 640.0;

  /// Ruled notebook geometry constants.
  static const double ruledLineHeight = 32.0;
  static const double marginLineOffset = 44.0;
}

class HighlightSwatch {
  const HighlightSwatch({
    required this.label,
    required this.hex,
    required this.color,
  });

  final String label;
  final String hex;
  final Color color;
}
