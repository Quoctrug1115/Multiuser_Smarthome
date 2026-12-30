import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'api_service.dart';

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

/// Đặt sẵn thông báo uống thuốc ngay trên điện thoại, nên vẫn nhắc khi tắt app
/// hoặc mất mạng. Nội dung không bao giờ có tên người hay tên thuốc.
class MedicationReminders {
  MedicationReminders._();
  static final instance = MedicationReminders._();

  final _api = ApiService();
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  /// Các lần đặt lịch chạy lần lượt; đổi [_generation] là bỏ lần đang tải dở.
  Future<void> _queue = Future.value();
  int _generation = 0;
  List<ReminderSlot>? _scheduled;

  /// Điện thoại đang chặn thông báo của app.
  final blocked = ValueNotifier(false);

  /// Đổi giá trị mỗi khi người dùng bấm vào thông báo.
  final opened = ValueNotifier(0);

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  String _key(JsonMap profile) =>
      'medication_reminder_${_api.currentUser?['id']}_${profile['id']}';

  /// Mặc định chỉ nhắc thuốc của chính mình trên máy này.
  Future<bool> isOn(JsonMap profile) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key(profile)) ?? profile['is_mine'] == true;
  }

  Future<void> setOn(JsonMap profile, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(profile), value);
    await sync();
  }

  /// Tải lịch thuốc rồi đặt lại thông báo. Mất mạng thì giữ lịch cũ.
  Future<void> sync() async {
    if (!isSupported || !_api.isAuthenticated) return;
    final generation = ++_generation;
    try {
      final medications = <JsonMap>[];
      if (_api.canUseHealth) {
        for (final profile in await _api.getHealthProfiles()) {
          if (await isOn(profile)) {
            medications.addAll(
              await _api.getMedications(profile['id'].toString()),
            );
          }
        }
      }
      final slots = reminderSlots(medications);
      await _enqueue(() async {
        if (generation == _generation) await _schedule(slots);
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
      await _enqueue(() => _schedule(const []));
    } catch (e) {
      debugPrint('Chưa xóa được lịch nhắc thuốc: $e');
    }
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.catchError((_) {});
    return result;
  }

  Future<void> _init() async {
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_medication'),
      ),
      onDidReceiveNotificationResponse: (_) => opened.value++,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) opened.value++;
  }

  Future<void> _schedule(List<ReminderSlot> slots) async {
    try {
      await (_ready ??= _init());
    } catch (_) {
      _ready = null; // lần sau thử lại
      rethrow;
    }
    if (slots.isNotEmpty) {
      blocked.value =
          !(await _android?.requestNotificationsPermission() ?? true);
    }
    // Đặt lại đúng lúc tới giờ có thể làm mất lần nhắc đó, nên chỉ làm khi cần
    if (listEquals(slots, _scheduled)) return;
    _scheduled = null;
    await _plugin.cancelAllPendingNotifications();
    final exact = await _android?.canScheduleExactNotifications() ?? true;
    final now = tz.TZDateTime.now(tz.getLocation('Asia/Ho_Chi_Minh'));
    for (final (id, slot) in slots.indexed) {
      await _plugin.zonedSchedule(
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
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: slot.weekday == null
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfWeekAndTime,
      );
    }
    _scheduled = slots;
  }
}
