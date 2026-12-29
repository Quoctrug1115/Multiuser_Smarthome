import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/widgets/home/device_card.dart';

void main() {
  Future<Switch> pump(WidgetTester tester, Map<String, dynamic> extra) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDeviceCard(
            device: {
              'name': 'Đèn trần',
              'device_type': 'light',
              'is_online': true,
              ...extra,
            },
            roomName: 'Phòng khách',
            isDark: true,
            isOwner: false,
            canControl: false,
            onToggle: (_) async {},
            onEdit: () {},
            onDelete: () async {},
          ),
        ),
      ),
    );
    return tester.widget<Switch>(find.byType(Switch));
  }

  testWidgets('khách được cấp quyền thì bật tắt được', (tester) async {
    final sw = await pump(tester, {'can_control': true});
    expect(sw.onChanged, isNotNull);
    expect(find.text('Bạn chỉ có quyền xem'), findsNothing);
  });

  testWidgets('khách không có quyền thì công tắc bị khóa', (tester) async {
    final sw = await pump(tester, {'can_control': false});
    expect(sw.onChanged, isNull);
    expect(find.text('Bạn chỉ có quyền xem'), findsOneWidget);
  });
}
