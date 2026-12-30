import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/utils/exam_paper.dart';
import 'package:mobile/widgets/health/documents_section.dart';
import 'package:mobile/widgets/health/exam_paper_sheet.dart';
import 'package:mobile/widgets/health/health_sheet.dart';

/// Ảnh PNG 1x1 hợp lệ.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

const _profile = {'id': 'p1', 'full_name': 'Bà Nội', 'access': 'manage'};

void main() {
  late List<(String, String, dynamic)> sent;
  setUp(() => sent = []);

  Future<void> open(
    WidgetTester tester,
    Widget Function(BuildContext) screen,
    Future<void> Function() body, {
    Object documents = const [],
    int width = 390,
  }) async {
    tester.view.physicalSize = Size(width.toDouble(), 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    http.Response json(Object data, int status) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), status);
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(true),
            home: Scaffold(body: Builder(builder: screen)),
          ),
        );
        await tester.pumpAndSettle();
        await body();
        expect(tester.takeException(), isNull);
      },
      () => MockClient((req) async {
        if (req.method != 'GET') {
          final body = req.body.isEmpty ? null : jsonDecode(req.body);
          sent.add((req.method, req.url.path.split('/health').last, body));
          return json({'id': 'd1'}, 201);
        }
        return req.url.path.endsWith('/image')
            ? http.Response.bytes(_png, 200)
            : json(documents, 200);
      }),
    );
  }

  Widget scanButton(
    BuildContext context, {
    Future<List<PaperLine>> Function(String)? read,
  }) => TextButton(
    onPressed: () => showHealthSheet(
      context,
      ExamPaperSheet(
        profile: _profile,
        pick: (_) async => XFile.fromData(_png, path: '/khong-co/anh.png'),
        read: read,
      ),
    ),
    child: const Text('mở'),
  );

  Future<void> scan(WidgetTester tester) async {
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Chụp giấy khám'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  for (final (platform, kept) in [
    (TargetPlatform.linux, true),
    (TargetPlatform.android, false),
  ]) {
    testWidgets('ảnh vừa chọn trên ${platform.name}: giữ lại = $kept', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('giay_kham');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/goc.png')..writeAsBytesSync(_png);
      debugDefaultTargetPlatformOverride = platform;
      try {
        await open(
          tester,
          (c) => TextButton(
            onPressed: () => showHealthSheet(
              c,
              ExamPaperSheet(
                profile: _profile,
                pick: (_) async => XFile(photo.path),
                read: (_) async => const [],
              ),
            ),
            child: const Text('mở'),
          ),
          () async {
            await tester.tap(find.text('mở'));
            await tester.pumpAndSettle();
            expect(find.text('Chụp giấy khám'), kept ? findsNothing : findsOne);
            await tester.runAsync(() async {
              await tester.tap(find.text('Chọn ảnh có sẵn'));
              await Future<void>.delayed(const Duration(milliseconds: 300));
            });
            await tester.pumpAndSettle();
            expect(find.text('Chọn ngày khám'), findsOne);
            expect(photo.existsSync(), kept);
          },
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('đọc sẵn, cho sửa rồi mới lưu đúng những ô có số', (
    tester,
  ) async {
    await open(
      tester,
      (c) => scanButton(
        c,
        read: (_) async => const [
          PaperLine('BỆNH VIỆN QUẬN 1', 0, 0, 200, 20),
          PaperLine('Huyết áp: 145/92 mmHg', 0, 30, 200, 50),
          PaperLine('Cân nặng: 53,5 kg', 0, 60, 200, 80),
          PaperLine('Kết luận: Tăng huyết áp', 0, 90, 200, 110),
          PaperLine('Ngày 21 tháng 12 năm 2025', 0, 120, 200, 140),
        ],
      ),
      () async {
        await scan(tester);
        expect(find.textContaining('Đọc được 2 chỉ số'), findsOne);
        expect(find.text('Ngày khám: 21/12/2025'), findsOne);
        // Máy đọc nhầm 58 thành 53, người dùng sửa lại
        await tester.enterText(field('Cân nặng (kg)'), '58,5');
        await tester.tap(find.text('Lưu giấy khám'));
        await tester.pumpAndSettle();
        final (method, path, body) = sent.single;
        expect((method, path), ('POST', '/profiles/p1/documents'));
        expect(body, {
          'examined_on': '2025-12-21',
          'place': 'BỆNH VIỆN QUẬN 1',
          'conclusion': 'Tăng huyết áp',
          'image': base64Encode(_png),
          'readings': [
            {'kind': 'blood_pressure', 'value': 145.0, 'value2': 92.0},
            {'kind': 'weight', 'value': 58.5, 'value2': null},
          ],
        });
        expect(find.text('Lưu giấy khám'), findsNothing);
      },
    );
  });

  testWidgets('không đọc được chữ thì vẫn nhập tay được, thiếu ngày thì báo', (
    tester,
  ) async {
    await open(
      tester,
      (c) => scanButton(c, read: (_) => throw StateError('ảnh mờ')),
      width: 320,
      () async {
        await scan(tester);
        expect(find.textContaining('Không đọc được chữ trên ảnh'), findsOne);
        await tester.enterText(field('Huyết áp, số trên (mmHg)'), '120');
        await tester.tap(find.text('Lưu giấy khám'));
        await tester.pumpAndSettle();
        expect(find.text('Vui lòng chọn ngày khám'), findsOne);
        await tester.tap(find.text('Chọn ngày khám'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưu giấy khám'));
        await tester.pumpAndSettle();
        expect(find.text('Huyết áp cần đủ số trên và số dưới'), findsOne);
        expect(sent, isEmpty);
      },
    );
  });

  final documents = [
    {
      'id': 'd1',
      'examined_on': '2026-12-21',
      'place': 'Bệnh viện Quận 1',
      'conclusion': 'Tăng huyết áp độ 1',
      'readings': [
        {'kind': 'blood_pressure', 'value': 145.0, 'value2': 92.0},
        {'kind': 'weight', 'value': 58.5},
      ],
    },
  ];
  Widget section(String access) => ListView(
    children: [
      DocumentsSection(
        profile: {..._profile, 'access': access},
        version: 0,
        isDark: true,
        onChanged: () async {},
      ),
    ],
  );

  testWidgets('xem lại giấy khám, xóa phải xác nhận', (tester) async {
    await open(tester, (_) => section('edit'), documents: documents, () async {
      expect(find.text('Huyết áp 145/92 mmHg, Cân nặng 58,5 kg'), findsOne);
      await tester.tap(find.text('21/12/2026, Bệnh viện Quận 1'));
      await tester.pumpAndSettle();
      expect(find.text('Kết luận: Tăng huyết áp độ 1'), findsOne);
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Xóa'));
      await tester.pumpAndSettle();
      expect(sent.single.$1, 'DELETE');
      expect(sent.single.$2, '/documents/d1');
    });
  });

  testWidgets('người chỉ xem không quét, không xóa được', (tester) async {
    await open(tester, (_) => section('view'), documents: documents, () async {
      expect(find.text('Quét giấy khám'), findsNothing);
      await tester.tap(find.text('21/12/2026, Bệnh viện Quận 1'));
      await tester.pumpAndSettle();
      expect(find.text('Xóa'), findsNothing);
    });
  });
}
