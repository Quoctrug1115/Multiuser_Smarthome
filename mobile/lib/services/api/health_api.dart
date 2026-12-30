part of '../api_service.dart';

/// Sổ sức khỏe gia đình. Quyền xem và sửa do máy chủ quyết định.
extension HealthApi on ApiService {
  Future<dynamic> _health(String method, String path, [Object? body]) async {
    final req = http.Request(method, Uri.parse('$_baseUrl/health$path'))
      ..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      // http.get/post tạo client riêng cho từng lần gọi, ở đây cũng vậy
      final client = http.Client();
      try {
        res = await http.Response.fromStream(await client.send(req));
      } finally {
        client.close();
      }
    } on http.ClientException {
      throw Exception('Không kết nối được máy chủ. Hãy thử lại.');
    }
    return _parseResponse(res);
  }

  JsonList _maps(dynamic data) => data is List
      ? data.map((e) => JsonMap.from(e as Map)).toList()
      : <JsonMap>[];

  Future<JsonList> getHealthProfiles() async =>
      _maps(await _health('GET', '/profiles'));

  /// Tạo mới khi [id] trống, ngược lại thì sửa. Trả về id hồ sơ.
  Future<String> saveHealthProfile(JsonMap fields, {String? id}) async {
    final data = id == null
        ? await _health('POST', '/profiles', fields)
        : await _health('PUT', '/profiles/$id', fields);
    return (data as Map)['id'].toString();
  }

  Future<void> deleteHealthProfile(String id) =>
      _health('DELETE', '/profiles/$id');

  Future<JsonList> getHealthReadings(
    String profileId, {
    required String kind,
    required int days,
  }) async => _maps(
    await _health('GET', '/profiles/$profileId/readings?kind=$kind&days=$days'),
  );

  Future<void> addHealthReading(String profileId, JsonMap reading) =>
      _health('POST', '/profiles/$profileId/readings', reading);

  Future<void> deleteHealthReading(String id) =>
      _health('DELETE', '/readings/$id');

  Future<JsonList> getHealthThresholds(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/thresholds'));

  /// [limits] là null thì quay về ngưỡng mặc định.
  Future<JsonList> saveHealthThreshold(
    String profileId,
    String kind,
    JsonMap? limits,
  ) async => _maps(
    await _health('PUT', '/profiles/$profileId/thresholds', {
      'kind': kind,
      'limits': limits,
    }),
  );

  Future<JsonList> getHealthMembers() async =>
      _maps(await _health('GET', '/members'));

  Future<JsonList> getHealthViewers(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/viewers'));

  Future<void> saveHealthViewers(String profileId, JsonList viewers) =>
      _health('PUT', '/profiles/$profileId/viewers', viewers);

  Future<JsonList> getHealthAlerts() async =>
      _maps(await _health('GET', '/alerts'));

  Future<void> acknowledgeHealthAlert(String id) =>
      _health('POST', '/alerts/$id/ack');
}
