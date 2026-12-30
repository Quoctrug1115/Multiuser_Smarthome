import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/exam_paper.dart';

/// Dựng trang giấy từ các ô chữ: mỗi hàng là danh sách (x, chữ), hàng cách nhau 30.
/// [slope] là độ nghiêng khi chụp lệch tay.
List<PaperLine> _page(List<List<(double, String)>> rows, {double slope = 0}) =>
    [
      for (final (i, row) in rows.indexed)
        for (final (x, text) in row)
          PaperLine(
            text,
            x,
            i * 30.0 + x * slope,
            x + text.length * 9,
            i * 30.0 + 20 + x * slope,
          ),
    ];

final _today = DateTime(2026, 12, 30);
ExamPaper _parse(List<PaperLine> page) => parseExamPaper(page, today: _today);

void main() {
  final form = [
    [(0.0, 'SỞ Y TẾ TP. HỒ CHÍ MINH'), (500.0, 'CỘNG HÒA XÃ HỘI CHỦ NGHĨA')],
    [(0.0, 'BỆNH VIỆN QUẬN 1'), (500.0, 'Độc lập - Tự do - Hạnh phúc')],
    [(200.0, 'GIẤY KHÁM SỨC KHỎE')],
    [(0.0, 'Ngày sinh: 02/03/1950'), (400.0, 'Giới: Nữ')],
    [(0.0, 'Số CCCD: 079150000000 cấp ngày 10/08/2022')],
    [(0.0, 'Tiền sử: bệnh tim mạch từ năm 2015')],
    [
      (0.0, 'Chiều cao:.....152 cm'),
      (300.0, 'Cân nặng:.......58,5 kg'),
      (600.0, 'BMI: 25.3'),
    ],
    [
      (0.0, 'Mạch: 78 lần/phút'),
      (300.0, 'Huyết áp: 145 / 92 mmHg'),
      (600.0, 'Nhiệt độ: 36, 8 °C'),
    ],
    [(0.0, 'SpO₂: 97 %')],
    [(0.0, 'III. KẾT LUẬN')],
    [(0.0, 'Tăng huyết áp độ 1. Đủ sức khỏe loại III.')],
    [(500.0, 'Ngày 21 tháng 12 năm 2026')],
    [(500.0, 'NGƯỜI KẾT LUẬN')],
    [(0.0, 'Hẹn khám lại ngày 21/01/2027')],
  ];

  test('đọc đủ giấy khám sức khỏe', () {
    final p = _parse(_page(form));
    expect(p.values, {
      'blood_pressure': (145.0, 92.0),
      'heart_rate': (78.0, null),
      'spo2': (97.0, null),
      'temperature': (36.8, null),
      'weight': (58.5, null),
    });
    expect(p.examinedOn, DateTime(2026, 12, 21));
    expect(p.place, 'BỆNH VIỆN QUẬN 1');
    expect(p.conclusion, 'Tăng huyết áp độ 1. Đủ sức khỏe loại III.');
    expect(p.followUpOn, DateTime(2027, 1, 21));
  });

  test('các cách ghi ngày tái khám', () {
    const signed = [(0.0, 'Ngày 31 tháng 12 năm 2026')];
    final cases = <String, DateTime?>{
      'Tái khám ngày 10/01/2027': DateTime(2027, 1, 10),
      'Hẹn tái khám: ngày 10 tháng 01 năm 2027': DateTime(2027, 1, 10),
      'Khám lại 10-1-2027, mang theo giấy này': DateTime(2027, 1, 10),
      'Tái khám sau 2 tuần hoặc khi có bất thường': DateTime(2027, 1, 14),
      'Tái khám sau 01 tháng': DateTime(2027, 1, 31),
      'Tái khám sau 2 tháng': DateTime(2027, 2, 28),
      'Hẹn khám lại 10 ngày sau': DateTime(2027, 1, 10),
      // Không rõ hoặc không hợp lý thì để trống, không đoán
      'Tái khám sau 2-3 tuần': null,
      'Tái khám 2 - 3 tuần sau': null,
      'Tái khám ngày 10/01': null,
      'Tái khám ngày 31/02/2027': null,
      'Tái khám ngày 10/01/2017': null,
      'Tái khám ngày 10/01/2072': null,
      'Tái khám ngay khi sốt cao': null,
      'Lý do: tái khám. Uống thuốc trong 30 ngày': null,
    };
    for (final MapEntry(key: row, value: day) in cases.entries) {
      final p = parseExamPaper(
        _page([
          [(0, row)],
          signed,
        ]),
        today: DateTime(2026, 12, 31, 9),
      );
      expect(p.followUpOn, day, reason: row);
      expect(p.examinedOn, DateTime(2026, 12, 31), reason: row);
    }
  });

  test('ngày hẹn nằm ở hàng dưới, không nhầm với hạn thẻ', () {
    List<PaperLine> page(String below) => _page([
      [(0, 'Ngày khám: 21/12/2026')],
      [(0, 'Hẹn tái khám:')],
      [(0, below)],
    ]);
    expect(_parse(page('Ngày 05/01/2027')).followUpOn, DateTime(2027, 1, 5));
    expect(_parse(page('Hạn sử dụng thẻ: 31/12/2027')).followUpOn, isNull);
  });

  test('giấy cũ có ngày hẹn đã qua thì để trống', () {
    final p = _parse(
      _page([
        [(0, 'Ngày khám: 21/10/2026')],
        [(0, 'Tái khám sau 1 tháng')],
      ]),
    );
    expect((p.examinedOn, p.followUpOn), (DateTime(2026, 10, 21), null));
  });

  test('ảnh hơi nghiêng và mất dấu vẫn ra cùng kết quả', () {
    final p = _parse([
      for (final l in _page(form, slope: 0.035))
        PaperLine(plainText(l.text), l.left, l.top, l.right, l.bottom),
    ]);
    expect(p.values.length, 5);
    expect(p.values['blood_pressure'], (145.0, 92.0));
    expect(p.examinedOn, DateTime(2026, 12, 21));
  });

  test(
    'phiếu xét nghiệm dạng bảng: lấy kết quả, không lấy khoảng tham chiếu',
    () {
      final p = _parse(
        _page([
          [(0, 'PHÒNG KHÁM ĐA KHOA AN BÌNH')],
          [
            (0, 'Tên xét nghiệm'),
            (350, 'Kết quả'),
            (480, 'Tham chiếu'),
            (640, 'Đơn vị'),
          ],
          [
            (0, 'Định lượng Glucose [Máu]'),
            (350, '7.2'),
            (480, '3.9 - 6.4'),
            (640, 'mmol/L'),
          ],
          [(0, 'HbA1c'), (350, '6.8'), (480, '4 - 6'), (640, '%')],
          [(0, 'Glucose niệu'), (350, '5.5'), (640, 'mmol/L')],
          [(0, 'Ngày lấy mẫu: 05-11-2026')],
        ]),
      );
      expect(p.values, {'glucose': (7.2, null)});
      expect(p.glucoseConverted, isFalse);
      expect(p.examinedOn, DateTime(2026, 11, 5));
    },
  );

  test('đường huyết mg/dL được đổi sang mmol/L', () {
    for (final row in ['Glucose: 126 mg/dL', 'Đường huyết 126']) {
      final p = _parse(
        _page([
          [(0, row)],
        ]),
      );
      expect(p.values['glucose'], (7.0, null), reason: row);
      expect(p.glucoseConverted, isTrue);
    }
  });

  test('số nằm ở hàng dưới nhãn', () {
    final p = _parse(
      _page([
        [(0, 'Huyết áp')],
        [(0, '118/76 mmHg')],
        [(0, 'Cân nặng')],
        [(0, '61 kg')],
      ]),
    );
    expect(p.values, {'blood_pressure': (118.0, 76.0), 'weight': (61.0, null)});
  });

  test('ngày hẹn, ngày sinh nằm cùng hàng với ngày khám', () {
    for (final row in [
      [
        (0.0, 'Hẹn tái khám ngày 10/12/2026'),
        (500.0, 'Hà Nội, ngày 03 tháng 12 năm 2026'),
      ],
      [(0.0, 'Ngày sinh: 02/03/2010'), (400.0, 'Ngày khám: 03/12/2026')],
    ]) {
      expect(_parse(_page([row])).examinedOn, DateTime(2026, 12, 3));
    }
  });

  test('số vô lý, ngày không có thật hoặc ở tương lai thì bỏ qua', () {
    final p = _parse(
      _page([
        [(0, 'Huyết áp: 80/120'), (300, 'Mạch: 7')],
        [(0, 'Nhiệt độ: 368')],
        [(0, 'Ngày 31/02/2026, ngày 05/01/2027')],
      ]),
    );
    expect(p.values, isEmpty);
    expect(p.examinedOn, isNull);
  });

  test('giấy trắng hoặc chữ không liên quan', () {
    expect(_parse([]).values, isEmpty);
    final p = _parse(
      _page([
        [(0, 'Hóa đơn tiền điện 12/2026: 450.000 đ')],
      ]),
    );
    expect(
      (p.values.isEmpty, p.examinedOn, p.place, p.conclusion),
      (true, null, null, null),
    );
  });
}
