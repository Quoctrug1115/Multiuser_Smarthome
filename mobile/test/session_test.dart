import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(http.Request req, Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      request: req, // client thật luôn gắn kèm, MockClient thì không
      headers: {'content-type': 'application/json'},
    );

const _user = {'id': 'u1', 'full_name': 'Chủ nhà', 'role': 'Owner'};

/// Máy chủ giả: đúng mật khẩu là "dung123", token hợp lệ là "tok".
Future<T> _withServer<T>(
  Future<T> Function() body, {
  bool tokenValid = true,
  bool offline = false,
}) => http.runWithClient(
  body,
  () => MockClient((req) async {
    if (offline) throw http.ClientException('mất mạng');
    if (req.url.path.endsWith('/auth/login')) {
      return jsonDecode(req.body)['password'] == 'dung123'
          ? _json(req, {'token': 'tok', 'user': _user})
          : _json(req, {'error': 'Email hoặc mật khẩu không chính xác'}, 401);
    }
    final ok = tokenValid && req.headers['Authorization'] == 'Bearer tok';
    return ok ? _json(req, _user) : _json(req, {'error': 'expired'}, 401);
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = ApiService();
  var expired = 0;

  Future<String?> savedToken() async =>
      (await SharedPreferences.getInstance()).getString('session_token');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api.logout();
    await pumpEventQueue();
    expired = 0;
    api.onSessionExpired = () => expired++;
  });

  test('đăng nhập xong thì phiên được lưu, đăng xuất thì xóa', () async {
    await _withServer(() => api.login('a@b.vn', 'dung123'));
    expect(api.isAuthenticated, isTrue);
    expect(await savedToken(), 'tok');

    api.logout();
    await pumpEventQueue();
    expect(await savedToken(), isNull);
    expect(await api.restoreSession(), isFalse);
  });

  test('sai mật khẩu báo đúng lời của máy chủ', () async {
    await expectLater(
      _withServer(() => api.login('a@b.vn', 'sai')),
      throwsA(
        predicate((e) => '$e'.contains('Email hoặc mật khẩu không chính xác')),
      ),
    );
    expect(expired, 0);
    expect(await savedToken(), isNull);
  });

  group('mở lại app khi đã có phiên', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'session_token': 'tok',
        'session_user': jsonEncode(_user),
      });
    });

    test('khôi phục được người dùng', () async {
      expect(await api.restoreSession(), isTrue);
      expect(api.currentUserRole, 'Owner');
      await _withServer(api.fetchCurrentUser);
      expect(expired, 0);
    });

    test('token hết hạn thì xóa phiên và về đăng nhập đúng một lần', () async {
      await api.restoreSession();
      await expectLater(
        _withServer(api.fetchCurrentUser, tokenValid: false),
        throwsException,
      );
      await pumpEventQueue();
      expect(expired, 1);
      expect(api.isAuthenticated, isFalse);
      expect(await savedToken(), isNull);
    });

    test('mất mạng thì vẫn giữ phiên', () async {
      await api.restoreSession();
      await expectLater(
        _withServer(api.fetchCurrentUser, offline: true),
        throwsException,
      );
      expect(api.isAuthenticated, isTrue);
      expect(await savedToken(), 'tok');
    });
  });

  test('nhớ địa chỉ máy chủ người dùng đã đổi', () async {
    final original = api.baseUrl;
    await _withServer(() => api.login('a@b.vn', 'dung123'));
    api.updateBaseUrl('http://10.1.1.1:3000');
    await pumpEventQueue();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('session_server'), 'http://10.1.1.1:3000/api/v1');
    api.updateBaseUrl(original);
    await pumpEventQueue();
    expect(prefs.getString('session_server'), isNull);
  });
}
