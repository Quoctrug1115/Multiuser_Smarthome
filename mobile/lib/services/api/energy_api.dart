part of '../api_service.dart';

/// Thống kê điện năng.
extension EnergyApi on ApiService {
  Future<JsonMap> getEnergyStats(String range) async {
    final period = range.toLowerCase();
    final res = await http.get(
      Uri.parse('$_baseUrl/energy/analytics?period=$period&range=$period'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is Map) {
      return JsonMap.from(data);
    }
    if (data is List) {
      return {'chart': data};
    }
    return {};
  }
}
