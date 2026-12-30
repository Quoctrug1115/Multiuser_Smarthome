import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/services/sos_service.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/widgets/sos_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ giả có một việc SOS.
class _Server {
  _Server({this.role = 'Member'});

  final String role;
  bool pressed = false;
  bool offline = false;
  String? handledBy;

  /// Người khác nhận trước ngay lúc mình bấm.
  String? racedBy;
  int sosCalls = 0;

  Future<http.Response> call(http.Request req) async {
    http.Response send(Object? body, [int status = 200]) => http.Response.bytes(
      body == null ? const [] : utf8.encode(jsonEncode(body)),
      status,
      request: req,
    );
    final user = {'id': 'u1', 'role': role, 'name': 'Con'};
    final path = req.url.path.split('/api/v1').last;
    if (path == '/auth/login') return send({'token': 'tok', 'user': user});
    if (path == '/auth/me') return send(user);
    if (offline) throw http.ClientException('mất mạng');
    if (path == '/sos/s1/handle') {
      if (racedBy != null) {
        handledBy = racedBy;
        return send({'error': 'SOS này đã có người nhận'}, 409);
      }
      handledBy = 'Con';
      return send(null, 204);
    }
    if (path != '/sos') return send({'error': path}, 404);
    sosCalls++;
    return send([
      if (pressed)
        {
          'id': 's1',
          'rooms': 'Phòng ngủ bà',
          'created_at': '2026-12-30T02:00:00Z',
          'handled_at': handledBy == null ? null : '2026-12-30T02:01:00Z',
          'handled_by': handledBy,
          'contacts': [
            {
              'profile_name': 'Bà Nội',
              'name': 'Con trai',
              'phone': '0901 234 567',
            },
          ],
        },
    ]);
  }
}

void main() {
  final sos = SosService.instance;

  Future<void> inApp(
    WidgetTester tester,
    _Server server,
    Future<void> Function() body,
  ) => http.runWithClient(() async {
    SharedPreferences.setMockInitialValues({});
    await ApiService().login('con@test.vn', 'x');
    sos.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(true),
        builder: (context, child) => SosHost(child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('Hộp thoại khác')),
            ),
            child: const Text('Mở hộp thoại'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    try {
      await body();
    } finally {
      sos.stop();
      ApiService().logout();
      await tester.pumpWidget(const SizedBox());
    }
  }, () => MockClient(server.call));

  testWidgets('SOS phủ lên cả hộp thoại đang mở, xử lý xong mới đóng được', (
    tester,
  ) async {
    final server = _Server();
    await inApp(tester, server, () async {
      expect(find.byType(SosOverlay), findsNothing);
      await tester.tap(find.text('Mở hộp thoại'));
      await tester.pumpAndSettle();
      expect(find.text('Hộp thoại khác').hitTestable(), findsOneWidget);

      // Không có WebSocket thì lần hỏi định kỳ vẫn thấy
      server.pressed = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(find.text('Có người bấm nút SOS'), findsOneWidget);
      expect(find.text('Phòng ngủ bà'), findsOneWidget);
      expect(find.textContaining('0901 234 567'), findsOneWidget);
      expect(find.text('Hộp thoại khác').hitTestable(), findsNothing);

      server.offline = true;
      await tester.tap(find.text('Tôi đang xử lý'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
      expect(find.text('Có người bấm nút SOS'), findsOneWidget);

      server.offline = false;
      await tester.tap(find.text('Tôi đang xử lý'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Con đang xử lý'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);

      await tester.tap(find.text('Đóng'));
      await tester.pump();
      expect(find.byType(SosOverlay), findsNothing);
      await sos.refresh();
      await tester.pump();
      expect(find.byType(SosOverlay), findsNothing);
    });
  });

  testWidgets('người khác nhận trước thì hiện tên người đó, không báo lỗi', (
    tester,
  ) async {
    final server = _Server()..pressed = true;
    await inApp(tester, server, () async {
      server.racedBy = 'Mẹ';
      await tester.tap(find.text('Tôi đang xử lý'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Mẹ đang xử lý'), findsOneWidget);
    });
  });

  testWidgets('việc đã xử lý trước khi mở app thì không hiện', (tester) async {
    final server = _Server()
      ..pressed = true
      ..handledBy = 'Mẹ';
    await inApp(tester, server, () async {
      expect(server.sosCalls, greaterThan(0));
      expect(find.byType(SosOverlay), findsNothing);
    });
  });

  testWidgets('Khách không hỏi SOS; đăng xuất thì hết hiện', (tester) async {
    final guest = _Server(role: 'Guest')..pressed = true;
    await inApp(tester, guest, () async {
      await tester.pump(const Duration(seconds: 16));
      expect(guest.sosCalls, 0);
      expect(find.byType(SosOverlay), findsNothing);
    });
    final member = _Server()..pressed = true;
    await inApp(tester, member, () async {
      expect(find.byType(SosOverlay), findsOneWidget);
      ApiService().logout();
      await tester.pump();
      expect(find.byType(SosOverlay), findsNothing);
    });
  });

  testWidgets('màn hình nhỏ và chữ lớn không bị tràn', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await inApp(tester, _Server()..pressed = true, () async {
      expect(tester.takeException(), isNull);
      final last = find.textContaining('không tự gọi cấp cứu');
      await tester.ensureVisible(last);
      await tester.pump();
      expect(last.hitTestable(), findsOneWidget);
    });
  });
}
