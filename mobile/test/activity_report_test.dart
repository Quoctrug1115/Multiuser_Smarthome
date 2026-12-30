import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/screens/activity_screen.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/theme/theme_provider.dart';
import 'package:mobile/utils/health_report_pdf.dart';
import 'package:mobile/widgets/health/report_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

JsonMap _event(String device, String source, bool isOn, JsonMap more) => {
  'id': device + source,
  'device_id': 'd1',
  'device': device,
  'room': 'Phòng khách',
  'is_on': isOn,
  'source': source,
  'person': null,
  'rule': null,
  'reason': null,
  'created_at': '2026-12-30T03:00:00Z',
  ...more,
};

JsonMap _report({int readings = 40}) => {
  'from': '2026-10-01T03:00:00Z',
  'to': '2026-12-30T03:00:00Z',
  'profile': {
    'full_name': 'Nguyễn Thị Hường',
    'birth_date': '1950-03-02',
    'age': 76,
    'sex': 'female',
    'height_cm': 152.0,
    'conditions': 'Tăng huyết áp, dị ứng penicillin',
  },
  'kinds': [
    if (readings > 0)
      {
        'kind': 'blood_pressure',
        'limits': {'notice_high': 135.0, 'notice_high2': 85.0},
        'stats': {'avg': 138.4, 'min': 121.0, 'max': 186.0},
        'stats2': {'avg': 82.0, 'min': 70.0, 'max': 121.0},
        'notice': readings - 1,
        'urgent': 1,
        'readings': [
          for (var i = 0; i < readings; i++)
            {
              'value': i == 0 ? 186.0 : 121.0 + (i * 7) % 31,
              'value2': i == 0 ? 121.0 : 70.0 + (i * 5) % 19,
              'source': i == 2 ? 'esp32' : 'manual',
              'level': i == 0 ? 'urgent' : 'notice',
              'measured_at': DateTime.utc(
                2026,
                12,
                30,
              ).subtract(Duration(days: i * 2)).toIso8601String(),
            },
        ],
      },
    if (readings > 0)
      {
        'kind': 'weight',
        'limits': null,
        'stats': {'avg': 51.5, 'min': 51.5, 'max': 51.5},
        'stats2': null,
        'notice': 0,
        'urgent': 0,
        'readings': [
          {
            'value': 51.5,
            'value2': null,
            'source': 'manual',
            'level': null,
            'measured_at': '2026-12-29T03:00:00Z',
          },
        ],
      },
  ],
  'documents': [
    if (readings > 0)
      {
        'examined_on': '2026-12-21',
        'place': 'Bệnh viện Quận 1',
        'conclusion': 'Tăng huyết áp độ 1.\nTái khám sau một tháng.',
      },
  ],
  'medications': [
    if (readings > 0)
      {
        'name': 'Amlodipine',
        'dose': '1 viên 5 mg',
        'note': 'Uống sau ăn sáng',
        'times': ['07:00', '19:00'],
        'days': 127,
        'is_active': true,
        'due': 20,
        'taken': 17,
        'skipped': 1,
        'missed': 2,
      },
  ],
};

void main() {
  Future<void> open(
    WidgetTester tester,
    Widget screen,
    http.Response Function(http.Request) server,
    Future<void> Function() body,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider.value(value: ApiService()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(true),
            home: Scaffold(body: screen),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await body();
    }, () => MockClient((req) async => server(req)));
  }

  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  testWidgets('lịch sử ghi rõ ai hay luật nào, xem thêm và lọc được', (
    tester,
  ) async {
    final asked = <Map<String, String>>[];
    await open(
      tester,
      const ActivityScreen(),
      (req) {
        if (req.url.path.endsWith('/devices')) {
          return json([
            {'id': 'd1', 'name': 'Quạt trần', 'device_type': 'fan'},
            {'id': 'd2', 'name': 'Cảm biến', 'device_type': 'sensor'},
          ]);
        }
        asked.add(req.url.queryParameters);
        return req.url.queryParameters['cursor'] == null
            ? json({
                'items': [
                  _event('Quạt trần', 'automation', true, {
                    'rule': 'Làm mát',
                    'reason': '33.5 > 30',
                  }),
                  _event('Đèn', 'app', true, {'person': 'Mẹ'}),
                ],
                'next': 'trang 2+',
              })
            : json({
                'items': [_event('Đèn bếp', 'button', false, {})],
                'next': null,
              });
      },
      () async {
        expect(find.textContaining('Luật "Làm mát" (33.5 > 30)'), findsOne);
        expect(find.textContaining('Mẹ bấm trên app'), findsOne);
        await tester.tap(find.text('Xem thêm'));
        await tester.pumpAndSettle();
        expect(asked.last['cursor'], 'trang 2+');
        expect(find.text('Đèn bếp, Phòng khách'), findsOne);
        expect(find.text('Quạt trần, Phòng khách'), findsOne);
        expect(find.text('Xem thêm'), findsNothing);

        await tester.tap(find.text('Tất cả thiết bị'));
        await tester.pumpAndSettle();
        expect(find.text('Cảm biến'), findsNothing);
        await tester.tap(find.text('Quạt trần').last);
        await tester.pumpAndSettle();
        expect(asked.last, {'device_id': 'd1'});
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets('không tải được lịch sử thì báo lỗi, có nút thử lại', (
    tester,
  ) async {
    await open(
      tester,
      const ActivityScreen(),
      (_) => json({'error': 'Khách không xem được lịch sử'}, 403),
      () async {
        expect(find.textContaining('Khách không xem được'), findsOne);
        expect(find.text('Thử lại'), findsOne);
      },
    );
  });

  testWidgets('báo cáo tạo ra file PDF, tên file không có tên người', (
    tester,
  ) async {
    Uint8List? bytes;
    String? name;
    String? asked;
    await open(
      tester,
      ReportSheet(
        profile: const {'id': 'p1', 'full_name': 'Nguyễn Thị Hường'},
        share: (b, n) async => (bytes, name) = (b, n),
      ),
      (req) {
        asked = req.url.toString();
        return json(_report());
      },
      () async {
        await tester.tap(find.text('30 ngày'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('90 ngày').last);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Tạo PDF'));
          for (var i = 0; i < 100 && bytes == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        });
        await tester.pump();
        expect(asked, endsWith('/health/profiles/p1/report?days=90'));
        expect(ascii.decode(bytes!.sublist(0, 5)), '%PDF-');
        expect(name, matches(r'^bao-cao-suc-khoe-\d{4}-\d\d-\d\d\.pdf$'));
      },
    );
  });

  test('báo cáo dài và báo cáo trống đều dựng được', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final long = await buildHealthReportPdf(_report(readings: 46));
    expect(long, isNotEmpty);
    expect(await buildHealthReportPdf(_report(readings: 0)), isNotEmpty);
    // Muốn xem tận mắt: PDF_OUT=/tmp/bao-cao.pdf flutter test test/activity_report_test.dart
    final out = Platform.environment['PDF_OUT'];
    if (out != null) File(out).writeAsBytesSync(long);
  });
}
