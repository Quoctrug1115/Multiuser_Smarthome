import 'dart:math' as math;

/// Một dòng chữ đọc được trên ảnh, kèm vị trí để biết chữ nào nằm cùng hàng.
class PaperLine {
  final String text;
  final double left, top, right, bottom;

  const PaperLine(this.text, this.left, this.top, this.right, this.bottom);

  double get _middle => (top + bottom) / 2;
  double get _height => math.max(bottom - top, 1);
}

/// Những gì tìm được trên giấy khám. Chỉ để điền sẵn: người dùng luôn phải kiểm tra lại.
class ExamPaper {
  final DateTime? examinedOn;
  final String? place;
  final String? conclusion;

  /// Khóa là loại chỉ số; huyết áp có thêm số dưới.
  final Map<String, (double, double?)> values;

  /// Đường huyết trên giấy ghi mg/dL và đã được đổi sang mmol/L.
  final bool glucoseConverted;

  const ExamPaper({
    this.examinedOn,
    this.place,
    this.conclusion,
    this.values = const {},
    this.glucoseConverted = false,
  });
}

const _accents = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
  '2': '₂',
};

final _plainOf = {
  for (final MapEntry(key: plain, value: marked) in _accents.entries)
    for (final c in marked.split('')) c: plain,
};

/// Bỏ dấu và viết thường. Máy hay đọc sai dấu, nên chỉ so khớp phần chữ cái.
/// Mỗi ký tự vẫn là một ký tự, nên vị trí tìm được dùng lại được trên chữ gốc.
String plainText(String text) => text.split('').map((c) {
  final low = c.toLowerCase();
  return _plainOf[low] ?? (low.length == 1 ? low : c);
}).join();

/// Bỏ các dãy chấm hoặc gạch để điền tay, ví dụ "Cân nặng:........58".
String _clean(String text) => text
    .replaceAll(RegExp(r'[.…_·]{2,}|…'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class _Rule {
  final RegExp label;
  final double min, max;

  _Rule(String label, this.min, this.max) : label = RegExp(label);
}

final _pressureLabel = RegExp(r'huyet ap|\bh\.?a\b');
final _rules = {
  'heart_rate': _Rule(
    r'(?<!tim )(?<!dong )(?<!tinh )\bmach\b(?! mau)|nhip tim|tan so tim',
    30,
    220,
  ),
  'spo2': _Rule(r'sp\s?[o0]\s?2|bao hoa oxy', 60, 100),
  'temperature': _Rule(r'nhiet do|than nhiet', 34, 43),
  'weight': _Rule(r'can nang|trong luong', 2, 300),
  'glucose': _Rule(r'glucose|glucoza|duong huyet|duong mau', 1, 700),
};

final _pressure = RegExp(r'(?<!\d)(\d{2,3})\s*[/|\\]\s*(\d{2,3})(?![\d/])');
final _number = RegExp(r'(?<![\d.,/])\d{1,3}(?:\s?[.,]\s?\d{1,2})?(?![\d/])');

/// 1 mmol/L glucose bằng khoảng 18 mg/dL.
const _mgPerMmol = 18.016;

ExamPaper parseExamPaper(List<PaperLine> lines, {required DateTime today}) {
  final cleaned = [
    for (final l in lines)
      if (_clean(l.text).isNotEmpty)
        PaperLine(_clean(l.text), l.left, l.top, l.right, l.bottom),
  ];
  final rows = _rows(cleaned);
  final plainRows = rows.map(plainText).toList();
  final values = <String, (double, double?)>{};
  var converted = false;

  final pressure = _findPressure(plainRows);
  if (pressure != null) values['blood_pressure'] = pressure;

  for (final MapEntry(key: kind, value: rule) in _rules.entries) {
    for (final (i, row) in plainRows.indexed) {
      if (kind == 'glucose' && RegExp(r'nieu|nuoc tieu|hba1c').hasMatch(row)) {
        continue;
      }
      final found = _numberAfter(plainRows, i, rule);
      if (found == null) continue;
      var value = found;
      if (kind == 'glucose') {
        // Không ghi đơn vị thì số lớn chỉ có thể là mg/dL
        if (value > 36 || RegExp(r'mg\s?/\s?d[l1i]').hasMatch(row)) {
          value = (value / _mgPerMmol * 10).round() / 10;
          converted = true;
        }
        if (value < 1 || value > 36) continue;
      }
      values[kind] = (value, null);
      break;
    }
  }

  return ExamPaper(
    examinedOn: _examDate(plainRows, today),
    place: _place(cleaned),
    conclusion: _conclusion(rows, plainRows),
    values: values,
    glucoseConverted: converted,
  );
}

/// Ghép các đoạn chữ nằm ngang nhau thành một hàng, từ trái sang phải.
/// So với đoạn liền trước thay vì cả hàng, để ảnh chụp hơi nghiêng vẫn ghép đúng.
List<String> _rows(List<PaperLine> lines) {
  final rows = <List<PaperLine>>[];
  final sorted = [...lines]..sort((a, b) => a.left.compareTo(b.left));
  for (final line in sorted) {
    List<PaperLine>? best;
    var bestGap = double.infinity;
    for (final row in rows) {
      final last = row.last;
      final gap = (last._middle - line._middle).abs();
      final limit = math.min(last._height, line._height) * 0.6;
      // Chồng lên nhau theo chiều ngang thì là hai hàng sát nhau, không phải một
      final overlap = last.right - line.left;
      if (gap <= limit && gap < bestGap && overlap < line._height) {
        best = row;
        bestGap = gap;
      }
    }
    best == null ? rows.add([line]) : best.add(line);
  }
  double middle(List<PaperLine> row) =>
      row.map((l) => l._middle).reduce((a, b) => a + b) / row.length;
  rows.sort((a, b) => middle(a).compareTo(middle(b)));
  return [for (final row in rows) row.map((l) => l.text).join('  ')];
}

bool _hasLabel(String row) =>
    _pressureLabel.hasMatch(row) ||
    _rules.values.any((r) => r.label.hasMatch(row));

(double, double?)? _findPressure(List<String> rows) {
  (double, double?)? read(String text) {
    for (final m in _pressure.allMatches(text)) {
      final high = double.parse(m[1]!), low = double.parse(m[2]!);
      if (high >= 60 && high <= 260 && low >= 30 && low <= 160 && high > low) {
        return (high, low);
      }
    }
    return null;
  }

  for (final (i, row) in rows.indexed) {
    final label = _pressureLabel.firstMatch(row);
    if (label != null) {
      final found = read(row.substring(label.end));
      if (found != null) return found;
      if (i + 1 < rows.length && !_hasLabel(rows[i + 1])) {
        final below = read(rows[i + 1]);
        if (below != null) return below;
      }
    } else if (row.contains('mmhg')) {
      final found = read(row);
      if (found != null) return found;
    }
  }
  return null;
}

/// Số hợp lý đầu tiên sau nhãn, dừng trước nhãn kế tiếp trong cùng hàng.
/// Hàng không có số thì xem hàng ngay bên dưới.
double? _numberAfter(List<String> rows, int index, _Rule rule) {
  double? read(String text) {
    for (final m in _number.allMatches(text)) {
      final value = double.parse(
        m[0]!.replaceAll(' ', '').replaceAll(',', '.'),
      );
      if (value >= rule.min && value <= rule.max) return value;
    }
    return null;
  }

  final row = rows[index];
  final label = rule.label.firstMatch(row);
  if (label == null) return null;
  var after = row.substring(label.end);
  final nextLabels = [
    _pressureLabel,
    for (final other in _rules.values)
      if (other != rule) other.label,
  ].map((l) => l.firstMatch(after)?.start).whereType<int>();
  if (nextLabels.isNotEmpty) {
    after = after.substring(0, nextLabels.reduce(math.min));
  }
  final found = read(after);
  if (found != null) return found;
  if (RegExp(r'\d').hasMatch(after) || index + 1 >= rows.length) return null;
  return _hasLabel(rows[index + 1]) ? null : read(rows[index + 1]);
}

final _dates = [
  RegExp(r'ngay\s*(\d{1,2})\s*thang\s*(\d{1,2})\s*nam\s*(\d{4})'),
  RegExp(r'(?<!\d)(\d{1,2})\s*[/.\-]\s*(\d{1,2})\s*[/.\-]\s*(\d{4})(?!\d)'),
];
final _otherDates = RegExp(
  r'sinh|cccd|cmnd|can cuoc|ho chieu|cap ngay|han su dung|het han|tai kham|hen kham',
);

/// Ngày gần đây nhất trên giấy, bỏ ngày sinh, ngày cấp giấy tờ và ngày hẹn.
DateTime? _examDate(List<String> rows, DateTime today) {
  DateTime? latest;
  for (final row in rows) {
    for (final pattern in _dates) {
      for (final m in pattern.allMatches(row)) {
        // Hai ngày khác nhau hay nằm cùng hàng, nên chỉ xét chữ ngay trước ngày này
        final before = row.substring(math.max(0, m.start - 20), m.start);
        if (_otherDates.hasMatch(before)) continue;
        final [day, month, year] = [
          for (final g in [1, 2, 3]) int.parse(m[g]!),
        ];
        final date = DateTime(year, month, day);
        final isReal = date.day == day && date.month == month;
        if (!isReal || year < 2000 || date.isAfter(today)) continue;
        if (latest == null || date.isAfter(latest)) latest = date;
      }
    }
  }
  return latest;
}

/// Tìm theo từng đoạn chứ không theo hàng: bên phải tên bệnh viện thường là quốc hiệu.
String? _place(List<PaperLine> lines) {
  final pattern = RegExp(
    r'benh vien|phong kham|trung tam y te|tram y te|phong xet nghiem',
  );
  final sorted = [...lines]..sort((a, b) => a.top.compareTo(b.top));
  for (final line in sorted) {
    final match = pattern.firstMatch(plainText(line.text));
    if (match == null) continue;
    final text = line.text.substring(match.start).trim();
    // Chỉ có "Phòng khám" mà không có tên thì không giúp được gì
    if (text.length > match.end - match.start + 2) return _cut(text, 200);
  }
  return null;
}

String? _conclusion(List<String> rows, List<String> plainRows) {
  final signers = RegExp(r'(nguoi|bac si|bac sy|bs\.?)\s*ket luan');
  final end = RegExp(
    r'ngay\s*\d|ky ten|ky,|ho ten|bac si|bac sy|nguoi ket luan|thu truong|loi dan|\bbs\b',
  );
  for (final label in [
    RegExp(r'ket luan( benh| chung)?'),
    RegExp(r'chan doan( xac dinh)?'),
  ]) {
    for (final (i, row) in plainRows.indexed) {
      final match = label.firstMatch(row);
      if (match == null || signers.hasMatch(row)) continue;
      final parts = [
        rows[i].substring(match.end).replaceFirst(RegExp(r'^[\s:.\-]+'), ''),
      ];
      for (var j = i + 1; j < rows.length && j <= i + 4; j++) {
        if (end.hasMatch(plainRows[j])) break;
        parts.add(rows[j]);
      }
      final text = parts.where((p) => p.isNotEmpty).join('\n').trim();
      if (text.length > 1) return _cut(text, 2000);
    }
  }
  return null;
}

String _cut(String text, int max) =>
    text.length <= max ? text : text.substring(0, max);
