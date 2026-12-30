part of '../api_service.dart';

/// Kịch bản một chạm.
extension ScenesApi on ApiService {
  Future<JsonList> getScenes() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/scenes'),
      headers: _headers,
    );
    return [for (final s in _parseResponse(res) as List) JsonMap.from(s)];
  }

  /// [actions]: mã thiết bị → trạng thái muốn đặt.
  Future<void> saveScene(
    String? id,
    String name,
    Map<String, bool> actions,
  ) async {
    final body = jsonEncode({
      'name': name,
      'actions': [
        for (final a in actions.entries) {'device_id': a.key, 'is_on': a.value},
      ],
    });
    final uri = Uri.parse('$_baseUrl/scenes${id == null ? '' : '/$id'}');
    _parseResponse(
      id == null
          ? await http.post(uri, headers: _headers, body: body)
          : await http.put(uri, headers: _headers, body: body),
    );
  }

  Future<void> deleteScene(String id) async => _parseResponse(
    await http.delete(Uri.parse('$_baseUrl/scenes/$id'), headers: _headers),
  );

  Future<JsonMap> runScene(String id) async => JsonMap.from(
    _parseResponse(
      await http.post(Uri.parse('$_baseUrl/scenes/$id/run'), headers: _headers),
    ),
  );
}
