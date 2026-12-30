part of '../api_service.dart';

/// Chế độ vắng nhà. Khách không dùng được.
extension AwayApi on ApiService {
  Future<JsonMap> getAway() async => JsonMap.from(
    _parseResponse(
      await http.get(Uri.parse('$_baseUrl/away'), headers: _headers),
    ) as Map,
  );

  Future<JsonMap> setAway(bool isOn) async => JsonMap.from(
    _parseResponse(
      await http.put(
        Uri.parse('$_baseUrl/away'),
        headers: _headers,
        body: jsonEncode({'is_on': isOn}),
      ),
    ) as Map,
  );

  Future<void> saveAwaySettings({
    required List<String> lights,
    required String from,
    required String to,
    required String? sceneId,
  }) async => _parseResponse(
    await http.put(
      Uri.parse('$_baseUrl/away/settings'),
      headers: _headers,
      body: jsonEncode({
        'lights': lights,
        'lights_from': from,
        'lights_to': to,
        'scene_id': sceneId,
      }),
    ),
  );
}
