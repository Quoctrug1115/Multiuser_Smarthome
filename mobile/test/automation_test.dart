import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/models/smarthome_models.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/utils/condition.dart';
import 'package:mobile/utils/scene_format.dart';
import 'package:mobile/widgets/automation/rule_sheet.dart';
import 'package:mobile/widgets/automation/scenes_section.dart';

final _devices = [
  for (final (id, name, type) in [
    ('1', 'Đèn khách', 'light'),
    ('2', 'Quạt trần', 'fan'),
    ('3', 'Cảm biến', 'sensor'),
  ])
    Device.fromJson({'id': id, 'name': name, 'device_type': type}),
];

const _scene = {
  'id': 's1',
  'name': 'Đi ngủ',
  'actions': [
    {'device_id': '1', 'device': 'Đèn khách', 'is_on': true},
    {'device_id': '2', 'device': 'Quạt trần', 'is_on': false},
  ],
};

void main() {
  late List<(String, String, dynamic)> sent;
  setUp(() => sent = []);

  Future<void> open(
    WidgetTester tester,
    Widget screen,
    Future<void> Function() body, {
    List<Object> scenes = const [],
  }) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    http.Response json(Object data, int status) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), status);
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(true),
            home: Scaffold(body: SingleChildScrollView(child: screen)),
          ),
        );
        await tester.pumpAndSettle();
        await body();
        expect(tester.takeException(), isNull);
      },
      () => MockClient((req) async {
        if (req.method == 'GET') return json(scenes, 200);
        sent.add((
          req.method,
          req.url.path.split('/v1').last,
          req.body.isEmpty ? null : jsonDecode(req.body),
        ));
        return json({
          'id': 's1',
          'sent': 1,
          'missed': ['Quạt trần'],
        }, 200);
      }),
    );
  }

  test('ghép câu điều kiện giống câu máy chủ hiểu', () {
    var all = [RuleCondition.of('Chuyển động')];
    expect(metricOptions(const []), isNot(contains(rangeMetric)));
    all = addCondition(all);
    all = [all[0], RuleCondition.of('Ánh sáng')];
    all = [...all, RuleCondition.of(rangeMetric)];
    expect(
      conditionText(all),
      'Chuyển động == 1 và Ánh sáng < 300 và từ 18:00 đến 23:00',
    );
    // Chỉ một điều kiện về giờ trong cả luật
    expect(metricOptions(all), isNot(contains(timeMetric)));
    // Khung giờ không đứng một mình
    all = removeCondition(removeCondition(all, 0), 0);
    expect(conditionText(all), 'Thời gian đạt 18:00');
  });

  test('mẫu và mô tả kịch bản', () {
    expect(templateActions('Đi ngủ', _devices), {'1': false, '2': false});
    expect(templateActions('Về nhà', _devices), {'1': true});
    expect(describeScene(_scene), 'Bật Đèn khách. Tắt Quạt trần.');
    expect(
      describeRun('Đi ngủ', {
        'sent': 0,
        'missed': ['Quạt'],
      }),
      'Chưa gửi được lệnh "Đi ngủ". Mất kết nối: Quạt.',
    );
  });

  testWidgets('tạo kịch bản từ mẫu', (tester) async {
    await open(
      tester,
      ScenesSection(devices: _devices, canEdit: true),
      () async {
        await tester.tap(find.text('Đi ngủ'));
        await tester.pumpAndSettle();
        expect(find.text('Cảm biến'), findsNothing);
        await tester.tap(find.text('Giữ nguyên').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưu kịch bản'));
        await tester.pumpAndSettle();
        expect(sent.single.$1, 'POST');
        expect(sent.single.$2, '/scenes');
        expect(sent.single.$3, {
          'name': 'Đi ngủ',
          'actions': [
            {'device_id': '1', 'is_on': false},
          ],
        });
      },
    );
  });

  testWidgets('chạy báo thiết bị mất kết nối, thành viên không sửa được', (
    tester,
  ) async {
    await open(
      tester,
      ScenesSection(devices: _devices, canEdit: false),
      () async {
        expect(find.byType(PopupMenuButton<String>), findsNothing);
        await tester.tap(find.byTooltip('Chạy Đi ngủ'));
        await tester.pumpAndSettle();
        expect(sent.single.$2, '/scenes/s1/run');
        expect(find.textContaining('Mất kết nối: Quạt trần.'), findsOneWidget);
      },
      scenes: [_scene],
    );
  });

  testWidgets('tạo luật nhiều điều kiện', (tester) async {
    await open(tester, RuleSheet(devices: switchable(_devices)), () async {
      await tester.tap(find.text('Có chuyển động → Bật Đèn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm điều kiện'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhiệt độ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rangeMetric).last);
      await tester.pumpAndSettle();
      expect(
        find.text('Chuyển động == 1 và từ 18:00 đến 23:00'),
        findsOneWidget,
      );
      await tester.tap(find.text('Lưu luật'));
      await tester.pumpAndSettle();
      expect(sent.single.$3, {
        'name': 'Cảnh báo chuyển động PIR',
        'condition_text': 'Chuyển động == 1 và từ 18:00 đến 23:00',
        'action_text': 'Bật Đèn khách (ON)',
      });
    });
  });
}
