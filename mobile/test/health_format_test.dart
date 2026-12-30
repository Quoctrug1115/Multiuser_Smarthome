import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/health_format.dart';

void main() {
  test('đọc số có dấu phẩy hoặc dấu chấm', () {
    expect(parseHealthNumber('37,5'), 37.5);
    expect(parseHealthNumber(' 37.5 '), 37.5);
    expect(parseHealthNumber('  '), isNull);
    expect(() => parseHealthNumber('abc'), throwsFormatException);
    expect(() => parseHealthNumber('NaN'), throwsFormatException);
  });

  test('đọc ngày sinh kiểu Việt Nam', () {
    expect(parseHealthBirthDate('2/3/1950'), '1950-03-02');
    expect(parseHealthBirthDate('25-12-1960'), '1960-12-25');
    for (final bad in ['31/2/1990', '1960-12-25', '25/12/60', '25/12', '']) {
      expect(
        () => parseHealthBirthDate(bad),
        throwsFormatException,
        reason: bad,
      );
    }
  });

  test('hiện số đo theo cách viết Việt Nam', () {
    expect(formatHealthReading({'value': 36.8, 'value2': null}), '36,8');
    expect(formatHealthReading({'value': 120.0, 'value2': 80}), '120/80');
    expect(formatHealthReading({'value': 100, 'value2': null}), '100');
  });

  test('số thuốc còn lại', () {
    String? text(num? stock, {String? until, bool active = true}) =>
        medicationStockText({
          'stock': stock,
          'per_dose': 1.0,
          'covered_until': until,
          'is_active': active,
        });
    expect(text(null), null);
    expect(
      text(12.25, until: '2027-01-05'),
      'Còn 12,25 viên, đủ đến 05/01/2027',
    );
    expect(text(0.5), 'Còn 0,5 viên, không đủ cho lần uống tới');
    expect(text(900.0), 'Còn 900 viên, đủ hơn một năm');
    expect(text(30, active: false), 'Còn 30 viên');
  });
}
