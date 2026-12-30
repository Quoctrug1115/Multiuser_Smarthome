import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/utils/away_format.dart';
import 'package:mobile/widgets/home/away_card.dart';

void main() {
  late JsonMap server;
  late List<(String, dynamic)> sent;
  late StreamController<void> changes;

  setUp(() {
    sent = [];
    changes = StreamController.broadcast();
    server = {
      'is_on': false,
      'started_at': null,
      'started_by': null,
      'grace_minutes': 5,
      'sensors': [
        {'rooms': 'Phòng khách', 'status': 'ok'},
        {'rooms': 'Bếp', 'status': 'offline'},
      ],
      'settings': {
        'lights': ['l1', 'da-xoa'],
        'lights_from': '18:00',
        'lights_to': '22:30',
        'scene_id': null,
      },
      'scene_run': null,
    };
  });
  tearDown(() => changes.close());

  Future<void> open(
    WidgetTester tester,
    Future<void> Function() body, {
    bool canEdit = true,
  }) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    http.Response json(Object data) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(true),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AwayCard(changes: changes.stream, canEdit: canEdit),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await body();
        expect(tester.takeException(), isNull);
        // Gỡ thẻ để dừng hẹn giờ tải lại
        await tester.pumpWidget(const SizedBox());
      },
      () => MockClient((req) async {
        final path = req.url.path.split('/api/v1').last;
        if (req.method == 'PUT') {
          final data = jsonDecode(req.body);
          sent.add((path, data));
          if (path == '/away') {
            final isOn = data['is_on'] == true;
            server = {
              ...server,
              'is_on': isOn,
              'started_at': isOn ? DateTime.now().toIso8601String() : null,
              'started_by': isOn ? 'Mẹ' : null,
              'scene_run': isOn
                  ? {'name': 'Ra khỏi nhà', 'sent': 2, 'missed': []}
                  : null,
            };
          }
        }
        return json(switch (path) {
          '/devices' => [
            {'id': 'l1', 'name': 'Đèn trần', 'device_type': 'light'},
            {'id': 'l2', 'name': 'Đèn ngủ', 'device_type': 'light'},
            {'id': 'f1', 'name': 'Quạt', 'device_type': 'fan'},
          ],
          '/scenes' => [
            {'id': 's1', 'name': 'Ra khỏi nhà', 'actions': []},
          ],
          _ => server,
        });
      }),
    );
  }

  test('giờ bắt đầu và giờ canh', () {
    final started = DateTime(2026, 12, 28, 8, 10);
    expect(awaySince(started, DateTime(2026, 12, 28, 20)), '08:10');
    expect(awaySince(started, DateTime(2026, 12, 30)), '08:10 ngày 28/12');
    expect(awayArmsAt(started, 5, DateTime(2026, 12, 28, 8, 12)), '08:15');
    expect(awayArmsAt(started, 5, DateTime(2026, 12, 28, 8, 15)), isNull);
  });

  test('không có cảm biến thì nói rõ là không báo được', () {
    final text = awaySensorText([]);
    expect(text.ok, isNull);
    expect(text.problem, contains('chưa có cảm biến'));
  });

  testWidgets('bật rồi tắt, thấy ngay khi máy khác đổi', (tester) async {
    await open(tester, () async {
      expect(find.text('Cảm biến sẵn sàng: Phòng khách.'), findsOneWidget);
      expect(find.text('Không canh được: Bếp (mất kết nối).'), findsOneWidget);
      await tester.tap(find.text('Bật vắng nhà'));
      await tester.pumpAndSettle();
      expect(sent.single.$2, {'is_on': true});
      expect(find.textContaining('Đang vắng nhà từ'), findsOneWidget);
      expect(find.textContaining('Bắt đầu canh lúc'), findsOneWidget);
      expect(find.textContaining('Ra khỏi nhà'), findsOneWidget);

      server = {...server, 'is_on': false, 'scene_run': null};
      changes.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Bật vắng nhà'), findsOneWidget);
      expect(find.textContaining('Ra khỏi nhà'), findsNothing);
    });
  });

  testWidgets('lưu cài đặt, bỏ đèn đã xóa', (tester) async {
    await open(tester, () async {
      await tester.tap(find.byTooltip('Cài đặt vắng nhà'));
      await tester.pumpAndSettle();
      expect(find.text('Quạt'), findsNothing);
      await tester.tap(find.text('Đèn ngủ'));
      await tester.tap(find.text('Không chạy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ra khỏi nhà').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(sent.single.$1, '/away/settings');
      expect(sent.single.$2, {
        'lights': ['l1', 'l2'],
        'lights_from': '18:00',
        'lights_to': '22:30',
        'scene_id': 's1',
      });
      expect(find.text('Cài đặt vắng nhà'), findsNothing);
    });
  });

  testWidgets('thành viên chỉ bật và tắt', (tester) async {
    await open(tester, () async {
      expect(find.text('Bật vắng nhà'), findsOneWidget);
      expect(find.byTooltip('Cài đặt vắng nhà'), findsNothing);
    }, canEdit: false);
  });
}
