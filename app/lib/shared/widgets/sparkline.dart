import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/formatters.dart';

class Sparkline extends StatefulWidget {
  const Sparkline({
    super.key,
    required this.values,
    required this.color,
    this.timestamps,
    this.formatValue,
    this.height = 56,
    this.minY = 0,
    this.maxY = 100,
    this.strokeWidth = 2,
  }) : assert(timestamps == null || timestamps.length == values.length);

  final List<double> values;
  final Color color;
  final List<DateTime>? timestamps;
  final String Function(double)? formatValue;
  final double height;
  final double minY;
  final double maxY;
  final double strokeWidth;

  @override
  State<Sparkline> createState() => _SparklineState();
}

class _SparklineState extends State<Sparkline> {
  final _hoveredIndex = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _hoveredIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final validIndices = [
      for (var index = 0; index < widget.values.length; index++)
        if (widget.values[index].isFinite) index,
    ];
    final values = [for (final index in validIndices) widget.values[index]];
    final timestamps = widget.timestamps == null
        ? null
        : [for (final index in validIndices) widget.timestamps![index]];
    final gridColor = scheme.outlineVariant.withValues(alpha: 0.45);
    final popupBackground = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.12),
      scheme.surfaceContainerHighest,
    );

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) => MouseRegion(
          cursor: timestamps == null
              ? MouseCursor.defer
              : SystemMouseCursors.precise,
          onHover: timestamps == null
              ? null
              : (event) {
                  if (values.isEmpty || constraints.maxWidth <= 0) return;
                  final x = event.localPosition.dx.clamp(
                    0.0,
                    constraints.maxWidth,
                  );
                  final index = values.length == 1
                      ? 0
                      : (x / constraints.maxWidth * (values.length - 1))
                            .round()
                            .clamp(0, values.length - 1)
                            .toInt();
                  if (index != _hoveredIndex.value) _hoveredIndex.value = index;
                },
          onExit: timestamps == null ? null : (_) => _hoveredIndex.value = null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _SparklinePainter(
                  values: values,
                  color: widget.color,
                  gridColor: gridColor,
                  minY: widget.minY,
                  maxY: widget.maxY,
                  strokeWidth: widget.strokeWidth,
                ),
              ),
              ValueListenableBuilder<int?>(
                valueListenable: _hoveredIndex,
                builder: (context, hoveredIndex, _) {
                  final hoveredTimestamp =
                      timestamps != null &&
                          hoveredIndex != null &&
                          hoveredIndex < timestamps.length
                      ? timestamps[hoveredIndex]
                      : null;
                  final hoveredValue =
                      hoveredTimestamp == null || hoveredIndex == null
                      ? null
                      : (widget.formatValue?.call(values[hoveredIndex]) ??
                            values[hoveredIndex].toStringAsFixed(2));

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _SparklineHoverPainter(
                          values: values,
                          color: widget.color,
                          gridColor: gridColor,
                          minY: widget.minY,
                          maxY: widget.maxY,
                          strokeWidth: widget.strokeWidth,
                          selectedIndex: hoveredTimestamp == null
                              ? null
                              : hoveredIndex,
                        ),
                      ),
                      if (hoveredTimestamp != null && hoveredValue != null)
                        Positioned(
                          top: 4,
                          left: 4,
                          right: 4,
                          child: IgnorePointer(
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: popupBackground,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: scheme.primary.withValues(
                                      alpha: 0.35,
                                    ),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.16,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        formatTimestamp(hoveredTimestamp),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: scheme.onSurface
                                                  .withValues(alpha: 0.7),
                                            ),
                                      ),
                                      Text(
                                        hoveredValue,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              color: scheme.onSurface,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.color,
    required this.gridColor,
    required this.minY,
    required this.maxY,
    required this.strokeWidth,
  });

  final List<double> values;
  final Color color;
  final Color gridColor;
  final double minY;
  final double maxY;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (values.isEmpty) return;

    final lower = minY;
    final upper = maxY <= minY ? minY + 1 : maxY;
    final range = upper - lower;

    double pointX(int index) => values.length == 1
        ? size.width / 2
        : size.width * index / (values.length - 1);
    double pointY(double value) =>
        size.height -
        ((value.clamp(lower, upper) - lower) / range) * size.height;

    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final point = Offset(pointX(i), pointY(values[i]));
      if (i == 0) {
        line.moveTo(point.dx, point.dy);
      } else {
        line.lineTo(point.dx, point.dy);
      }
    }

    if (values.length == 1) {
      canvas.drawCircle(
        Offset(pointX(0), pointY(values.first)),
        strokeWidth + 1.5,
        Paint()..color = color,
      );
      return;
    }

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.minY != minY ||
      oldDelegate.maxY != maxY ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _SparklineHoverPainter extends CustomPainter {
  _SparklineHoverPainter({
    required this.values,
    required this.color,
    required this.gridColor,
    required this.minY,
    required this.maxY,
    required this.strokeWidth,
    required this.selectedIndex,
  });

  final List<double> values;
  final Color color;
  final Color gridColor;
  final double minY;
  final double maxY;
  final double strokeWidth;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final index = selectedIndex;
    if (size.isEmpty || index == null || index >= values.length) return;

    final lower = minY;
    final upper = maxY <= minY ? minY + 1 : maxY;
    final range = upper - lower;
    final x = values.length == 1
        ? size.width / 2
        : size.width * index / (values.length - 1);
    final y =
        size.height -
        ((values[index].clamp(lower, upper) - lower) / range) * size.height;
    final selectedPoint = Offset(x, y);

    canvas.drawLine(
      Offset(selectedPoint.dx, 0),
      Offset(selectedPoint.dx, size.height),
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      selectedPoint,
      strokeWidth + 3,
      Paint()..color = gridColor,
    );
    canvas.drawCircle(selectedPoint, strokeWidth + 1, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparklineHoverPainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.minY != minY ||
      oldDelegate.maxY != maxY ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.selectedIndex != selectedIndex;
}
