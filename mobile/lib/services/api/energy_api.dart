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

  /// Tiền điện tháng này, dự báo và hạn mức của nhà. Khách không xem được.
  Future<JsonMap> getEnergyBudget() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/energy/budget'),
      headers: _headers,
    );
    return JsonMap.from(_parseResponse(res) as Map);
  }

  /// [monthlyLimit] null là bỏ hạn mức.
  Future<void> setEnergyBudget({
    required double unitPrice,
    required double? monthlyLimit,
  }) async {
    final res = await http.put(
      Uri.parse('$_baseUrl/energy/budget'),
      headers: _headers,
      body: jsonEncode({
        'unit_price': unitPrice,
        'monthly_limit': monthlyLimit,
      }),
    );
    _parseResponse(res);
  }
}
