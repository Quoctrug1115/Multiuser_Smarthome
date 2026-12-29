part of '../api_service.dart';

/// Kịch bản tự động hóa.
extension AutomationsApi on ApiService {
  Future<JsonList> getAutomations() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/automations'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is List) {
      return data.map((e) => JsonMap.from(e)).toList();
    }
    if (data is Map && data['automations'] is List) {
      return (data['automations'] as List).map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  Future<void> createAutomation(
    String name,
    String conditionText,
    String actionText,
  ) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/automations'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'condition_text': conditionText,
        'action_text': actionText,
      }),
    );
    _parseResponse(res);
  }

  Future<void> toggleAutomation(String id, bool isActive) async {
    final uri = Uri.parse('$_baseUrl/automations/$id/toggle');
    final body = jsonEncode({'is_active': isActive});
    var res = await http.post(uri, headers: _headers, body: body);
    if (res.statusCode == 405 || res.statusCode == 404) {
      res = await http.patch(uri, headers: _headers, body: body);
    }
    _parseResponse(res);
  }

  Future<void> deleteAutomation(String id) async {
    final res = await http.delete(
      Uri.parse('$_baseUrl/automations/$id'),
      headers: _headers,
    );
    _parseResponse(res);
  }
}
