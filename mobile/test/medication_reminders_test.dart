import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api_service.dart';
import 'package:mobile/services/medication_reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

JsonMap _med(List<String> times, int days, {bool active = true}) => {
  'id': 'm',
  'name': 'Amlodipine',
  'dose': '1 viên',
  'times': times,
  'days': days,
  'is_active': active,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();
  final vietnam = tz.getLocation('Asia/Ho_Chi_Minh');

  test('gộp thuốc cùng giờ, bỏ thuốc đã ngừng', () {
    expect(
      reminderSlots([
        _med(['19:30', '07:00'], 127),
        _med(['07:00'], 1),
        _med(['08:15'], 65),
        _med(['12:00'], 127, active: false),
      ]),
      [
        (hour: 7, minute: 0, weekday: null),
        (hour: 8, minute: 15, weekday: 1),
        (hour: 8, minute: 15, weekday: 7),
        (hour: 19, minute: 30, weekday: null),
      ],
    );
  });

  test('lần nhắc tiếp theo tính theo giờ Việt Nam', () {
    // 30/12/2026 là thứ Tư
    final now = tz.TZDateTime(vietnam, 2026, 12, 30, 7);
    final daily = nextReminder((hour: 7, minute: 0, weekday: null), now);
    expect(daily.toUtc(), DateTime.utc(2026, 12, 31));
    final later = nextReminder((hour: 7, minute: 1, weekday: 3), now);
    expect(later.toUtc(), DateTime.utc(2026, 12, 30, 0, 1));
    final monday = nextReminder((hour: 6, minute: 0, weekday: 1), now);
    expect((monday.year, monday.month, monday.day), (2027, 1, 4));
  });

  test('chỉ đặt lịch cho hồ sơ được bật, đăng xuất thì xóa', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            calls.add(call);
            return switch (call.method) {
              'initialize' ||
              'requestNotificationsPermission' ||
              'canScheduleExactNotifications' => true,
              _ => null,
            };
          },
        );
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
    SharedPreferences.setMockInitialValues({
      'session_token': 'tok',
      'session_user': jsonEncode({'id': 'u1', 'role': 'Member'}),
    });
    var offline = false;
    JsonMap profile(String id, bool mine) => {'id': id, 'is_mine': mine};
    int scheduled() => calls.where((c) => c.method == 'zonedSchedule').length;
    int cancelled() =>
        calls.where((c) => c.method == 'cancelAllPendingNotifications').length;

    await http.runWithClient(
      () async {
        final reminders = MedicationReminders.instance;
        await ApiService().restoreSession();

        await reminders.sync();
        expect(scheduled(), 2);
        expect(calls.toString(), isNot(contains('Amlodipine')));

        await reminders.sync();
        expect(scheduled(), 2, reason: 'lịch không đổi thì không đặt lại');

        offline = true;
        await reminders.sync();
        expect(cancelled(), 1, reason: 'mất mạng thì giữ lịch cũ');
        offline = false;

        calls.clear();
        await reminders.setOn(profile('p2', false), true);
        expect((cancelled(), scheduled()), (1, 3));

        calls.clear();
        final late = reminders.sync();
        await reminders.clear();
        await late;
        expect(
          (cancelled(), scheduled()),
          (1, 0),
          reason: 'lần tải dở không được đặt lại lịch sau khi đăng xuất',
        );
      },
      () => MockClient((req) async {
        if (offline) throw http.ClientException('mất mạng');
        final path = req.url.path.split('/health').last;
        final body = switch (path) {
          '/profiles' => [profile('p1', true), profile('p2', false)],
          '/profiles/p1/medications' => [
            _med(['07:00', '19:00'], 127),
          ],
          _ => [
            _med(['12:00'], 127),
          ],
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          request: req,
        );
      }),
    );
  });
}
