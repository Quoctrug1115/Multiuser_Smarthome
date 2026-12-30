import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api_service.dart';
import 'app_notifications.dart';
import 'websocket_service.dart';

/// Theo dõi SOS của nhà. Ngoài WebSocket còn hỏi lại định kỳ, vì tín hiệu này
/// không được phép lỡ.
class SosService extends ChangeNotifier {
  SosService._();
  static final instance = SosService._();

  static const _pollEvery = Duration(seconds: 15);

  final _api = ApiService();
  final _subscriptions = <StreamSubscription>[];
  Timer? _timer;
  String? _userId;
  JsonList _events = [];

  /// Việc đã hiện trên máy này thì giữ lại tới khi bấm đóng, để thấy ai đang
  /// xử lý.
  final _following = <String>{};

  /// Việc đang cần hiện, hoặc null.
  JsonMap? get visible {
    for (final e in _events) {
      if (e['handled_at'] == null || _following.contains(e['id'])) return e;
    }
    return null;
  }

  void start() {
    if (_timer != null) return;
    final ws = WebSocketService();
    _subscriptions
      ..add(ws.sosStream.listen((_) => refresh()))
      ..add(
        ws.statusStream.listen((connected) {
          if (connected) refresh();
        }),
      );
    _timer = Timer.periodic(_pollEvery, (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) refresh();
    });
    _api.addListener(_onAccountChanged);
    _onAccountChanged();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    _api.removeListener(_onAccountChanged);
    _reset(null);
  }

  void _onAccountChanged() {
    final id = _api.healthUserId;
    if (id == _userId) return;
    _reset(id);
    refresh();
  }

  void _reset(String? userId) {
    _userId = userId;
    _events = [];
    _following.clear();
    notifyListeners();
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) return;
    final JsonList events;
    try {
      events = await _api.getSos();
    } catch (_) {
      return; // mất mạng: giữ danh sách cũ, lần sau hỏi lại
    }
    if (_userId != userId) return;
    final waiting = [
      for (final e in events)
        if (e['handled_at'] == null) e['id'].toString(),
    ];
    final hadWaiting = _events.any((e) => e['handled_at'] == null);
    final isNew = waiting.any((id) => !_following.contains(id));
    _events = events;
    _following.addAll(waiting);
    notifyListeners();
    if (isNew) {
      await AppNotifications.instance.showSos();
    } else if (hadWaiting && waiting.isEmpty) {
      await AppNotifications.instance.hideSos();
    }
  }

  /// "Tôi đang xử lý". Người khác nhận trước thì màn hình hiện tên người đó.
  Future<void> handle(String id) async {
    await _api.handleSos(id);
    await refresh();
  }

  void close(String id) {
    _following.remove(id);
    notifyListeners();
  }
}
