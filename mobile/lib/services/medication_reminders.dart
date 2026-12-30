import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'api_service.dart';
import 'app_notifications.dart';

/// Một lần nhắc lặp lại. [weekday] trống là hằng ngày, 1 là thứ Hai.
typedef ReminderSlot = ({int hour, int minute, int? weekday});

/// Gộp lịch của nhiều loại thuốc: cùng một giờ chỉ nhắc một lần.
List<ReminderSlot> reminderSlots(Iterable<JsonMap> medications) {
  final daysByTime = <String, int>{};
  for (final m in medications) {
    if (m['is_active'] != true) continue;
    for (final time in m['times'] as List) {
      daysByTime.update(
        '$time',
        (days) => days | (m['days'] as int),
        ifAbsent: () => m['days'] as int,
      );
    }
  }
  return [
    for (final time in daysByTime.keys.toList()..sort())
      for (final weekday
          in daysByTime[time] == 127
              ? const [null]
              : [
                  for (var i = 0; i < 7; i++)
                    if (daysByTime[time]! & (1 << i) != 0) i + 1,
                ])
        (
          hour: int.parse(time.substring(0, 2)),
          minute: int.parse(time.substring(3, 5)),
          weekday: weekday,
        ),
  ];
}

/// Lần nhắc gần nhất sau [now], theo múi giờ của [now].
tz.TZDateTime nextReminder(ReminderSlot slot, tz.TZDateTime now) {
  for (var day = 0; ; day++) {
    final at = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + day,
      slot.hour,
      slot.minute,
    );
    if (at.isAfter(now) &&
        (slot.weekday == null || slot.weekday == at.weekday)) {
      return at;
    }
  }
}

/// Các ngày có lịch tái khám chưa khám, mỗi ngày một lần, gần nhất trước.
List<DateTime> visitDays(Iterable<JsonMap> appointments) => {
  for (final a in appointments)
    if (a['done'] != true) DateTime.parse(a['due_on'].toString()),
}.toList()..sort();

/// 19 giờ tối hôm trước ngày khám, để kịp chuẩn bị giấy tờ hay nhịn ăn.
tz.TZDateTime visitReminder(DateTime day, tz.Location zone) =>
    tz.TZDateTime(zone, day.year, day.month, day.day - 1, 19);

/// Đặt sẵn thông báo uống thuốc và tái khám ngay trên điện thoại, nên vẫn nhắc
/// khi tắt app hoặc mất mạng. Nội dung không bao giờ có tên người hay tên thuốc.
class MedicationReminders {
  MedicationReminders._();
  static final instance = MedicationReminders._();

  final _api = ApiService();
  final _notifications = AppNotifications.instance;

  /// Các lần đặt lịch chạy lần lượt; đổi [_generation] là bỏ lần đang tải dở.
  Future<void> _queue = Future.value();
  int _generation = 0;
  List<Object>? _scheduled;

  /// Điện thoại giới hạn số lời nhắc đặt sẵn, nên chỉ đặt các lịch gần nhất.
  static const _maxVisits = 30;

  ValueListenable<bool> get blocked => _notifications.blocked;

  bool get isSupported => _notifications.isSupported;

  String _key(JsonMap profile) =>
      'medication_reminder_${_api.currentUser?['id']}_${profile['id']}';

  /// Mặc định chỉ nhắc cho hồ sơ của chính mình trên máy này.
  Future<bool> isOn(JsonMap profile) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key(profile)) ?? profile['is_mine'] == true;
  }

  Future<void> setOn(JsonMap profile, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(profile), value);
    await sync();
  }

  /// Tải lịch thuốc và lịch khám rồi đặt lại thông báo. Mất mạng thì giữ lịch cũ.
  Future<void> sync() async {
    if (!isSupported || !_api.isAuthenticated) return;
    final generation = ++_generation;
    try {
      final medications = <JsonMap>[];
      final appointments = <JsonMap>[];
      if (_api.canUseHealth) {
        for (final profile in await _api.getHealthProfiles()) {
          if (await isOn(profile)) {
            final id = profile['id'].toString();
            medications.addAll(await _api.getMedications(id));
            appointments.addAll(await _api.getAppointments(id));
          }
        }
      }
      final slots = reminderSlots(medications);
      final visits = visitDays(appointments).take(_maxVisits).toList();
      await _enqueue(() async {
        if (generation == _generation) await _schedule(slots, visits);
      });
    } catch (e) {
      debugPrint('Chưa đặt được lịch nhắc thuốc: $e');
    }
  }

  /// Xóa mọi lời nhắc trên máy khi đăng xuất.
  Future<void> clear() async {
    if (!isSupported) return;
    _generation++;
    try {
      await _enqueue(() => _schedule(const [], const []));
    } catch (e) {
      debugPrint('Chưa xóa được lịch nhắc thuốc: $e');
    }
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.catchError((_) {});
    return result;
  }

  Future<void> _schedule(
    List<ReminderSlot> slots,
    List<DateTime> visits,
  ) async {
    tz_data.initializeTimeZones();
    await _notifications.ready();
    final wanted = [...slots, ...visits];
    if (wanted.isNotEmpty) await _notifications.askPermission();
    // Đặt lại đúng lúc tới giờ có thể làm mất lần nhắc đó, nên chỉ làm khi cần
    if (listEquals(wanted, _scheduled)) return;
    _scheduled = null;
    await _notifications.plugin.cancelAllPendingNotifications();
    final exact =
        await _notifications.android?.canScheduleExactNotifications() ?? true;
    final zone = tz.getLocation('Asia/Ho_Chi_Minh');
    final now = tz.TZDateTime.now(zone);
    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    for (final (id, slot) in slots.indexed) {
      await _notifications.plugin.zonedSchedule(
        id: id,
        title: 'Đến giờ uống thuốc',
        body: 'Mở app để xem và xác nhận.',
        scheduledDate: nextReminder(slot, now),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'medication',
            'Nhắc uống thuốc',
            channelDescription: 'Báo khi đến giờ uống thuốc',
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
          ),
        ),
        androidScheduleMode: mode,
        matchDateTimeComponents: slot.weekday == null
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfWeekAndTime,
      );
    }
    for (final (i, day) in visits.indexed) {
      final at = visitReminder(day, zone);
      if (!at.isAfter(now)) continue;
      await _notifications.plugin.zonedSchedule(
        id: slots.length + i,
        title: 'Ngày mai có lịch tái khám',
        body: 'Mở app để xem giờ và nơi khám.',
        scheduledDate: at,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'appointment',
            'Nhắc lịch tái khám',
            channelDescription: 'Báo vào tối hôm trước ngày tái khám',
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
          ),
        ),
        androidScheduleMode: mode,
      );
    }
    _scheduled = wanted;
  }
}
