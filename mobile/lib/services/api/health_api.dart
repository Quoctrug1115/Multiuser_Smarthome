part of '../api_service.dart';

/// Sổ sức khỏe gia đình. Quyền xem và sửa do máy chủ quyết định.
extension HealthApi on ApiService {
  Future<dynamic> _health(String method, String path, [Object? body]) =>
      _request(method, '/health$path', body);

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

  /// Số liệu cho báo cáo mang đi khám; không gồm số đo giả lập.
  Future<JsonMap> getHealthReport(String profileId, int days) async =>
      JsonMap.from(
        await _health('GET', '/profiles/$profileId/report?days=$days') as Map,
      );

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

  Future<JsonList> getMedications(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/medications'));

  /// Tạo mới khi [id] trống, ngược lại thì sửa.
  Future<void> saveMedication(String profileId, JsonMap fields, {String? id}) =>
      id == null
      ? _health('POST', '/profiles/$profileId/medications', fields)
      : _health('PUT', '/medications/$id', fields);

  Future<void> deleteMedication(String id) =>
      _health('DELETE', '/medications/$id');

  /// Nhập lại số viên đang có, hoặc cộng thêm khi [adding].
  /// [amount] trống là thôi theo dõi.
  Future<void> setMedicationStock(
    String id, {
    required bool adding,
    required double? amount,
    required double perDose,
  }) => _health('POST', '/medications/$id/stock', {
    'mode': adding ? 'add' : 'set',
    'amount': amount,
    'per_dose': perDose,
  });

  /// Các lần uống thuốc trong hôm nay.
  Future<JsonList> getDoses(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/doses'));

  /// [status]: taken, skipped, hoặc pending để hoàn tác.
  Future<void> markDose(JsonMap dose, String status) => _health(
    'POST',
    '/medications/${dose['medication_id']}/doses',
    {'due_at': dose['due_at'], 'status': status},
  );

  Future<JsonList> getHealthTrends(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/trends'));

  /// Các lần đi khám, mới nhất trước, không kèm ảnh.
  Future<JsonList> getHealthDocuments(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/documents'));

  Future<void> addHealthDocument(String profileId, JsonMap document) =>
      _health('POST', '/profiles/$profileId/documents', document);

  Future<Uint8List> getHealthDocumentImage(String id) async {
    final res = await _send('GET', '/health/documents/$id/image');
    if (res.statusCode != 200) _parseResponse(res);
    return res.bodyBytes;
  }

  Future<void> deleteHealthDocument(String id) =>
      _health('DELETE', '/documents/$id');

  /// Lịch tái khám chưa khám và vừa khám gần đây, theo ngày hẹn.
  Future<JsonList> getAppointments(String profileId) async =>
      _maps(await _health('GET', '/profiles/$profileId/appointments'));

  /// Tạo mới khi [id] trống, ngược lại thì sửa.
  Future<void> saveAppointment(
    String profileId,
    JsonMap fields, {
    String? id,
  }) => id == null
      ? _health('POST', '/profiles/$profileId/appointments', fields)
      : _health('PUT', '/appointments/$id', fields);

  Future<void> deleteAppointment(String id) =>
      _health('DELETE', '/appointments/$id');

  /// Cài đặt và số liệu của cảm biến trong nhà: `settings`, `latest`, `chips`.
  Future<JsonMap> getCare(String profileId) async =>
      JsonMap.from(await _health('GET', '/profiles/$profileId/care') as Map);

  Future<void> saveCare(String profileId, JsonMap settings) =>
      _health('PUT', '/profiles/$profileId/care', settings);

  /// Bắt đầu đo bằng cảm biến trên ESP32. Trả về mã phiên đo.
  Future<String> startMeasure(String profileId, String chipId) async {
    final data = await _health('POST', '/profiles/$profileId/measure', {
      'chip_id': chipId,
    });
    return (data as Map)['id'].toString();
  }

  /// `phase`, `progress`, `simulated`, `error`, `values`.
  Future<JsonMap> getMeasure(String id) async =>
      JsonMap.from(await _health('GET', '/measure/$id') as Map);

  Future<void> saveMeasure(String id) => _health('POST', '/measure/$id/save');

  Future<void> cancelMeasure(String id) => _health('DELETE', '/measure/$id');
}
