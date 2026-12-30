import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_service.dart';

class WebSocketService extends ChangeNotifier {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  WebSocketChannel? _channel;
  Timer? _reconnectTimer;
  String? _currentUrl;
  bool _manualDisconnect = false;

  final _sensorController = StreamController.broadcast();
  final _deviceController = StreamController.broadcast();
  final _aiAlertController = StreamController.broadcast();
  final _aiSuggestionController = StreamController.broadcast();
  final _healthController = StreamController<Map<String, dynamic>>.broadcast();
  final _sosController = StreamController<void>.broadcast();
  final _awayController = StreamController<void>.broadcast();
  final _statusController = StreamController<bool>.broadcast();

  Stream get sensorStream => _sensorController.stream;
  Stream get deviceStream => _deviceController.stream;
  Stream get aiAlertStream => _aiAlertController.stream;
  Stream get aiSuggestionStream => _aiSuggestionController.stream;

  /// Cảnh báo sức khỏe mới, đến giờ uống thuốc, hoặc hồ sơ vừa thay đổi. Máy chủ chỉ gửi cho
  /// người được xem hồ sơ đó.
  Stream<Map<String, dynamic>> get healthStream => _healthController.stream;

  /// Có SOS mới, hoặc có người vừa nhận xử lý.
  Stream<void> get sosStream => _sosController.stream;

  /// Có người vừa bật, tắt hoặc đổi cài đặt vắng nhà.
  Stream<void> get awayStream => _awayController.stream;
  Stream<bool> get statusStream => _statusController.stream;

  bool _isConnected = false;
  bool get isConnected => _isConnected;

  String _attachTokenIfNeeded(String rawUrl) {
    final token = ApiService().token?.trim() ?? '';
    if (token.isEmpty || rawUrl.contains('token=')) {
      return rawUrl;
    }
    final sep = rawUrl.contains('?') ? '&' : '?';
    return '$rawUrl${sep}token=${Uri.encodeComponent(token)}';
  }

  void connect([String? wsUrl]) {
    final baseTarget = (wsUrl != null && wsUrl.trim().isNotEmpty)
        ? wsUrl.trim()
        : ApiService().wsUrl;
    final targetUrl = _attachTokenIfNeeded(baseTarget);

    if (_isConnected && _currentUrl == targetUrl) return;

    _manualDisconnect = false;
    _currentUrl = targetUrl;
    _reconnectTimer?.cancel();

    try {
      _channel?.sink.close();
      final channel = WebSocketChannel.connect(Uri.parse(targetUrl));
      _channel = channel;
      // Lỗi kết nối đã được stream bên dưới xử lý, không để thành lỗi chưa bắt
      channel.ready.ignore();
      _isConnected = true;
      _statusController.add(true);
      notifyListeners();

      // Kênh cũ đóng lại thì không được ngắt kênh mới
      void onClosed() {
        if (identical(channel, _channel)) _handleDisconnect();
      }

      channel.stream.listen(
        (message) => _handleIncomingMessage(message),
        onDone: onClosed,
        onError: (_) => onClosed(),
      );
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _handleDisconnect() {
    _isConnected = false;
    _statusController.add(false);
    notifyListeners();

    if (!_manualDisconnect && _currentUrl != null) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(const Duration(seconds: 4), () {
        if (!_manualDisconnect && !_isConnected) {
          connect(_currentUrl);
        }
      });
    }
  }

  void _handleIncomingMessage(dynamic rawMessage) {
    try {
      final dynamic decoded = jsonDecode(rawMessage.toString());
      if (decoded is! Map) return;

      final String? type = decoded['type']?.toString();
      final dynamic payload = decoded['data'];
      if (payload is! Map) return;

      final mapPayload = Map<String, dynamic>.from(payload);

      if (type == 'SENSOR_UPDATE') {
        _sensorController.add(mapPayload);
      } else if (type == 'DEVICE_UPDATE') {
        _deviceController.add(mapPayload);
      } else if (type == 'AI_ALERT') {
        final alertOwner = (mapPayload['owner_id'] ?? '').toString();
        final myOwner = ApiService().householdOwnerId;
        if (alertOwner.isEmpty || myOwner.isEmpty || alertOwner == myOwner) {
          _aiAlertController.add(mapPayload);
        }
      } else if (type == 'AI_SUGGESTION') {
        final sugOwner = (mapPayload['owner_id'] ?? '').toString();
        final myOwner = ApiService().householdOwnerId;
        if (sugOwner.isEmpty || myOwner.isEmpty || sugOwner == myOwner) {
          _aiSuggestionController.add(mapPayload);
        }
      } else if (type == 'SOS_CHANGED') {
        _sosController.add(null);
      } else if (type == 'AWAY_CHANGED') {
        _awayController.add(null);
      } else if (const {
        'HEALTH_ALERT',
        'HEALTH_CHANGED',
        'MEDICATION_DUE',
      }.contains(type)) {
        _healthController.add({...mapPayload, 'event': type});
      }
    } catch (e) {
      debugPrint('Lỗi parse JSON WebSocket: $e');
    }
  }

  void toggleDevice(String deviceId, bool newState) {
    if (_channel != null && _isConnected) {
      final payload = jsonEncode({
        'action': 'TOGGLE_DEVICE',
        'device_id': deviceId,
        'is_on': newState,
        'state': newState,
      });
      _channel!.sink.add(payload);
    }
  }

  void disconnect({bool temporary = false}) {
    _manualDisconnect = !temporary;
    _reconnectTimer?.cancel();
    _channel?.sink.close();
    _isConnected = false;
    _statusController.add(false);
    notifyListeners();
  }
}
