import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'health_format.dart';

/// Nhiều hơn số này thì chỉ liệt kê các lần gần nhất, để báo cáo không quá dài.
const _maxRows = 15;

const _ink = PdfColor.fromInt(0xFF1A1F24);
const _muted = PdfColor.fromInt(0xFF4B545D);
const _line = PdfColor.fromInt(0xFFC4CAD0);
const _grid = PdfColor.fromInt(0xFFDDE1E5);
const _series = PdfColor.fromInt(0xFF0B5D57);
const _limit = PdfColor.fromInt(0xFF9A3412);

/// Dựng báo cáo khổ A4 từ số liệu của `GET /health/profiles/{id}/report`.
/// Nội dung giống bản in trên web.
Future<Uint8List> buildHealthReportPdf(Map report) async {
  Future<pw.Font> font(String weight) async => pw.Font.ttf(
    await rootBundle.load('assets/fonts/BeVietnamPro-$weight.ttf'),
  );
  final doc = pw.Document(
    title: 'Báo cáo sức khỏe',
    theme:
        pw.ThemeData.withFont(
          base: await font('Regular'),
          bold: await font('SemiBold'),
        ).copyWith(
          defaultTextStyle: const pw.TextStyle(
            color: _ink,
            fontSize: 10,
            lineSpacing: 2,
          ),
        ),
  );
  final kinds = (report['kinds'] as List).cast<Map>();
  final medications = (report['medications'] as List).cast<Map>();
  final documents = (report['documents'] as List).cast<Map>();
  final from = DateTime.parse(report['from'].toString()).toLocal();
  final to = DateTime.parse(report['to'].toString()).toLocal();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(14 * PdfPageFormat.mm),
      maxPages: 60,
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Trang ${context.pageNumber}/${context.pagesCount}',
          style: _note,
        ),
      ),
      build: (_) => [
        ..._header(report['profile'] as Map, from, to),
        ..._summary(kinds),
        if (medications.isNotEmpty) ..._medications(medications),
        if (documents.isNotEmpty) ..._documents(documents),
        for (final kind in kinds) ..._kind(kind, from, to),
        pw.SizedBox(height: 14),
        pw.Text(_closing(kinds), style: _note),
      ],
    ),
  );
  return doc.save();
}

const _note = pw.TextStyle(color: _muted, fontSize: 8.5);

pw.Widget _title(String text) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
  child: pw.Text(
    text,
    style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold),
  ),
);

pw.Widget _table(
  List<String> headers,
  List<List<String>> rows,
  List<double> widths,
) => pw.TableHelper.fromTextArray(
  headers: headers,
  data: rows,
  columnWidths: {for (final (i, w) in widths.indexed) i: pw.FlexColumnWidth(w)},
  border: const pw.TableBorder(
    horizontalInside: pw.BorderSide(color: _line, width: 0.75),
    bottom: pw.BorderSide(color: _line, width: 0.75),
  ),
  cellPadding: const pw.EdgeInsets.fromLTRB(0, 3.5, 6, 3.5),
  cellAlignment: pw.Alignment.topLeft,
  headerAlignment: pw.Alignment.topLeft,
  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
);

List<pw.Widget> _header(Map profile, DateTime from, DateTime to) {
  final birth = DateTime.parse(profile['birth_date'].toString());
  final height = profile['height_cm'];
  return [
    pw.Text(
      'Báo cáo sức khỏe',
      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 2),
    pw.Text(
      profile['full_name'].toString(),
      style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 2),
    pw.Text(
      [
        'Sinh ngày ${formatHealthDate(birth)} (${profile['age']} tuổi)',
        ?healthSexLabels[profile['sex']],
        if (height is num) 'cao ${formatHealthNumber(height)} cm',
      ].join(', '),
    ),
    if (profile['conditions'] != null)
      pw.Text('Bệnh nền, dị ứng: ${profile['conditions']}'),
    pw.Text(
      'Từ ${formatHealthDate(from)} đến ${formatHealthDate(to)}, lập lúc '
      '${formatHealthTime(to.toIso8601String())}',
    ),
  ];
}

String _label(HealthKind kind) => '${kind.label} (${kind.unit})';

int _over(Map kind) => (kind['notice'] as int) + (kind['urgent'] as int);

List<pw.Widget> _summary(List<Map> kinds) {
  String stat(Map kind, String name) => formatHealthReading({
    'value': (kind['stats'] as Map)[name],
    'value2': (kind['stats2'] as Map?)?[name],
  });
  String over(Map kind) {
    if (kind['limits'] == null) return 'Chưa đặt ngưỡng';
    if (_over(kind) == 0) return 'Không';
    final urgent = kind['urgent'] as int;
    return '${_over(kind)} lần${urgent > 0 ? ', $urgent lần mức khẩn' : ''}';
  }

  return [
    _title('Tóm tắt chỉ số'),
    if (kinds.isEmpty)
      pw.Text('Không có số đo nào trong khoảng thời gian này.')
    else
      _table(
        [
          'Chỉ số',
          'Số lần đo',
          'Trung bình',
          'Thấp nhất',
          'Cao nhất',
          'Vượt ngưỡng',
        ],
        [
          for (final kind in kinds)
            [
              _label(HealthKind.of(kind['kind'])),
              '${(kind['readings'] as List).length}',
              stat(kind, 'avg'),
              stat(kind, 'min'),
              stat(kind, 'max'),
              over(kind),
            ],
        ],
        [2.4, 1.1, 1.3, 1.2, 1.2, 2],
      ),
    if (kinds.any((k) => k['stats2'] != null))
      pw.Text(
        'Huyết áp: số trên và số dưới được tính riêng, nên có thể thuộc hai '
        'lần đo khác nhau.',
        style: _note,
      ),
  ];
}

List<pw.Widget> _medications(List<Map> medications) {
  List<String> row(Map m) {
    final due = m['due'] as int;
    final taken = m['taken'] as int;
    return [
      [
        [m['name'], ?m['dose']].join(', '),
        if (m['is_active'] != true) ' (đã ngừng)',
        if (m['note'] != null) '\n${m['note']}',
      ].join(),
      '${(m['times'] as List).join(', ')} '
          '(${formatWeekdays(m['days'] as int)})',
      due == 0 ? 'Chưa có' : '$taken/$due (${(taken / due * 100).round()}%)',
      '${m['skipped']}',
      '${m['missed']}',
    ];
  }

  return [
    _title('Thuốc đang dùng và đã dùng'),
    _table(
      ['Thuốc', 'Lịch uống', 'Đã uống', 'Bỏ qua', 'Chưa xác nhận'],
      [for (final m in medications) row(m)],
      [2.6, 2.6, 1.3, 0.9, 1.4],
    ),
    pw.Text(
      'Tính theo những lần đến giờ mà hệ thống ghi được. "Chưa xác nhận" có '
      'thể là đã uống nhưng quên bấm.',
      style: _note,
    ),
  ];
}

List<pw.Widget> _documents(List<Map> documents) => [
  _title('Các lần đi khám'),
  _table(
    ['Ngày khám', 'Nơi khám', 'Kết luận trên giấy'],
    [
      for (final d in documents)
        [
          formatHealthDate(DateTime.parse(d['examined_on'].toString())),
          '${d['place'] ?? ''}',
          '${d['conclusion'] ?? ''}',
        ],
    ],
    [1, 2, 4],
  ),
];

List<pw.Widget> _kind(Map kind, DateTime from, DateTime to) {
  final info = HealthKind.of(kind['kind']);
  final readings = (kind['readings'] as List).cast<Map>();
  final over = [
    for (final r in readings)
      if (r['level'] == 'notice' || r['level'] == 'urgent') r,
  ];
  // Một lần đo trong ngưỡng thì bảng tóm tắt đã nói đủ
  if (readings.length < 2 && over.isEmpty) return const [];
  return [
    // Tiêu đề và biểu đồ luôn nằm cùng trang
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _title(_label(info)),
        if (readings.length > 1) ...[
          _chart(kind, readings, from, to),
          if (info.isPressure)
            pw.Text(
              'Nét liền: số trên (tâm thu). Nét chấm: số dưới (tâm trương).',
              style: _note,
            ),
        ],
      ],
    ),
    if (over.isNotEmpty) ...[
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6, bottom: 3),
        child: pw.Text(
          'Các lần vượt ngưỡng'
          '${over.length > _maxRows ? ' ($_maxRows lần gần nhất trong ${over.length} lần)' : ''}',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        ),
      ),
      _table(
        ['Thời điểm', 'Số đo', 'Mức'],
        [
          for (final r in over.take(_maxRows))
            [
              formatHealthTime(r['measured_at'].toString()),
              '${formatHealthReading(r)}'
                  '${switch (r['source']) {
                    'esp32' => ' (cảm biến)',
                    'document' => ' (giấy khám)',
                    _ => '',
                  }}',
              r['level'] == 'urgent' ? 'Khẩn' : 'Nhắc nhở',
            ],
        ],
        [2, 1, 1],
      ),
    ],
  ];
}

/// Bước chia đẹp (1, 2, 5 nhân lũy thừa 10) để có khoảng 4 vạch.
double _niceStep(double range) {
  final rough = range / 4;
  final power = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  return [1, 2, 5, 10].firstWhere((m) => m * power >= rough) * power;
}

pw.Widget _chart(Map kind, List<Map> readings, DateTime from, DateTime to) {
  final set = kind['limits'] as Map?;
  final limits = {
    for (final name in ['notice_low', 'notice_high', 'notice_high2'])
      if (set?[name] is num) (set![name] as num).toDouble(),
  };
  final values = [
    for (final r in readings) ...[
      (r['value'] as num).toDouble(),
      if (r['value2'] is num) (r['value2'] as num).toDouble(),
    ],
    ...limits,
  ];
  final low = values.reduce(math.min);
  final high = values.reduce(math.max);
  final step = _niceStep(math.max(high - low, 1));
  final min = (low / step).floor() * step;
  final max = math.max((high / step).ceil() * step, min + step);

  const width = 516.0, height = 130.0;
  const left = 30.0, right = 56.0, top = 8.0, bottom = 18.0;
  final span = to.difference(from).inSeconds;
  double x(DateTime t) =>
      left + t.difference(from).inSeconds / span * (width - left - right);
  // Gốc tọa độ của PDF ở góc dưới bên trái
  double y(double v) =>
      bottom + (v - min) / (max - min) * (height - top - bottom);

  final points = readings.reversed.toList();
  List<PdfPoint> line(String name) => [
    for (final r in points)
      if (r[name] is num)
        PdfPoint(
          x(DateTime.parse(r['measured_at'].toString()).toLocal()),
          y((r[name] as num).toDouble()),
        ),
  ];

  void paint(PdfGraphics canvas, PdfPoint _) {
    void horizontal(double v, PdfColor color) => canvas
      ..setStrokeColor(color)
      ..setLineWidth(0.75)
      ..drawLine(left, y(v), width - right, y(v))
      ..strokePath();

    for (var v = min; v <= max + step / 2; v += step) {
      horizontal(v, _grid);
    }
    canvas.setLineDashPattern([4, 3]);
    for (final v in limits) {
      horizontal(v, _limit);
    }
    for (final (dots, color, dash) in [
      (line('value'), _series, const <num>[]),
      (line('value2'), _ink, const <num>[1.5, 2]),
    ]) {
      if (dots.isEmpty) continue;
      canvas
        ..setLineDashPattern(dash)
        ..setStrokeColor(color)
        ..setLineWidth(1.1)
        ..moveTo(dots.first.x, dots.first.y);
      for (final p in dots.skip(1)) {
        canvas.lineTo(p.x, p.y);
      }
      canvas
        ..strokePath()
        ..setFillColor(color);
      final radius = dots.length > 60 ? 1.1 : 1.8;
      for (final p in dots) {
        canvas.drawEllipse(p.x, p.y, radius, radius);
      }
      canvas.fillPath();
    }
    canvas.setLineDashPattern();
  }

  const small = pw.TextStyle(color: _muted, fontSize: 7.5);
  return pw.SizedBox(
    width: width,
    height: height,
    child: pw.Stack(
      children: [
        pw.CustomPaint(size: const PdfPoint(width, height), painter: paint),
        for (var v = min; v <= max + step / 2; v += step)
          pw.Positioned(
            left: 0,
            bottom: y(v) - 5,
            child: pw.SizedBox(
              width: left - 5,
              child: pw.Text(
                formatHealthNumber(v),
                style: small,
                textAlign: pw.TextAlign.right,
              ),
            ),
          ),
        for (final v in limits)
          pw.Positioned(
            left: width - right + 4,
            bottom: y(v) - 5,
            child: pw.Text(
              'Ngưỡng ${formatHealthNumber(v)}',
              style: small.copyWith(color: _limit),
            ),
          ),
        for (var i = 0; i <= 4; i++)
          pw.Positioned(
            left: left + (width - left - right) * i / 4 - 20,
            bottom: 0,
            child: pw.SizedBox(
              width: 40,
              child: pw.Text(
                _dayMonth(from.add(Duration(seconds: span * i ~/ 4))),
                style: small,
                textAlign: pw.TextAlign.center,
              ),
            ),
          ),
      ],
    ),
  );
}

String _dayMonth(DateTime d) => '${d.day}/${d.month}';

String _closing(List<Map> kinds) {
  int count(String source) =>
      [for (final kind in kinds) ...(kind['readings'] as List).cast<Map>()]
          .where((r) => r['source'] == source)
          .length;
  final parts = [
    if (count('document') > 0) '${count('document')} số đo chép từ giấy khám',
    if (count('esp32') > 0)
      '${count('esp32')} số đo từ cảm biến ESP32 chỉ có giá trị tham khảo',
  ];
  return 'Số liệu do người dùng tự đo và nhập tại nhà'
      '${parts.isEmpty ? '' : ', trong đó có ${parts.join(' và ')}'}'
      '. Báo cáo chỉ để theo dõi, không phải kết quả chẩn đoán.';
}
