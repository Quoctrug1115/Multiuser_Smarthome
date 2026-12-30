import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/screens/health_screen.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/theme/theme_provider.dart';
import 'package:mobile/utils/health_format.dart';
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
  _Server({required this.access, this.rejectWith, this.careSettings});

  final String access;
  final String? rejectWith;
  final JsonMap? careSettings;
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
      '/profiles/p1/trends' => send([
        {
          'kind': 'blood_pressure',
          'direction': 'higher',
          'recent': {'value': 133.0, 'value2': 82.0, 'days': 3},
          'usual': {'value': 122.0, 'value2': 78.0, 'days': 6},
        },
        {
          'kind': 'weight',
          'direction': 'not_enough',
          'recent': {'value': 60.0, 'value2': null, 'days': 1},
          'usual': null,
        },
      ]),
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
      '/profiles/p1/documents' || '/profiles/p1/appointments' => send([]),
      '/profiles/p1/care' => send({
        'settings': careSettings,
        'latest': {
          'last_seen': DateTime.now().toUtc().toIso8601String(),
          'last_motion': '2026-12-30T01:00:00Z',
          'has_motion': true,
          'temperature': 29.5,
          'humidity': null,
        },
        'chips': [
          {'chip_id': 'ABC', 'rooms': 'Phòng ngủ'},
        ],
      }),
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
          'stock': 3.0,
          'per_dose': 0.5,
          'covered_until': '2027-01-02',
          'is_low': true,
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

  testWidgets('xu hướng so với mức thường ngày', (tester) async {
    await open(tester, _Server(access: 'view'), () async {
      expect(find.text('Huyết áp 133/82 mmHg'), findsOneWidget);
      expect(find.text('Thường ngày 122/78 mmHg'), findsOneWidget);
      expect(find.text('Cao hơn thường ngày'), findsOneWidget);
      expect(
        find.textContaining('Chưa đủ số đo để so sánh: Cân nặng.'),
        findsOneWidget,
      );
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

  testWidgets('bật theo dõi cảm biến gửi đúng cài đặt', (tester) async {
    final server = _Server(access: 'manage');
    await open(tester, server, () async {
      await tester.tap(find.text('Bật theo dõi'));
      await tester.pumpAndSettle();
      expect(find.text('Phòng ngủ (ABC)'), findsOneWidget);
      final hours = find.widgetWithText(TextField, 'Sau số giờ');
      await tester.enterText(hours, '');
      await tester.tap(find.text('Lưu cài đặt'));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập số giờ'), findsOneWidget);
      await tester.enterText(hours, '3,5');
      await tester.tap(find.text('Lưu cài đặt'));
      await tester.pumpAndSettle();
      final (method, path, body) = server.writes.single;
      expect((method, path), ('PUT', '/profiles/p1/care'));
      expect((body['chip_id'], body['motion_hours']), ('ABC', 3.5));
      expect((body['active_from'], body['active_to']), ('07:00', '21:00'));
    }, size: const Size(320, 2800));
  });

  testWidgets('người chỉ được xem thấy tình trạng nhưng không đổi được', (
    tester,
  ) async {
    final settings = {
      'chip_id': 'ABC',
      'motion_enabled': true,
      'motion_hours': 4.0,
      'active_from': '07:00',
      'active_to': '21:00',
      'climate_enabled': true,
      'max_temperature': 35.0,
      'max_humidity': 80.0,
    };
    await open(
      tester,
      _Server(access: 'view', careSettings: settings),
      () async {
        expect(find.text('29,5°C'), findsOneWidget);
        expect(find.text('--'), findsOneWidget);
        expect(find.text('Cài đặt theo dõi'), findsNothing);
      },
    );
  });

  testWidgets('chưa bật theo dõi thì người chỉ được xem không thấy mục này', (
    tester,
  ) async {
    await open(tester, _Server(access: 'view'), () async {
      expect(find.text('Theo dõi bằng cảm biến trong nhà'), findsNothing);
    });
  });

  testWidgets('màn hình hẹp 320 không bị tràn', (tester) async {
    await open(
      tester,
      _Server(access: 'manage'),
      () async => expect(tester.takeException(), isNull),
      size: const Size(320, 2800),
    );
  });

  testWidgets('số thuốc còn lại: cộng thêm khi mới mua, đếm lại', (
    tester,
  ) async {
    final server = _Server(access: 'edit');
    Finder field(String label) => find.widgetWithText(TextField, label);
    await open(tester, server, size: const Size(320, 2600), () async {
      await tester.tap(find.text('Quản lý thuốc'));
      await tester.pumpAndSettle();
      expect(find.text('Còn 3 viên, đủ đến 02/01/2027'), findsOne);
      for (final (adding, text, amount) in [
        (true, 'Số viên mới mua', 30.0),
        (false, 'Số viên đang có', 7.5),
      ]) {
        await tester.tap(find.text('Cập nhật số thuốc'));
        await tester.pumpAndSettle();
        if (!adding) await tester.tap(find.text('Đếm lại'));
        await tester.pumpAndSettle();
        await tester.enterText(field(text), formatPills(amount));
        await tester.tap(find.text('Lưu số viên'));
        await tester.pumpAndSettle();
        expect(server.writes.last.$2, '/medications/m1/stock');
        expect(server.writes.last.$3, {
          'mode': adding ? 'add' : 'set',
          'amount': amount,
          'per_dose': 0.5,
        });
      }
    });
  });
}
