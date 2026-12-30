part of '../api_service.dart';

/// Thiết bị: thêm, sửa, xóa, điều khiển, quét MQTT Discovery.
extension DevicesApi on ApiService {
  Future<JsonList> discoverWokwiDevices() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/devices/discover'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is List) {
      return data.map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  Future<JsonList> getDevices() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/devices'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is List) {
      return data.map((e) => JsonMap.from(e)).toList();
    }
    if (data is Map && data['devices'] is List) {
      return (data['devices'] as List).map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  /// [ratedWatt] là công suất thật; null là không nhập, máy chủ dùng mức
  /// thường gặp của loại thiết bị.
  Future<void> createDevice({
    required String name,
    required String deviceType,
    required String mqttTopic,
    String? roomId,
    double? ratedWatt,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/devices'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'device_type': deviceType,
        'mqtt_topic': mqttTopic,
        if (roomId != null && roomId.isNotEmpty) 'room_id': roomId,
        'rated_watt': ?ratedWatt,
      }),
    );
    _parseResponse(res);
  }

  /// [ratedWatt] bằng 0 là bỏ công suất đã nhập, null là giữ nguyên.
  Future<void> updateDevice(
    String deviceId, {
    required String name,
    required String deviceType,
    required String mqttTopic,
    String? roomId,
    double? ratedWatt,
  }) async {
    final res = await http.put(
      Uri.parse('$_baseUrl/devices/$deviceId'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'device_type': deviceType,
        'mqtt_topic': mqttTopic,
        if (roomId != null && roomId.isNotEmpty) 'room_id': roomId,
        'rated_watt': ?ratedWatt,
      }),
    );
    _parseResponse(res);
  }

  Future<void> deleteDevice(String deviceId) async {
    final res = await http.delete(
      Uri.parse('$_baseUrl/devices/$deviceId'),
      headers: _headers,
    );
    _parseResponse(res);
  }

  Future<void> controlDevice(
    String id,
    String action, {
    String? mqttTopic,
  }) async {
    final isOn = action.toUpperCase() == 'ON';
    final res = await http.post(
      Uri.parse('$_baseUrl/devices/$id/control'),
      headers: _headers,
      body: jsonEncode({
        'action': isOn ? 'ON' : 'OFF',
        'state': isOn ? 'ON' : 'OFF',
        'is_on': isOn,
        if (mqttTopic != null && mqttTopic.isNotEmpty) 'mqtt_topic': mqttTopic,
      }),
    );
    _parseResponse(res);
  }

  Future<void> toggleDeviceApi(String deviceId, bool state) async {
    await controlDevice(deviceId, state ? 'ON' : 'OFF');
  }
}
