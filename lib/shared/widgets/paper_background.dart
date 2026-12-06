import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';

/// Warm cream paper-textured canvas used across every screen in Trading Journal.
class PaperBackground extends StatelessWidget {
  const PaperBackground({
    super.key,
    required this.child,
    this.backgroundColor = AppColors.warmCream,
  });

  final Widget child;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor,
      child: CustomPaint(
        painter: _PaperGrainPainter(),
        child: child,
      ),
    );
  }
}

class _PaperGrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Subtle warm radial vignette so the canvas feels like tactile stationery.
    final rect = Offset.zero & size;
    final vignette = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.15),
        radius: 1.15,
        colors: [
          AppColors.notebookWhite.withValues(alpha: 0.22),
          Colors.transparent,
          AppColors.paperBeige.withValues(alpha: 0.28),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);

    // Deterministic lightweight paper fibers (fast, crisp, zero bitmap overhead).
    final rng = math.Random(1987);
    final warmSpeck = Paint()..color = AppColors.deepBrown.withValues(alpha: 0.022);
    final lightSpeck = Paint()..color = AppColors.notebookWhite.withValues(alpha: 0.14);

    final area = size.width * size.height;
    final count = (area / 5500).clamp(40, 260).toInt();
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 0.6 + rng.nextDouble() * 1.1;
      canvas.drawCircle(Offset(x, y), r, i.isEven ? warmSpeck : lightSpeck);
    }
  }

  @override
  bool shouldRepaint(covariant _PaperGrainPainter oldDelegate) => false;
}

/// Elevated notebook-white card with delicate warm borders and soft paper shadow.
class NotebookPageCard extends StatelessWidget {
  const NotebookPageCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = 18,
    this.color = AppColors.notebookWhite,
    this.borderColor = AppColors.subtleBorder,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color color;
  final Color borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final container = Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: const [
          BoxShadow(
            color: AppColors.parchmentShadow,
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x0D704628),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );

    if (onTap == null) return container;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        splashColor: AppColors.paperBeige.withValues(alpha: 0.4),
        highlightColor: AppColors.paperBeige.withValues(alpha: 0.25),
        child: container,
      ),
    );
  }
}

/// Draws continuous vertical left margin rule across the notebook page.
class NotebookMarginRulePainter extends CustomPainter {
  const NotebookMarginRulePainter({
    this.showMarginLine = true,
    this.marginOffset = 48.0,
    this.marginColor = AppColors.marginRule,
  });

  final bool showMarginLine;
  final double marginOffset;
  final Color marginColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (!showMarginLine || size.isEmpty || size.width <= marginOffset + 40) {
      return;
    }

    final marginPaint = Paint()
      ..color = marginColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.1;
    canvas.drawLine(
      Offset(marginOffset, 0),
      Offset(marginOffset, size.height),
      marginPaint,
    );

    final doubleMarginPaint = Paint()
      ..color = marginColor.withValues(alpha: 0.26)
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(marginOffset + 3.5, 0),
      Offset(marginOffset + 3.5, size.height),
      doubleMarginPaint,
    );
  }

  @override
  bool shouldRepaint(covariant NotebookMarginRulePainter oldDelegate) {
    return oldDelegate.showMarginLine != showMarginLine ||
        oldDelegate.marginOffset != marginOffset ||
        oldDelegate.marginColor != marginColor;
  }
}

/// Draws horizontal ruled lines synchronized directly to the editor's
/// measured [TextPainter] line box height and alphabetic baseline.
class RuledWritingLinesPainter extends CustomPainter {
  const RuledWritingLinesPainter({
    required this.baseTextStyle,
    this.textScaler = TextScaler.noScaling,
    this.leftBleed = 0.0,
    this.rightBleed = 0.0,
    this.lineColor = AppColors.ruledLine,
    this.baselineGap = 3.5,
  });

  final TextStyle baseTextStyle;
  final TextScaler textScaler;
  final double leftBleed;
  final double rightBleed;
  final Color lineColor;
  final double baselineGap;

  /// Measures exact line step and baseline Y from Flutter's text engine.
  static ({double lineStep, double firstRuleY}) measureMetrics({
    required TextStyle style,
    TextScaler textScaler = TextScaler.noScaling,
    double baselineGap = 3.5,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: 'Ag', style: style),
      textDirection: TextDirection.ltr,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
      textScaler: textScaler,
    )..layout();

    final lineStep = tp.height > 0 ? tp.height : 32.0;
    final baseline = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final firstRuleY = (baseline + baselineGap).clamp(4.0, lineStep);
    tp.dispose();
    return (lineStep: lineStep, firstRuleY: firstRuleY);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final metrics = measureMetrics(
      style: baseTextStyle,
      textScaler: textScaler,
      baselineGap: baselineGap,
    );

    final rulePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;

    final startX = -leftBleed;
    final endX = size.width + rightBleed;
    var y = metrics.firstRuleY;
    while (y <= size.height) {
      canvas.drawLine(Offset(startX, y), Offset(endX, y), rulePaint);
      y += metrics.lineStep;
    }
  }

  @override
  bool shouldRepaint(covariant RuledWritingLinesPainter oldDelegate) {
    return oldDelegate.baseTextStyle != baseTextStyle ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.leftBleed != leftBleed ||
        oldDelegate.rightBleed != rightBleed ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.baselineGap != baselineGap;
  }
}

/// Legacy combined ruled painter kept for backwards compatibility if referenced.
class RuledPaperPainter extends CustomPainter {
  const RuledPaperPainter({
    this.lineHeight = 32.0,
    this.topOffset = 18.0,
    this.scrollOffset = 0.0,
    this.showMarginLine = true,
    this.marginOffset = 48.0,
    this.lineColor = AppColors.ruledLine,
    this.marginColor = AppColors.marginRule,
  });

  final double lineHeight;
  final double topOffset;
  final double scrollOffset;
  final bool showMarginLine;
  final double marginOffset;
  final Color lineColor;
  final Color marginColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rulePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;

    final phase = scrollOffset % lineHeight;
    var y = topOffset - phase;
    while (y < 0) {
      y += lineHeight;
    }

    while (y <= size.height) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rulePaint);
      y += lineHeight;
    }

    NotebookMarginRulePainter(
      showMarginLine: showMarginLine,
      marginOffset: marginOffset,
      marginColor: marginColor,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant RuledPaperPainter oldDelegate) {
    return oldDelegate.lineHeight != lineHeight ||
        oldDelegate.topOffset != topOffset ||
        oldDelegate.scrollOffset != scrollOffset ||
        oldDelegate.showMarginLine != showMarginLine ||
        oldDelegate.marginOffset != marginOffset ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.marginColor != marginColor;
  }
}
