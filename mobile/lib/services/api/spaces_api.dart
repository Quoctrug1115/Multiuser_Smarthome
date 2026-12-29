part of '../api_service.dart';

/// Nhà và phòng (multi-tenant).
extension SpacesApi on ApiService {
  Future<JsonList> getHouses() async {
    final res = await http.get(
      Uri.parse('$_baseUrl/houses'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    if (data is List) return data.map((e) => JsonMap.from(e)).toList();
    if (data is Map && data['houses'] is List) {
      return (data['houses'] as List).map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  Future<void> createHouse({
    required String name,
    required String address,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/houses'),
      headers: _headers,
      body: jsonEncode({'name': name, 'address': address}),
    );
    _parseResponse(res);
  }

  Future<void> updateHouse(
    String houseId, {
    required String name,
    required String address,
  }) async {
    final res = await http.put(
      Uri.parse('$_baseUrl/houses/$houseId'),
      headers: _headers,
      body: jsonEncode({'name': name, 'address': address}),
    );
    _parseResponse(res);
  }

  Future<void> deleteHouse(String houseId) async {
    final res = await http.delete(
      Uri.parse('$_baseUrl/houses/$houseId'),
      headers: _headers,
    );
    _parseResponse(res);
  }

  Future<JsonList> getRooms() async {
    final res = await http.get(Uri.parse('$_baseUrl/rooms'), headers: _headers);
    final data = _parseResponse(res);
    if (data is List) return data.map((e) => JsonMap.from(e)).toList();
    if (data is Map && data['rooms'] is List) {
      return (data['rooms'] as List).map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  Future<void> createRoom({
    required String houseId,
    required String name,
    int floor = 1,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/rooms'),
      headers: _headers,
      body: jsonEncode({'house_id': houseId, 'name': name, 'floor': floor}),
    );
    _parseResponse(res);
  }

  Future<void> updateRoom(
    String roomId, {
    required String houseId,
    required String name,
    int floor = 1,
  }) async {
    final res = await http.put(
      Uri.parse('$_baseUrl/rooms/$roomId'),
      headers: _headers,
      body: jsonEncode({'house_id': houseId, 'name': name, 'floor': floor}),
    );
    _parseResponse(res);
  }

  Future<void> deleteRoom(String roomId) async {
    final res = await http.delete(
      Uri.parse('$_baseUrl/rooms/$roomId'),
      headers: _headers,
    );
    _parseResponse(res);
  }
}
