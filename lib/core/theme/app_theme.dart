import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';

/// Typography and Material 3 theme customized for the vintage editorial journal.
class AppTheme {
  AppTheme._();

  static const String serifFontFamily = 'Lora';
  static const String sansFontFamily = 'PlusJakartaSans';
  static const String handwritingFontFamily = 'Caveat';

  static TextStyle serifStyle({
    double fontSize = 22,
    FontWeight fontWeight = FontWeight.w600,
    Color color = AppColors.darkEspresso,
    double? height,
    FontStyle fontStyle = FontStyle.normal,
    double letterSpacing = -0.2,
    TextLeadingDistribution? leadingDistribution,
  }) {
    return TextStyle(
      fontFamily: serifFontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontStyle: fontStyle,
      letterSpacing: letterSpacing,
      leadingDistribution: leadingDistribution,
    );
  }

  static TextStyle sansStyle({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color color = AppColors.textBrown,
    double? height,
    FontStyle fontStyle = FontStyle.normal,
    double letterSpacing = 0.0,
    TextLeadingDistribution? leadingDistribution,
  }) {
    return TextStyle(
      fontFamily: sansFontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontStyle: fontStyle,
      letterSpacing: letterSpacing,
      leadingDistribution: leadingDistribution,
    );
  }

  static TextStyle handwritingStyle({
    double fontSize = 20,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.deepBrown,
    double? height,
  }) {
    return TextStyle(
      fontFamily: handwritingFontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );
  }

  static ThemeData lightTheme() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.deepBrown,
      onPrimary: AppColors.notebookWhite,
      primaryContainer: AppColors.paperBeige,
      onPrimaryContainer: AppColors.darkEspresso,
      secondary: AppColors.badgeNeutral,
      onSecondary: AppColors.notebookWhite,
      secondaryContainer: AppColors.warmCream,
      onSecondaryContainer: AppColors.textBrown,
      tertiary: AppColors.sageInk,
      onTertiary: AppColors.notebookWhite,
      error: AppColors.terracottaAlert,
      onError: AppColors.notebookWhite,
      surface: AppColors.warmCream,
      onSurface: AppColors.textBrown,
      surfaceContainerLowest: AppColors.notebookWhite,
      surfaceContainerLow: AppColors.warmCream,
      surfaceContainer: AppColors.paperBeige,
      surfaceContainerHigh: Color(0xFFE3CCB0),
      surfaceContainerHighest: Color(0xFFD8BC9A),
      onSurfaceVariant: AppColors.mutedInk,
      outline: AppColors.subtleBorder,
      outlineVariant: AppColors.warmDivider,
      shadow: AppColors.parchmentShadow,
    );

    final baseTextTheme = TextTheme(
      displayLarge: serifStyle(fontSize: 42, fontWeight: FontWeight.w700),
      displayMedium: serifStyle(fontSize: 34, fontWeight: FontWeight.w600),
      displaySmall: serifStyle(fontSize: 28, fontWeight: FontWeight.w600),
      headlineLarge: serifStyle(fontSize: 26, fontWeight: FontWeight.w600),
      headlineMedium: serifStyle(fontSize: 22, fontWeight: FontWeight.w600),
      headlineSmall: serifStyle(fontSize: 19, fontWeight: FontWeight.w600),
      titleLarge: serifStyle(fontSize: 18, fontWeight: FontWeight.w600),
      titleMedium: sansStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.darkEspresso),
      titleSmall: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.darkEspresso),
      bodyLarge: sansStyle(fontSize: 16, height: 1.55),
      bodyMedium: sansStyle(fontSize: 14, height: 1.5),
      bodySmall: sansStyle(fontSize: 12.5, color: AppColors.mutedInk, height: 1.4),
      labelLarge: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.deepBrown),
      labelMedium: sansStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.mutedInk),
      labelSmall: sansStyle(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.mutedInk),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.warmCream,
      fontFamily: sansFontFamily,
      textTheme: baseTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.warmCream,
        foregroundColor: AppColors.deepBrown,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: serifStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.deepBrown),
        iconTheme: const IconThemeData(color: AppColors.deepBrown),
      ),
      cardTheme: CardThemeData(
        color: AppColors.notebookWhite,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.subtleBorder, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.deepBrown,
          foregroundColor: AppColors.notebookWhite,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.notebookWhite),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.deepBrown,
          foregroundColor: AppColors.notebookWhite,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.notebookWhite),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.deepBrown,
          backgroundColor: AppColors.notebookWhite.withValues(alpha: 0.7),
          side: const BorderSide(color: AppColors.subtleBorder, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.deepBrown),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.deepBrown,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: sansStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.deepBrown),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.notebookWhite,
        hintStyle: sansStyle(fontSize: 14, color: AppColors.faintInk),
        labelStyle: sansStyle(fontSize: 14, color: AppColors.mutedInk),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.deepBrown, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.terracottaAlert),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.notebookWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.subtleBorder),
        ),
        titleTextStyle: serifStyle(fontSize: 22, fontWeight: FontWeight.w600),
        contentTextStyle: sansStyle(fontSize: 14.5, height: 1.5),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.notebookWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.subtleBorder),
        ),
        textStyle: sansStyle(fontSize: 14, color: AppColors.textBrown),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(AppColors.notebookWhite),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppColors.subtleBorder),
            ),
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.notebookWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.paperBeige.withValues(alpha: 0.55),
        selectedColor: AppColors.deepBrown,
        labelStyle: sansStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.textBrown),
        secondaryLabelStyle: sansStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.notebookWhite),
        side: const BorderSide(color: AppColors.subtleBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.warmDivider,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.darkEspresso,
        contentTextStyle: sansStyle(fontSize: 13.5, color: AppColors.notebookWhite),
        actionTextColor: AppColors.paperBeige,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.notebookWhite,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.paperBeige,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return sansStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.deepBrown : AppColors.mutedInk,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.deepBrown : AppColors.mutedInk,
            size: 22,
          );
        }),
      ),
      iconTheme: const IconThemeData(color: AppColors.deepBrown),
    );
  }
}
