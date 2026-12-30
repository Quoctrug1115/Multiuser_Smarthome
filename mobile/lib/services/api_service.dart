import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/smarthome_models.dart';

part 'api/spaces_api.dart';
part 'api/devices_api.dart';
part 'api/energy_api.dart';
part 'api/automations_api.dart';
part 'api/scenes_api.dart';
part 'api/users_api.dart';
part 'api/ai_api.dart';
part 'api/health_api.dart';
part 'api/sos_api.dart';
part 'api/activity_api.dart';
part 'api/away_api.dart';

typedef JsonMap = Map<String, dynamic>;
typedef JsonList = List<JsonMap>;

class ApiService extends ChangeNotifier {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  /// Địa chỉ truyền khi chạy, ưu tiên cao nhất:
  /// flutter run --dart-define=API_URL=http://192.168.1.x:3000/api/v1
  static const String _envBaseUrl = String.fromEnvironment('API_URL');

  /// Địa chỉ dùng cho bản phát hành (cần bật ngrok trên máy chạy backend).
  static const String _releaseBaseUrl =
      'https://citadel-submitter-fretted.ngrok-free.dev/api/v1';

  static String _defaultBaseUrl() {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (!kDebugMode) return _releaseBaseUrl;
    // Chạy thử: gọi thẳng backend trên máy tính.
    // Máy ảo Android thấy máy tính qua địa chỉ 10.0.2.2.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3000/api/v1';
    }
    return 'http://127.0.0.1:3000/api/v1';
  }

  String _baseUrl = _defaultBaseUrl();
  String? _token;
  JsonMap? _currentUser;

  /// Đường dẫn cảnh báo AI đã dò được, dùng trong AiApi.
  String? _resolvedAlertsPath;

  String get baseUrl => _baseUrl;
  String? get token => _token;
  JsonMap? get currentUser => _currentUser;
  UserProfile? get userProfile =>
      _currentUser != null ? UserProfile.fromJson(_currentUser!) : null;

  bool get isAuthenticated => _token != null && _token!.isNotEmpty;

  /// Gọi khi máy chủ từ chối phiên đang dùng, để đưa người dùng về đăng nhập.
  VoidCallback? onSessionExpired;

  // ==================== LƯU PHIÊN ĐĂNG NHẬP ====================

  static const _tokenKey = 'session_token';
  static const _userKey = 'session_user';
  static const _serverKey = 'session_server';

  /// Khôi phục phiên đã lưu khi mở app. Trả về true nếu có phiên để dùng.
  /// Không chờ mạng: phiên hết hạn sẽ được phát hiện ở yêu cầu đầu tiên.
  Future<bool> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenKey) ?? '';
      if (token.isEmpty) return false;
      final user = jsonDecode(prefs.getString(_userKey) ?? '{}');
      final server = prefs.getString(_serverKey) ?? '';
      _token = token;
      _currentUser = user is Map ? JsonMap.from(user) : {};
      // Địa chỉ truyền bằng --dart-define vẫn được ưu tiên
      if (server.isNotEmpty && _envBaseUrl.isEmpty) _baseUrl = server;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Không đọc được phiên đăng nhập đã lưu: $e');
      return false;
    }
  }

  /// Ghi phiên hiện tại xuống máy; đã đăng xuất thì xóa.
  Future<void> _persistSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = _token;
      if (token == null) {
        await Future.wait([
          prefs.remove(_tokenKey),
          prefs.remove(_userKey),
          prefs.remove(_serverKey),
        ]);
        return;
      }
      await Future.wait([
        prefs.setString(_tokenKey, token),
        prefs.setString(_userKey, jsonEncode(_currentUser ?? {})),
        // Chỉ nhớ địa chỉ máy chủ khi người dùng đã tự đổi
        if (_baseUrl != _defaultBaseUrl())
          prefs.setString(_serverKey, _baseUrl)
        else
          prefs.remove(_serverKey),
      ]);
    } catch (e) {
      debugPrint('Không lưu được phiên đăng nhập: $e');
    }
  }

  /// Tự động suy ra WebSocket URL tương ứng từ REST API Base URL
  String get wsUrl {
    String root = _baseUrl;
    if (root.endsWith('/api/v1')) {
      root = root.substring(0, root.length - 7);
    }
    if (root.startsWith('https://')) {
      root = root.replaceFirst('https://', 'wss://');
    } else if (root.startsWith('http://')) {
      root = root.replaceFirst('http://', 'ws://');
    }
    return '$root/ws';
  }

  /// ID của Chủ hộ (dùng để lọc cảnh báo AI & dữ liệu Multi-tenant)
  String get householdOwnerId {
    final ownerId = _currentUser?['owner_id']?.toString() ?? '';
    if (ownerId.isNotEmpty) return ownerId;
    return _currentUser?['id']?.toString() ?? '';
  }

  String get currentUserRole {
    final raw = _currentUser?['role'] ?? _currentUser?['role_name'] ?? 'Member';
    return raw.toString().trim();
  }

  bool get isAdmin {
    final r = currentUserRole.toLowerCase();
    return r == 'owner' || r == 'admin';
  }

  /// Khách không được dùng sổ sức khỏe.
  bool get canUseHealth => currentUserRole.toLowerCase() != 'guest';

  /// Người đang đăng nhập và được nhận SOS, cảnh báo sức khỏe; null là không có.
  String? get healthUserId {
    if (!isAuthenticated || !canUseHealth) return null;
    return _currentUser?['id']?.toString();
  }

  void updateBaseUrl(String wsOrHttpUrl) {
    String clean = wsOrHttpUrl.trim();
    if (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.startsWith('ws://')) {
      clean = clean.replaceFirst('ws://', 'http://');
    } else if (clean.startsWith('wss://')) {
      clean = clean.replaceFirst('wss://', 'https://');
    }
    if (clean.endsWith('/ws')) {
      clean = clean.substring(0, clean.length - 3);
    }
    if (!clean.endsWith('/api/v1')) {
      clean = '$clean/api/v1';
    }
    _baseUrl = clean;
    notifyListeners();
    if (isAuthenticated) _persistSession();
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  JsonMap _decodeJwtPayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return {};
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final map = jsonDecode(decoded);
      if (map is Map) return JsonMap.from(map);
    } catch (_) {}
    return {};
  }

  dynamic _parseResponse(http.Response res) {
    // Chỉ yêu cầu có gửi token mới là "hết phiên"; 401 khi đăng nhập là sai
    // mật khẩu và được báo bằng nội dung của máy chủ ở bên dưới.
    final sentAuth = res.request?.headers['Authorization'];
    if (res.statusCode == 401 && sentAuth != null) {
      if (sentAuth == 'Bearer $_token') {
        logout();
        onSessionExpired?.call();
      }
      throw Exception('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
    }

    final bodyText = utf8.decode(res.bodyBytes);
    dynamic decoded;

    if (bodyText.isNotEmpty) {
      try {
        decoded = jsonDecode(bodyText);
      } catch (_) {
        decoded = null;
      }
    }

    if (res.statusCode >= 200 && res.statusCode <= 299) {
      return decoded;
    }

    String errorMsg = 'Lỗi máy chủ (${res.statusCode})';
    if (decoded is Map && decoded['error'] != null) {
      errorMsg = decoded['error'].toString();
    } else if (decoded is Map && decoded['message'] != null) {
      errorMsg = decoded['message'].toString();
    } else if (bodyText.isNotEmpty) {
      errorMsg = bodyText;
    }
    throw Exception(errorMsg);
  }

  Future<http.Response> _send(
    String method,
    String path, [
    Object? body,
  ]) async {
    final req = http.Request(method, Uri.parse('$_baseUrl$path'))
      ..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    // http.get/post tạo client riêng cho từng lần gọi, ở đây cũng vậy
    final client = http.Client();
    try {
      return await http.Response.fromStream(await client.send(req));
    } on http.ClientException {
      throw Exception('Không kết nối được máy chủ. Hãy thử lại.');
    } finally {
      client.close();
    }
  }

  Future<dynamic> _request(String method, String path, [Object? body]) async =>
      _parseResponse(await _send(method, path, body));

  JsonList _maps(dynamic data) => data is List
      ? data.map((e) => JsonMap.from(e as Map)).toList()
      : <JsonMap>[];

  // ==================== ĐĂNG NHẬP ====================

  Future<void> login(String email, String password) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    final data = _parseResponse(res);
    if (data is Map) {
      _token = data['token']?.toString() ?? data['access_token']?.toString();
      final jwtClaims = _token != null
          ? _decodeJwtPayload(_token!)
          : <String, dynamic>{};

      if (data['user'] is Map) {
        _currentUser = JsonMap.from(data['user']);
      } else {
        _currentUser = {
          'id': data['id'] ?? jwtClaims['sub'] ?? jwtClaims['id'] ?? '',
          'owner_id': data['owner_id'] ?? jwtClaims['owner_id'] ?? '',
          'email': data['email'] ?? jwtClaims['email'] ?? email,
          'name':
              data['name'] ??
              data['full_name'] ??
              jwtClaims['name'] ??
              email.split('@').first,
          'full_name':
              data['full_name'] ??
              data['name'] ??
              jwtClaims['full_name'] ??
              email.split('@').first,
          'role':
              data['role'] ??
              data['role_name'] ??
              jwtClaims['role'] ??
              jwtClaims['role_name'] ??
              'Member',
        };
      }
      notifyListeners();
      await _persistSession();
      // Đồng bộ lại thông tin mới nhất từ /auth/me
      await fetchCurrentUser().catchError((_) {});
    }
  }

  /// Đăng ký tài khoản Chủ nhà (Owner) mới giống luồng Web
  Future<void> register(String fullName, String email, String password) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': fullName,
        'full_name': fullName,
        'email': email,
        'password': password,
      }),
    );
    _parseResponse(res);
  }

  Future<void> fetchCurrentUser() async {
    if (!isAuthenticated) return;
    final sentToken = _token;
    final res = await http.get(
      Uri.parse('$_baseUrl/auth/me'),
      headers: _headers,
    );
    final data = _parseResponse(res);
    // Đã đăng xuất hoặc đổi tài khoản trong lúc chờ thì bỏ kết quả này
    if (_token != sentToken) return;
    if (data is Map) {
      final userMap = data['user'] is Map
          ? JsonMap.from(data['user'])
          : JsonMap.from(data);
      _currentUser = {...?_currentUser, ...userMap};
      notifyListeners();
      await _persistSession();
    }
  }

  Future<JsonMap> forgotPassword(String email) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/forgot-password'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim()}),
    );
    final data = _parseResponse(res);
    if (data is Map) {
      return JsonMap.from(data);
    }
    return {'message': 'Mã OTP đã được gửi.'};
  }

  Future<String> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/reset-password'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'otp': otp.trim(),
        'new_password': newPassword,
      }),
    );
    final data = _parseResponse(res);
    if (data is Map && data['message'] != null) {
      return data['message'].toString();
    }
    return 'Đặt lại mật khẩu thành công.';
  }

  /// Người dùng bấm đăng xuất: hủy phiên ở máy chủ rồi xóa trên máy.
  /// Mất mạng thì vẫn đăng xuất trên máy này.
  void signOut() {
    if (_token != null) {
      http.post(Uri.parse('$_baseUrl/auth/logout'), headers: _headers).ignore();
    }
    logout();
  }

  void logout() {
    _token = null;
    _currentUser = null;
    notifyListeners();
    _persistSession();
  }
}
