import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_service.dart';
import 'app_notifications.dart';
import 'sos_service.dart';
import 'websocket_service.dart';

enum PushStatus { off, blocked, on }

/// Thông báo đẩy qua Firebase, để vẫn nhận SOS và cảnh báo khi app đã tắt.
/// Bản build không có `google-services.json` thì phần này tự tắt, app vẫn chạy.
class PushService {
  PushService._();
  static final instance = PushService._();

  final _api = ApiService();
  final _notifications = AppNotifications.instance;
  bool _started = false;
  bool? _hasFirebase;
  bool _allowed = false;
  String? _userId;

  /// Các việc chạy lần lượt, để đăng xuất rồi đăng nhập nhanh không lẫn nhau.
  Future<void> _queue = Future.value();

  /// null là chưa biết, hoặc máy này không dùng được.
  final status = ValueNotifier<PushStatus?>(null);

  void start() {
    if (_started || !_notifications.isSupported) return;
    _started = true;
    _api.addListener(_onAccountChanged);
    // Lúc đăng nhập chưa đăng ký được thì thử lại khi có mạng
    WebSocketService().statusStream.listen((connected) {
      if (connected && status.value != PushStatus.on) _enqueue(_register);
    });
    _onAccountChanged();
  }

  void _onAccountChanged() {
    final id = _api.healthUserId;
    if (id == _userId) return;
    _userId = id;
    status.value = null;
    if (id != null) _enqueue(_register);
  }

  /// Đăng xuất: máy chủ đã xóa mã của máy này, hủy cả ở Firebase để chắc chắn.
  void clear() => _enqueue(() async {
    if (_hasFirebase == true) await FirebaseMessaging.instance.unregister();
  });

  void _enqueue(Future<void> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object e) {
      debugPrint('Thông báo đẩy: $e');
    });
  }

  Future<void> _register() async {
    if (_userId == null || status.value == PushStatus.on) return;
    _allowed = await _notifications.askPermission();
    _hasFirebase ??= await _connectFirebase();
    status.value = PushStatus.off;
    // Xong thì mã của máy này tới qua onRegistered, kể cả khi đã đăng ký từ trước
    if (_hasFirebase!) await FirebaseMessaging.instance.register();
  }

  Future<void> _upload(String id) async {
    if (_userId == null) return;
    final enabled = await _api.registerPushDevice(id);
    status.value = !enabled
        ? PushStatus.off
        : _allowed
        ? PushStatus.on
        : PushStatus.blocked;
  }

  Future<bool> _connectFirebase() async {
    try {
      await Firebase.initializeApp();
    } catch (_) {
      debugPrint('Chưa có google-services.json: không có thông báo đẩy');
      return false;
    }
    final messaging = FirebaseMessaging.instance;
    messaging.onRegistered.listen((id) => _enqueue(() => _upload(id)));
    // App đang mở: SOS hiện phủ màn hình, cảnh báo sức khỏe đã có WebSocket
    FirebaseMessaging.onMessage.listen((_) => SosService.instance.refresh());
    FirebaseMessaging.onMessageOpenedApp.listen(_open);
    final launch = await messaging.getInitialMessage();
    if (launch != null) _open(launch);
    return true;
  }

  void _open(RemoteMessage message) {
    switch (message.data['kind']) {
      case 'health':
        _notifications.openedHealth.value++;
      case 'home':
        _notifications.openedAlerts.value++;
      default:
        SosService.instance.refresh();
    }
  }
}
