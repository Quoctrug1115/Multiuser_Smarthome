import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/models/smarthome_models.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/utils/energy_format.dart';
import 'package:mobile/widgets/energy/budget_card.dart';
import 'package:mobile/widgets/energy/budget_sheet.dart';

Map<String, dynamic> _budget({num? limit, num? forecast, num used = 400000}) =>
    {
      'month': '12/2026',
      'unit_price': 2500,
      'default_unit_price': 2500,
      'monthly_limit': limit,
      'used_kwh': used / 2500,
      'used_cost': used,
      'forecast_cost': forecast,
      'percent': limit == null ? null : used / limit * 100,
      'status': limit == null
          ? 'none'
          : used >= limit
          ? 'over'
          : 'ok',
    };

Future<void> _show(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: buildAppTheme(true),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  test('đọc số tiền và công suất người Việt hay gõ', () {
    expect(parseAmount('500.000'), 500000);
    expect(parseAmount('1,500,000 đ'), 1500000);
    expect(parseAmount('2.536,5'), 2536.5);
    expect(parseAmount('9,5'), 9.5);
    expect(parseAmount('1200.0'), 1200);
    expect(parseAmount(' '), isNull);
    expect(() => parseAmount('500k'), throwsFormatException);
    expect(() => parseAmount('-5'), throwsFormatException);
  });

  test('số điền sẵn vào ô nhập đọc lại vẫn đúng', () {
    for (final n in [2500, 9.5, 0.25, 1500000, 2536.5]) {
      expect(parseAmount(amountInput(n)), n);
    }
    expect(amountInput(null), '');
    expect(formatVnd(1234567.4), '1.234.567 đ');
  });

  test('công suất lấy từ máy chủ, app không tự đoán', () {
    Device device(num? watt) => Device.fromJson({
      'name': 'Điều hòa',
      'device_type': 'ac',
      'power_watt': watt,
    });
    expect(device(850).ratedPowerWatt, 850);
    expect(device(null).ratedPowerWatt, 0);
  });

  testWidgets('nói rõ khi chưa đủ dữ liệu và chưa đặt hạn mức', (tester) async {
    await _show(tester, BudgetCard(budget: _budget()));
    expect(find.text('Chưa đủ dữ liệu'), findsOneWidget);
    expect(find.text('Chưa đặt'), findsOneWidget);
    expect(find.textContaining('không phải cả hóa đơn'), findsOneWidget);
    // Không được sửa thì không có nút
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('báo trước khi có thể vượt và khi đã vượt', (tester) async {
    await _show(
      tester,
      BudgetCard(budget: _budget(limit: 500000, forecast: 600000)),
    );
    expect(find.text('80%'), findsOneWidget);
    expect(find.textContaining('Có thể vượt hạn mức'), findsOneWidget);
    await _show(tester, BudgetCard(budget: _budget(limit: 300000)));
    expect(find.text('Đã vượt hạn mức'), findsOneWidget);
  });

  testWidgets('lưu hạn mức gõ kiểu 500.000', (tester) async {
    http.Request? sent;
    await http.runWithClient(
      () async {
        await _show(tester, BudgetSheet(budget: _budget()));
        await tester.enterText(find.byType(TextField).first, '500.000');
        await tester.tap(find.text('Lưu'));
        await tester.pumpAndSettle();
      },
      () => MockClient((req) async {
        sent = req;
        return http.Response('{}', 200);
      }),
    );
    expect(sent!.method, 'PUT');
    expect(sent!.url.path, endsWith('/energy/budget'));
    expect(jsonDecode(sent!.body), {
      'unit_price': 2500,
      'monthly_limit': 500000,
    });
  });
}
