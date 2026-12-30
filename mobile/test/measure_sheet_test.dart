import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/widgets/health/measure_sheet.dart';

/// Máy chủ giả: trả lần lượt [states] cho mỗi lần hỏi, hết thì lặp lại cái cuối.
class _Server {
  _Server(this.states, {this.startError, this.hasChip = true});

  final List<Map<String, Object?>> states;
  final String? startError;
  final bool hasChip;
  final writes = <String>[];
  int _polls = 0;

  Future<http.Response> call(http.Request req) async {
    http.Response send(Object body, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    final path = req.url.path.split('/health').last;
    if (req.method != 'GET') {
      writes.add('${req.method} $path');
      if (path.endsWith('/save') || req.method == 'DELETE') {
        return http.Response('', 204);
      }
      return startError == null
          ? send({'id': 's1'}, 201)
          : send({'error': startError}, 409);
    }
    if (path == '/profiles/p1/care') {
      return send({
        'settings': null,
        'latest': null,
        'chips': [
          if (hasChip) {'chip_id': 'ABC', 'rooms': 'Phòng ngủ'},
        ],
      });
    }
    final state = states[_polls.clamp(0, states.length - 1)];
    _polls++;
    return send(state);
  }
}

const _done = {
  'phase': 'done',
  'progress': 100,
  'simulated': true,
  'error': null,
  'values': [
    {'kind': 'heart_rate', 'value': 72.0},
    {'kind': 'spo2', 'value': 98.0},
    {'kind': 'skin_temperature', 'value': 34.2},
  ],
};

void main() {
  var saved = 0;

  Future<void> open(
    WidgetTester tester,
    _Server server,
    Future<void> Function() body,
  ) async {
    saved = 0;
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(true),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => MeasureSheet(
                  profile: const {'id': 'p1', 'full_name': 'Bà Nội'},
                  onSaved: () => saved++,
                ),
              ),
              child: const Text('Mở'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      await body();
    }, () => MockClient(server.call));
  }

  /// Chờ một lần hỏi máy chủ.
  Future<void> poll(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('đo xong phải bấm lưu mới lưu, số mẫu ghi rõ giả lập', (
    tester,
  ) async {
    final server = _Server([
      {'phase': 'waiting_finger', 'progress': 0},
      {'phase': 'measuring', 'progress': 45},
      _done,
    ]);
    await open(tester, server, () async {
      expect(find.text('Phòng ngủ (ABC)'), findsOneWidget);
      await tester.tap(find.text('Bắt đầu đo'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Đang gọi máy đo...'), findsOneWidget);
      await poll(tester);
      expect(find.textContaining('Đặt nhẹ đầu ngón tay'), findsOneWidget);
      await poll(tester);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.45);
      await poll(tester);
      expect(find.textContaining('Giả lập'), findsOneWidget);
      expect(find.textContaining('34,2'), findsOneWidget);
      expect(server.writes, ['POST /profiles/p1/measure']);

      await tester.tap(find.text('Lưu kết quả'));
      await tester.pumpAndSettle();
      expect(server.writes.last, 'POST /measure/s1/save');
      expect(saved, 1);
      expect(find.byType(MeasureSheet), findsNothing);
      expect(server.writes, hasLength(2), reason: 'lưu rồi thì không hủy nữa');
    });
  });

  testWidgets('dừng giữa chừng thì báo máy đo dừng', (tester) async {
    final server = _Server([
      {'phase': 'measuring', 'progress': 10},
    ]);
    await open(tester, server, () async {
      await tester.tap(find.text('Bắt đầu đo'));
      await tester.pump(const Duration(milliseconds: 300));
      await poll(tester);
      await tester.tap(find.text('Dừng đo'));
      await tester.pumpAndSettle();
      expect(server.writes.last, 'DELETE /measure/s1');
      expect(saved, 0);
    });
  });

  testWidgets('đo hỏng thì báo lý do và đo lại được', (tester) async {
    final server = _Server([
      {'phase': 'failed', 'progress': 0, 'error': 'Ngón tay rời quá sớm'},
    ]);
    await open(tester, server, () async {
      await tester.tap(find.text('Bắt đầu đo'));
      await tester.pump(const Duration(milliseconds: 300));
      await poll(tester);
      expect(find.text('Ngón tay rời quá sớm'), findsOneWidget);
      expect(find.text('Lưu kết quả'), findsNothing);
      await tester.tap(find.text('Đo lại'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ngón tay rời quá sớm'), findsNothing);
      expect(
        server.writes.where((w) => w == 'POST /profiles/p1/measure'),
        hasLength(2),
      );
      await tester.tap(find.text('Dừng đo'));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('máy đo bận thì báo và cho thử lại', (tester) async {
    final server = _Server(const [], startError: 'Máy đo đang bận');
    await open(tester, server, () async {
      await tester.tap(find.text('Bắt đầu đo'));
      await tester.pumpAndSettle();
      expect(find.text('Máy đo đang bận'), findsOneWidget);
      expect(find.text('Bắt đầu đo'), findsOneWidget);
    });
  });

  testWidgets('nhà chưa có ESP32 thì không có nút đo', (tester) async {
    await open(tester, _Server(const [], hasChip: false), () async {
      expect(find.textContaining('chưa có ESP32'), findsOneWidget);
      expect(find.text('Bắt đầu đo'), findsNothing);
    });
  });
}
