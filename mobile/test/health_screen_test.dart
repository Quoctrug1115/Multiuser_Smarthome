import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/screens/health_screen.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/theme/theme_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

JsonMap _reading(num value, num value2, String level) => {
  'id': 'r1',
  'kind': 'blood_pressure',
  'value': value,
  'value2': value2,
  'note': null,
  'source': 'manual',
  'measured_at': DateTime.now().toUtc().toIso8601String(),
  'level': level,
};

/// Máy chủ giả: một hồ sơ, một số đo. Ghi lại các yêu cầu thay đổi dữ liệu.
class _Server {
  _Server({required this.access, this.rejectWith});

  final String access;
  final String? rejectWith;
  final writes = <(String, String, dynamic)>[];

  Future<http.Response> call(http.Request req) async {
    http.Response send(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      request: req,
    );
    final path = req.url.path.split('/health').last;
    if (req.method != 'GET') {
      writes.add((
        req.method,
        path,
        req.body.isEmpty ? null : jsonDecode(req.body),
      ));
      return rejectWith != null
          ? send({'error': rejectWith!}, 400)
          : send({'id': 'x'}, 201);
    }
    return switch (path) {
      '/profiles' => send([
        {
          'id': 'p1',
          'full_name': 'Bà Nội',
          'birth_date': '1950-03-02',
          'age': 76,
          'sex': 'female',
          'height_cm': 152.0,
          'conditions': 'Tăng huyết áp',
          'emergency_name': null,
          'emergency_phone': '0901 234 567',
          'is_mine': false,
          'has_account': false,
          'access': access,
          'open_alerts': 1,
          'latest': {'blood_pressure': _reading(186, 121, 'urgent')},
        },
      ]),
      '/alerts' => send([
        {
          'id': 'a1',
          'profile_id': 'p1',
          'profile_name': 'Bà Nội',
          'kind': 'blood_pressure',
          'severity': 'urgent',
          'message': 'Huyết áp 186/121 mmHg',
          'created_at': '2026-12-30T01:00:00Z',
          'acked_at': null,
          'acked_by': null,
        },
      ]),
      '/profiles/p1/readings' => send([_reading(186, 121, 'urgent')]),
      '/profiles/p1/thresholds' => send([
        {
          'kind': 'blood_pressure',
          'is_custom': false,
          'limits': {'notice_high': 135.0, 'notice_high2': 85.0},
        },
      ]),
      '/profiles/p1/doses' => send([
        {
          'medication_id': 'm1',
          'name': 'Amlodipine',
          'dose': '1 viên',
          'note': null,
          'due_at': '2026-12-30T00:00:00Z',
          'status': 'due',
          'marked_at': null,
          'marked_by': null,
        },
      ]),
      '/profiles/p1/medications' => send([
        {
          'id': 'm1',
          'name': 'Amlodipine',
          'dose': '1 viên',
          'note': null,
          'times': ['07:00', '19:00'],
          'days': 21,
          'light_device_id': null,
          'is_active': true,
        },
      ]),
      _ => send({'error': 'không có'}, 404),
    };
  }
}

void main() {
  int? badge;

  Future<void> open(
    WidgetTester tester,
    _Server server,
    Future<void> Function() body, {
    Size size = const Size(390, 2400),
  }) async {
    SharedPreferences.setMockInitialValues({
      'session_token': 'tok',
      'session_user': jsonEncode({'id': 'u1', 'role': 'Member'}),
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await ApiService().restoreSession();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ApiService>.value(value: ApiService()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(true),
            home: HealthScreen(onOpenAlerts: (n) => badge = n),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await body();
    }, () => MockClient(server.call));
  }

  testWidgets('người chỉ được xem không có nút sửa', (tester) async {
    await open(tester, _Server(access: 'view'), () async {
      expect(find.text('Bà Nội'), findsOneWidget);
      expect(find.text('Mức khẩn'), findsWidgets);
      expect(find.text('Nhập số đo'), findsNothing);
      expect(find.text('Chia sẻ'), findsNothing);
      expect(find.byTooltip('Xóa số đo'), findsNothing);
      expect(badge, 1);
    });
  });

  testWidgets('nhập số đo gửi đúng dữ liệu', (tester) async {
    final server = _Server(access: 'edit');
    await open(tester, server, () async {
      await tester.tap(find.text('Nhập số đo'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);

      await tester.enterText(fields.at(0), 'abc');
      await tester.enterText(fields.at(1), '80');
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('không phải là số'), findsOneWidget);
      expect(server.writes, isEmpty);

      await tester.enterText(fields.at(0), '120,5');
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      final (method, path, body) = server.writes.single;
      expect((method, path), ('POST', '/profiles/p1/readings'));
      expect(body['kind'], 'blood_pressure');
      expect((body['value'], body['value2']), (120.5, 80));
      expect(find.text('Lưu số đo'), findsNothing);
    });
  });

  testWidgets('máy chủ từ chối thì biểu mẫu vẫn mở và báo lý do', (
    tester,
  ) async {
    final server = _Server(access: 'edit', rejectWith: 'Số dưới phải nhỏ hơn');
    await open(tester, server, () async {
      await tester.tap(find.text('Nhập số đo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '80');
      await tester.enterText(find.byType(TextField).at(1), '120');
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(find.text('Số dưới phải nhỏ hơn'), findsOneWidget);
      expect(find.text('Lưu số đo'), findsOneWidget);
    });
  });

  testWidgets('xóa hồ sơ phải xác nhận trước', (tester) async {
    final server = _Server(access: 'manage');
    await open(tester, server, () async {
      await tester.tap(find.byTooltip('Thao tác khác'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa hồ sơ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(server.writes, isEmpty);
    });
  });

  testWidgets('xác nhận đã uống gửi đúng lần uống', (tester) async {
    final server = _Server(access: 'edit');
    await open(tester, server, () async {
      expect(find.text('Đến giờ uống'), findsOneWidget);
      await tester.tap(find.text('Đã uống'));
      await tester.pumpAndSettle();
      final (method, path, body) = server.writes.single;
      expect((method, path), ('POST', '/medications/m1/doses'));
      expect(body, {'due_at': '2026-12-30T00:00:00Z', 'status': 'taken'});
    });
  });

  testWidgets('người chỉ được xem không xác nhận hay sửa thuốc được', (
    tester,
  ) async {
    await open(tester, _Server(access: 'view'), () async {
      expect(find.textContaining('Amlodipine'), findsOneWidget);
      expect(find.text('Đã uống'), findsNothing);
      await tester.tap(find.text('Xem lịch thuốc'));
      await tester.pumpAndSettle();
      expect(find.textContaining('T2, T4, T6'), findsOneWidget);
      expect(find.text('Thêm thuốc'), findsNothing);
      expect(find.byTooltip('Sửa Amlodipine'), findsNothing);
    });
  });

  testWidgets('sửa thuốc giữ nguyên phần không đổi', (tester) async {
    final server = _Server(access: 'edit');
    await open(tester, server, () async {
      await tester.tap(find.text('Quản lý thuốc'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sửa Amlodipine'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'CN'));
      await tester.tap(find.byTooltip('Bỏ giờ 19:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thuốc'));
      await tester.pumpAndSettle();
      final (method, path, body) = server.writes.single;
      expect((method, path), ('PUT', '/medications/m1'));
      expect(body['name'], 'Amlodipine');
      expect(body['times'], ['07:00']);
      expect(body['days'], 21 + 64);
    }, size: const Size(320, 2800));
  });

  testWidgets('màn hình hẹp 320 không bị tràn', (tester) async {
    await open(
      tester,
      _Server(access: 'manage'),
      () async => expect(tester.takeException(), isNull),
      size: const Size(320, 2800),
    );
  });
}
