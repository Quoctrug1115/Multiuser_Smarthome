part of '../api_service.dart';

/// Cảnh báo và gợi ý AI.
extension AiApi on ApiService {
  /// Lấy danh sách cảnh báo AI thật từ SQL Server
  Future<JsonList> getAiAlerts() async {
    final paths = <String>[
      if (_resolvedAlertsPath != null) _resolvedAlertsPath!,
      '/ai/alerts',
      '/ai_alerts',
      '/ai-alerts',
      '/anomalies',
      '/alerts',
    ];

    http.Response? lastResponse;
    for (final path in paths) {
      final res = await http.get(
        Uri.parse('$_baseUrl$path'),
        headers: _headers,
      );
      lastResponse = res;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _resolvedAlertsPath = path;
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        }
        if (decoded is Map) {
          final list = decoded['data'] ?? decoded['alerts'] ?? decoded['items'];
          if (list is List) {
            return list
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
          }
        }
        return [];
      }
      if (res.statusCode != 404) {
        break;
      }
    }

    throw Exception(
      'Không thể tải lịch sử cảnh báo (${lastResponse?.statusCode ?? 404})',
    );
  }

  /// Kiểm thử bất thường Z-Score dựa trên thiết bị & chuỗi dữ liệu cảm biến THẬT
  Future<JsonMap> triggerAiAnalysis({
    String? deviceId,
    double? temperature,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/ai/simulate-anomaly'),
      headers: _headers,
      body: jsonEncode({
        if (deviceId != null && deviceId.trim().isNotEmpty)
          'device_id': deviceId.trim(),
        if (temperature != null) 'temperature': temperature,
      }),
    );
    final data = _parseResponse(res);
    return data is Map ? JsonMap.from(data) : {};
  }

  /// Lấy danh sách gợi ý AI đang chờ duyệt của hộ gia đình
  Future<JsonList> getAiSuggestions() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/ai/suggestions'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is List) {
      return data.map((e) => JsonMap.from(e as Map)).toList();
    }
    if (data is Map && data['data'] is List) {
      return (data['data'] as List).map((e) => JsonMap.from(e as Map)).toList();
    }
    return [];
  }

  /// Kích hoạt AI quét lịch sử điều khiển & cảm biến thật để sinh gợi ý mới
  Future<JsonMap> analyzeAiSuggestions() async {
    final res = await http.post(
      Uri.parse('$_baseUrl/ai/suggestions/analyze'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    return data is Map ? JsonMap.from(data) : {};
  }

  /// Chấp nhận & thực thi gợi ý (bật/tắt ngay hoặc tự tạo kịch bản tự động)
  Future<JsonMap> applyAiSuggestion(String id) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/ai/suggestions/$id/apply'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    return data is Map ? JsonMap.from(data) : {};
  }

  /// Bỏ qua gợi ý để AI ghi nhận phản hồi
  Future<void> dismissAiSuggestion(String id) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/ai/suggestions/$id/dismiss'),
      headers: _headers,
    );
    _parseResponse(res);
  }
}
