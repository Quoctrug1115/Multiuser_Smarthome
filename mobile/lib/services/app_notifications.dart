import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Thông báo của app trên điện thoại Android: khởi tạo, kênh và quyền dùng chung.
/// Tên kênh `sos`, `health` và `home` trùng với tên máy chủ gửi kèm thông báo đẩy.
class AppNotifications {
  AppNotifications._();
  static final instance = AppNotifications._();

  static const _sosTag = 'sos';
  static const _sosChannel = AndroidNotificationChannel(
    'sos',
    'Khẩn cấp (SOS)',
    description: 'Báo khi có người bấm nút SOS',
    importance: Importance.max,
    // Kêu theo âm lượng báo thức, để vẫn nghe khi đã giảm chuông
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );
  static const _healthChannel = AndroidNotificationChannel(
    'health',
    'Cảnh báo sức khỏe',
    description: 'Báo khi có cảnh báo sức khỏe mới',
    importance: Importance.high,
  );

  static const _homeChannel = AndroidNotificationChannel(
    'home',
    'Thông báo trong nhà',
    description:
        'Báo chuyển động khi vắng nhà và khi sắp vượt hạn mức tiền điện',
    importance: Importance.high,
  );

  final plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  Future<bool>? _asking;

  /// Điện thoại đang chặn thông báo của app.
  final blocked = ValueNotifier(false);

  /// Đổi giá trị mỗi khi người dùng bấm vào một thông báo sức khỏe hoặc nhắc thuốc.
  final openedHealth = ValueNotifier(0);

  /// Đổi giá trị mỗi khi người dùng bấm vào một thông báo chung của nhà.
  final openedAlerts = ValueNotifier(0);

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get android => plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> ready() async {
    try {
      await (_ready ??= _init());
    } catch (_) {
      _ready = null; // lần sau thử lại
      rethrow;
    }
  }

  Future<void> _init() async {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_medication'),
      ),
      onDidReceiveNotificationResponse: _onTap,
    );
    await android?.createNotificationChannel(_sosChannel);
    await android?.createNotificationChannel(_healthChannel);
    await android?.createNotificationChannel(_homeChannel);
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _onTap(launch?.notificationResponse);
    }
  }

  // SOS tự hiện phủ kín màn hình, không cần chuyển mục
  void _onTap(NotificationResponse? response) {
    if (response?.payload != _sosTag) openedHealth.value++;
  }

  /// Xin quyền hiện thông báo. Nhiều nơi cùng hỏi thì chỉ hiện một hộp thoại.
  Future<bool> askPermission() async {
    await ready();
    final allowed = await (_asking ??= _ask());
    blocked.value = !allowed;
    return allowed;
  }

  Future<bool> _ask() async {
    try {
      return await android?.requestNotificationsPermission() ?? true;
    } finally {
      _asking = null;
    }
  }

  /// Chuông và rung khi có SOS mà app đang chạy. Cùng nhãn với thông báo đẩy
  /// nên hai bên thay thế nhau, không hiện hai lần.
  Future<void> showSos() async {
    if (!isSupported) return;
    try {
      await ready();
      await plugin.show(
        id: 0,
        title: 'Khẩn cấp',
        body: 'Có cảnh báo mới, mở app để xem',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _sosChannel.id,
            _sosChannel.name,
            channelDescription: _sosChannel.description,
            icon: 'ic_alert',
            tag: _sosTag,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            audioAttributesUsage: AudioAttributesUsage.alarm,
          ),
        ),
        payload: _sosTag,
      );
    } catch (e) {
      debugPrint('Chưa hiện được thông báo SOS: $e');
    }
  }

  Future<void> hideSos() async {
    if (!isSupported) return;
    try {
      await ready();
      await plugin.cancel(id: 0, tag: _sosTag);
    } catch (e) {
      debugPrint('Chưa xóa được thông báo SOS: $e');
    }
  }
}
