import 'dart:math';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';

/// Biểu đồ đường của một chỉ số. Chạm hoặc kéo để đọc từng lần đo.
class ReadingChart extends StatefulWidget {
  /// Mới nhất đứng đầu, như máy chủ trả về.
  final JsonList readings;
  final Map? limits;
  final HealthKind kind;
  final int days;
  final bool isDark;

  const ReadingChart({
    super.key,
    required this.readings,
    required this.limits,
    required this.kind,
    required this.days,
    required this.isDark,
  });

  @override
  State<ReadingChart> createState() => _ReadingChartState();
}

class _ReadingChartState extends State<ReadingChart> {
  int? _selected;

  @override
  void didUpdateWidget(ReadingChart old) {
    super.didUpdateWidget(old);
    if (old.readings != widget.readings) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final muted = AppColors.getTextSecondary(isDark);
    final series = [
      _Series(
        widget.kind.isPressure ? 'Tâm thu (số trên)' : widget.kind.label,
        [for (final r in widget.readings) (r['value'] as num).toDouble()],
        AppColors.getChart(isDark),
      ),
      if (widget.kind.isPressure)
        _Series('Tâm trương (số dưới)', [
          for (final r in widget.readings) (r['value2'] as num).toDouble(),
        ], AppColors.getChart2(isDark)),
    ];
    final limits = [
      for (final key in ['notice_low', 'notice_high', 'notice_high2'])
        if (widget.limits?[key] case final num v) v.toDouble(),
    ];
    final painter = _ChartPainter(
      times: [
        for (final r in widget.readings)
          DateTime.parse(r['measured_at'].toString()).toLocal(),
      ],
      series: series,
      limits: limits,
      end: DateTime.now(),
      days: widget.days,
      selected: _selected,
      line: AppColors.getBorder(isDark),
      ink: muted,
    );
    final picked = _selected == null ? null : widget.readings[_selected!];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          picked == null
              ? 'Chạm vào biểu đồ để xem từng lần đo'
              : '${formatHealthReading(picked)} ${widget.kind.unit}, '
                    '${formatHealthTime(picked['measured_at'].toString())}',
          style: TextStyle(
            color: picked == null ? muted : AppColors.getTextPrimary(isDark),
            fontSize: 13,
            fontWeight: picked == null ? FontWeight.w400 : FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            void pick(Offset at) => setState(
              () => _selected = painter.nearest(at.dx, box.maxWidth),
            );
            return Semantics(
              label:
                  'Biểu đồ ${widget.kind.label} trong ${widget.days} ngày, '
                  'số liệu chi tiết ở danh sách bên dưới',
              child: GestureDetector(
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: CustomPaint(
                  size: Size(box.maxWidth, 200),
                  painter: painter,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            if (series.length > 1)
              for (final s in series) _legend(s.label, s.color, muted),
            if (limits.isNotEmpty) _legend('- - Ngưỡng nhắc', null, muted),
          ],
        ),
      ],
    );
  }

  Widget _legend(String label, Color? color, Color ink) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (color != null) ...[
        Container(width: 16, height: 3, color: color),
        const SizedBox(width: 6),
      ],
      Flexible(
        child: Text(label, style: TextStyle(color: ink, fontSize: 12)),
      ),
    ],
  );
}

class _Series {
  final String label;
  final List<double> values;
  final Color color;

  _Series(this.label, this.values, this.color);
}

class _ChartPainter extends CustomPainter {
  static const _left = 34.0, _right = 8.0, _top = 8.0, _bottom = 22.0;

  final List<DateTime> times;
  final List<_Series> series;
  final List<double> limits;
  final DateTime end;
  final int days;
  final int? selected;
  final Color line;
  final Color ink;

  _ChartPainter({
    required this.times,
    required this.series,
    required this.limits,
    required this.end,
    required this.days,
    required this.selected,
    required this.line,
    required this.ink,
  });

  double _x(DateTime t, double width) {
    final back = end.difference(t).inMinutes / (days * 24 * 60);
    return width - _right - back.clamp(0.0, 1.0) * (width - _left - _right);
  }

  int? nearest(double dx, double width) {
    if (times.isEmpty) return null;
    var best = 0;
    for (var i = 1; i < times.length; i++) {
      if ((_x(times[i], width) - dx).abs() <
          (_x(times[best], width) - dx).abs()) {
        best = i;
      }
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final all = [for (final s in series) ...s.values, ...limits];
    if (all.isEmpty) return;
    var low = all.reduce(min), high = all.reduce(max);
    // Bước chia tròn số: 1, 2, 5, 10, 20, 50... để vạch dễ đọc
    final raw = max(high - low, 1.0) / 4;
    final unit = pow(10, (log(raw) / ln10).floor()).toDouble();
    final step = [1, 2, 5, 10].map((m) => m * unit).firstWhere((s) => s >= raw);
    low = ((low - step * 0.2) / step).floor() * step;
    high = ((high + step * 0.2) / step).ceil() * step;

    final bottom = size.height - _bottom;
    double y(double v) => bottom - (v - low) / (high - low) * (bottom - _top);

    final grid = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var v = low; v <= high + step / 2; v += step) {
      canvas.drawLine(
        Offset(_left, y(v)),
        Offset(size.width - _right, y(v)),
        grid,
      );
      _text(canvas, formatHealthNumber(v), Offset(_left - 6, y(v)), end: true);
    }
    for (var i = 0; i <= 3; i++) {
      final t = end.subtract(Duration(days: (days * i / 3).round()));
      _text(
        canvas,
        '${t.day}/${t.month}',
        Offset(_x(t, size.width), size.height - 8),
        edge: size.width,
      );
    }

    final dashed = Paint()
      ..color = ink
      ..strokeWidth = 1.5;
    for (final v in limits) {
      for (var x = _left; x < size.width - _right; x += 10) {
        canvas.drawLine(
          Offset(x, y(v)),
          Offset(min(x + 5, size.width - _right), y(v)),
          dashed,
        );
      }
    }

    if (selected case final i?) {
      final x = _x(times[i], size.width);
      canvas.drawLine(
        Offset(x, _top),
        Offset(x, bottom),
        Paint()
          ..color = ink
          ..strokeWidth = 1,
      );
    }
    final radius = times.length > 40 ? 2.0 : 3.5;
    for (final s in series) {
      final path = Path();
      for (var i = 0; i < s.values.length; i++) {
        final p = Offset(_x(times[i], size.width), y(s.values[i]));
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        canvas.drawCircle(
          p,
          i == selected ? 5.5 : radius,
          Paint()..color = s.color,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2,
      );
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    bool end = false,
    double? edge,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: ink, fontSize: 12, fontFamily: 'BeVietnamPro'),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    var x = end ? at.dx - painter.width : at.dx - painter.width / 2;
    if (edge != null) x = min(x, edge - painter.width);
    painter.paint(canvas, Offset(x, at.dy - painter.height / 2));
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
