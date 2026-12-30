part of '../api_service.dart';

/// Lịch sử bật/tắt thiết bị của cả nhà. Khách không xem được.
extension ActivityApi on ApiService {
  /// Trả về `items` (mới nhất trước) và `next` để tải trang sau.
  Future<JsonMap> getActivity({
    String? deviceId,
    String? source,
    String? cursor,
  }) async {
    final query = Uri(
      queryParameters: {
        'device_id': ?deviceId,
        'source': ?source,
        'cursor': ?cursor,
      },
    ).query;
    return JsonMap.from(await _request('GET', '/activity?$query') as Map);
  }
}
