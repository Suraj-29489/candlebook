import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Paints horizontal notebook ruled lines directly synchronized with the actual
/// laid-out `RenderParagraph` baselines inside its child editor (`QuillEditor`).
///
/// Unlike a blind periodic background painter, this reads each rendered visual
/// line's exact alphabetic baseline (including wrapped lines, headings, bold,
/// italic, highlights, lists, font-size overrides, and OS text scaling) and
/// extends evenly spaced ruled lines cleanly below the last typed line.
class SynchronizedRuledLines extends SingleChildRenderObjectWidget {
  const SynchronizedRuledLines({
    super.key,
    required this.baseTextStyle,
    this.textScaler = TextScaler.noScaling,
    this.leftBleed = 0.0,
    this.rightBleed = 0.0,
    this.lineColor = AppColors.ruledLine,
    this.baselineGap = 3.5,
    this.repaintToken = 0,
    required super.child,
  });

  final TextStyle baseTextStyle;
  final TextScaler textScaler;
  final double leftBleed;
  final double rightBleed;
  final Color lineColor;
  final double baselineGap;

  /// Incremented on document edits so rules repaint when text wraps or reflows.
  final int repaintToken;

  @override
  RenderSynchronizedRuledLines createRenderObject(BuildContext context) {
    return RenderSynchronizedRuledLines(
      baseTextStyle,
      textScaler,
      leftBleed,
      rightBleed,
      lineColor,
      baselineGap,
      repaintToken,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSynchronizedRuledLines renderObject,
  ) {
    renderObject
      ..baseTextStyle = baseTextStyle
      ..textScaler = textScaler
      ..leftBleed = leftBleed
      ..rightBleed = rightBleed
      ..lineColor = lineColor
      ..baselineGap = baselineGap
      ..repaintToken = repaintToken;
  }
}

class RenderSynchronizedRuledLines extends RenderProxyBox {
  RenderSynchronizedRuledLines(
    this._baseTextStyle,
    this._textScaler,
    this._leftBleed,
    this._rightBleed,
    this._lineColor,
    this._baselineGap,
    this._repaintToken,
  );

  TextStyle _baseTextStyle;
  TextScaler _textScaler;
  double _leftBleed;
  double _rightBleed;
  Color _lineColor;
  double _baselineGap;
  int _repaintToken;

  set baseTextStyle(TextStyle value) {
    if (_baseTextStyle == value) return;
    _baseTextStyle = value;
    markNeedsPaint();
  }

  set textScaler(TextScaler value) {
    if (_textScaler == value) return;
    _textScaler = value;
    markNeedsPaint();
  }

  set leftBleed(double value) {
    if (_leftBleed == value) return;
    _leftBleed = value;
    markNeedsPaint();
  }

  set rightBleed(double value) {
    if (_rightBleed == value) return;
    _rightBleed = value;
    markNeedsPaint();
  }

  set lineColor(Color value) {
    if (_lineColor == value) return;
    _lineColor = value;
    markNeedsPaint();
  }

  set baselineGap(double value) {
    if (_baselineGap == value) return;
    _baselineGap = value;
    markNeedsPaint();
  }

  set repaintToken(int value) {
    if (_repaintToken == value) return;
    _repaintToken = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!size.isEmpty) {
      final ruleYs = computeRuleYPositions();
      final paint = Paint()
        ..color = _lineColor
        ..strokeWidth = 1.0;

      final startX = offset.dx - _leftBleed;
      final endX = offset.dx + size.width + _rightBleed;

      for (final y in ruleYs) {
        if (y >= 0 && y <= size.height) {
          final snappedY = (offset.dy + y).roundToDouble();
          context.canvas.drawLine(
            Offset(startX, snappedY),
            Offset(endX, snappedY),
            paint,
          );
        }
      }
    }

    super.paint(context, offset);
  }

  /// Computes every horizontal ruled-line Y coordinate (in local coordinates)
  /// synchronized with the laid-out `RenderParagraph` baselines inside [child].
  List<double> computeRuleYPositions() {
    final fallbackMetrics = RuledWritingLinesPainter.measureMetrics(
      style: _baseTextStyle,
      textScaler: _textScaler,
      baselineGap: _baselineGap,
    );
    final fallbackStep = fallbackMetrics.lineStep;

    final paragraphs = <_ParagraphSample>[];
    if (child != null) {
      _collectParagraphs(child!, paragraphs);
    }

    // Filter out list leading markers (bullets / numbers) that share the exact
    // same vertical row as their line body paragraph.
    final bodyParagraphs = _filterBodyParagraphs(paragraphs);
    final rawRuleYs = <double>[];

    for (final sample in bodyParagraphs) {
      final para = sample.paragraph;
      final paraTop = sample.localOrigin.dy;
      final plainText = para.text.toPlainText();

      if (plainText.isEmpty) {
        final baseline = para.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        rawRuleYs.add(paraTop + baseline + _baselineGap);
        continue;
      }

      final maxWidth = math.max(
        para.size.width,
        math.max(1.0, size.width - sample.localOrigin.dx),
      );

      final childDims = <PlaceholderDimensions>[];
      if (plainText.contains('\uFFFC')) {
        para.visitChildren((childNode) {
          if (childNode is RenderBox && childNode.hasSize) {
            childDims.add(
              PlaceholderDimensions(
                size: childNode.size,
                alignment: PlaceholderAlignment.bottom,
              ),
            );
          }
        });
      }

      final tp = TextPainter(
        text: para.text,
        textAlign: para.textAlign,
        textDirection: para.textDirection,
        strutStyle: para.strutStyle,
        textScaler: para.textScaler,
        locale: para.locale,
        maxLines: para.maxLines,
        textWidthBasis: para.textWidthBasis,
        textHeightBehavior: para.textHeightBehavior,
      );
      if (childDims.isNotEmpty) {
        tp.setPlaceholderDimensions(childDims);
      }

      try {
        tp.layout(maxWidth: maxWidth);
        final lines = tp.computeLineMetrics();
        if (lines.isEmpty) {
          final baseline = para.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          rawRuleYs.add(paraTop + baseline + _baselineGap);
        } else {
          for (final lm in lines) {
            rawRuleYs.add(paraTop + lm.baseline + _baselineGap);
          }
        }
      } catch (_) {
        final baseline = para.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        rawRuleYs.add(paraTop + baseline + _baselineGap);
      } finally {
        tp.dispose();
      }
    }

    // Deduplicate rules that sit within 4px of each other (e.g. inline badges)
    // and ensure ascending order.
    rawRuleYs.sort();
    final result = <double>[];
    for (final y in rawRuleYs) {
      if (result.isEmpty || (y - result.last).abs() > 4.0) {
        result.add(y);
      }
    }

    // Continue ruled lines evenly below the last typed line to fill the page.
    var nextY = result.isEmpty
        ? fallbackMetrics.firstRuleY
        : result.last + fallbackStep;
    while (nextY <= size.height) {
      result.add(nextY);
      nextY += fallbackStep;
    }

    return result;
  }

  void _collectParagraphs(RenderObject node, List<_ParagraphSample> out) {
    if (node is RenderParagraph) {
      final transform = node.getTransformTo(this);
      final origin = MatrixUtils.transformPoint(transform, Offset.zero);
      out.add(_ParagraphSample(paragraph: node, localOrigin: origin));
      return;
    }
    node.visitChildren((childNode) {
      _collectParagraphs(childNode, out);
    });
  }

  List<_ParagraphSample> _filterBodyParagraphs(List<_ParagraphSample> samples) {
    if (samples.length <= 1) return samples;
    final sorted = [...samples]
      ..sort((a, b) => a.localOrigin.dy.compareTo(b.localOrigin.dy));

    final filtered = <_ParagraphSample>[];
    for (final sample in sorted) {
      if (filtered.isNotEmpty &&
          (sample.localOrigin.dy - filtered.last.localOrigin.dy).abs() < 4.0) {
        // When a bullet/number leading sits on the same row as the body text,
        // prefer the body paragraph (further right or wider).
        final prev = filtered.last;
        final sampleIsBody = sample.localOrigin.dx > prev.localOrigin.dx ||
            sample.paragraph.size.width > prev.paragraph.size.width;
        if (sampleIsBody) {
          filtered[filtered.length - 1] = sample;
        }
      } else {
        filtered.add(sample);
      }
    }
    return filtered;
  }
}

class _ParagraphSample {
  const _ParagraphSample({
    required this.paragraph,
    required this.localOrigin,
  });

  final RenderParagraph paragraph;
  final Offset localOrigin;
}
