import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';

/// Custom warm ink divider embed inside the ruled notebook editor.
class NotebookDividerEmbedBuilder extends EmbedBuilder {
  static const String embedType = 'candlebook_divider';

  @override
  String get key => embedType;

  @override
  bool get expanded => true;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final scaledHeight = MediaQuery.textScalerOf(context)
        .scale(AppConstants.ruledLineHeight);
    return SizedBox(
      height: scaledHeight,
      child: Center(
        child: Container(
          height: 1.2,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.subtleBorder.withValues(alpha: 0.2),
                AppColors.deepBrown.withValues(alpha: 0.45),
                AppColors.subtleBorder.withValues(alpha: 0.2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
