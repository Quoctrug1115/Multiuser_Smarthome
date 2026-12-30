part of '../api_service.dart';

/// Nút SOS và đăng ký nhận thông báo đẩy.
extension SosApi on ApiService {
  /// SOS trong 24 giờ qua, mới nhất trước.
  Future<JsonList> getSos() async => _maps(await _request('GET', '/sos'));

  /// Nhận xử lý. Mã 409 là người khác vừa nhận trước, không phải lỗi.
  Future<void> handleSos(String id) async {
    final res = await _send('POST', '/sos/$id/handle');
    if (res.statusCode != 409) _parseResponse(res);
  }

  /// Trả về true nếu máy chủ đã bật thông báo đẩy.
  Future<bool> registerPushDevice(String token) async {
    final data = await _request('POST', '/push/devices', {'token': token});
    return data is Map && data['enabled'] == true;
  }
}
