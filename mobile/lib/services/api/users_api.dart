part of '../api_service.dart';

/// Tài khoản thành viên và khách.
extension UsersApi on ApiService {
  Future<JsonList> getUsers() async {
    final res = await http.get(Uri.parse('$_baseUrl/users'), headers: _headers);
    final data = _parseResponse(res);
    if (data is List) {
      return data.map((e) => JsonMap.from(e)).toList();
    }
    if (data is Map && data['users'] is List) {
      return (data['users'] as List).map((e) => JsonMap.from(e)).toList();
    }
    return [];
  }

  Future<void> createUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/users'),
      headers: _headers,
      body: jsonEncode({
        'name': fullName,
        'full_name': fullName,
        'email': email,
        'password': password,
        'role': role,
        'role_name': role,
      }),
    );
    _parseResponse(res);
  }

  Future<void> createGuest({
    required String fullName,
    required String email,
    required String password,
    required int durationHours,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/guests'),
      headers: _headers,
      body: jsonEncode({
        'name': fullName,
        'full_name': fullName,
        'email': email,
        'password': password,
        'role': 'Guest',
        'role_name': 'Guest',
        'duration_hours': durationHours,
      }),
    );
    _parseResponse(res);
  }

  Future<void> updateUser(
    String id, {
    String? fullName,
    String? role,
    bool? isActive,
    String? password,
  }) async {
    final res = await http.put(
      Uri.parse('$_baseUrl/users/$id'),
      headers: _headers,
      body: jsonEncode({
        if (fullName != null) 'name': fullName,
        if (fullName != null) 'full_name': fullName,
        if (role != null) 'role': role,
        if (role != null) 'role_name': role,
        if (isActive != null) 'is_active': isActive,
        if (password != null && password.isNotEmpty) 'password': password,
      }),
    );
    _parseResponse(res);
  }

  Future<void> deleteUser(String id) async {
    final res = await http.delete(
      Uri.parse('$_baseUrl/users/$id'),
      headers: _headers,
    );
    _parseResponse(res);
  }
}
