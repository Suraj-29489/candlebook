import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';

/// Shared paper palette presets synchronized across Android and Website.
enum PaperThemeTone {
  warmCream(
    id: 'warm_cream',
    label: 'Warm Cream',
    canvasColor: AppColors.warmCream,
    pageColor: AppColors.notebookWhite,
  ),
  crispIvory(
    id: 'crisp_ivory',
    label: 'Crisp Ivory',
    canvasColor: Color(0xFFF9F4EB),
    pageColor: Color(0xFFFFFDF9),
  ),
  agedParchment(
    id: 'aged_parchment',
    label: 'Aged Parchment',
    canvasColor: Color(0xFFEDE0CC),
    pageColor: Color(0xFFFBF2E4),
  );

  const PaperThemeTone({
    required this.id,
    required this.label,
    required this.canvasColor,
    required this.pageColor,
  });

  final String id;
  final String label;
  final Color canvasColor;
  final Color pageColor;

  static PaperThemeTone fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return PaperThemeTone.warmCream;
  }
}

/// Shared body typography preference for the ruled journal editor.
enum WritingFontFamily {
  sans(id: 'sans', label: 'Clean Sans'),
  serif(id: 'serif', label: 'Editorial Serif');

  const WritingFontFamily({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;

  static WritingFontFamily fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return WritingFontFamily.sans;
  }
}

/// Synchronized notebook & writing preferences across Android and Web.
class AppPreferencesState {
  const AppPreferencesState({
    this.defaultMarginLine = true,
    this.paperThemeTone = PaperThemeTone.warmCream,
    this.writingFontSize = 16.0,
    this.writingFontFamily = WritingFontFamily.sans,
    this.autoSaveEnabled = true,
    this.updatedAt,
  });

  final bool defaultMarginLine;
  final PaperThemeTone paperThemeTone;
  final double writingFontSize;
  final WritingFontFamily writingFontFamily;
  final bool autoSaveEnabled;
  final DateTime? updatedAt;

  AppPreferencesState copyWith({
    bool? defaultMarginLine,
    PaperThemeTone? paperThemeTone,
    double? writingFontSize,
    WritingFontFamily? writingFontFamily,
    bool? autoSaveEnabled,
    DateTime? updatedAt,
  }) {
    return AppPreferencesState(
      defaultMarginLine: defaultMarginLine ?? this.defaultMarginLine,
      paperThemeTone: paperThemeTone ?? this.paperThemeTone,
      writingFontSize: writingFontSize ?? this.writingFontSize,
      writingFontFamily: writingFontFamily ?? this.writingFontFamily,
      autoSaveEnabled: autoSaveEnabled ?? this.autoSaveEnabled,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
