import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.code, this.message, [this.status = 0]);
  final String code, message;
  final int status;
  @override
  String toString() => message;
}

/// Where tokens live. The app uses the platform keystore; tests use memory.
abstract class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// JSON over HTTP with JWT attach, single-flight refresh and uniform errors.
class ApiClient {
  ApiClient({required this.baseUrl, required this.tokens, http.Client? client, this.timeout = const Duration(seconds: 10)})
      : _http = client ?? http.Client();

  final String baseUrl;
  final TokenStore tokens;
  final Duration timeout;
  final http.Client _http;
  Future<bool>? _refreshing;

  /// Called when the refresh token is no longer usable.
  void Function()? onSessionExpired;

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Map<String, Object?> body = const {}]) => _send('POST', path, body: body);

  Future<void> login(String username, String password) async {
    final data = await _send('POST', 'auth/token/', body: {'username': username, 'password': password}, auth: false) as Map<String, dynamic>;
    await tokens.write('access', data['access'] as String);
    await tokens.write('refresh', data['refresh'] as String);
  }

  Future<void> logout() async {
    final refresh = await tokens.read('refresh');
    try {
      if (refresh != null) await post('auth/logout/', {'refresh': refresh});
    } on ApiException {
      // Offline logout still has to clear the device.
    } finally {
      await _clear();
    }
  }

  Future<void> _clear() async {
    await tokens.delete('access');
    await tokens.delete('refresh');
  }

  Future<dynamic> _send(String method, String path, {Map<String, Object?>? body, bool auth = true, bool retry = true}) async {
    final access = auth ? await tokens.read('access') : null;
    final request = http.Request(method, Uri.parse('$baseUrl/api/$path'));
    request.headers['Accept'] = 'application/json';
    if (access != null) request.headers['Authorization'] = 'Bearer $access';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(timeout)).timeout(timeout);
    } on TimeoutException {
      throw const ApiException('timeout', 'پاسخی از سرور دریافت نشد.');
    } catch (_) {
      throw const ApiException('network', 'ارتباط با سرور برقرار نشد. اینترنت را بررسی کنید.');
    }
    if (response.statusCode == 401 && auth) {
      if (retry && await _refresh()) return _send(method, path, body: body, retry: false);
      await _clear();
      onSessionExpired?.call();
    }
    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw ApiException('bad_response', 'پاسخ سرور نامعتبر بود.', response.statusCode);
      }
    }
    if (response.statusCode >= 400) {
      final map = data is Map ? data : const {};
      final wrongLogin = response.statusCode == 401 && !auth;
      throw ApiException(
        (map['code'] ?? 'error') as String,
        wrongLogin ? 'نام کاربری یا رمز عبور نادرست است.' : (map['detail'] ?? 'خطای سرور.') as String,
        response.statusCode,
      );
    }
    return data;
  }

  /// Refresh tokens rotate, so concurrent 401s must share one refresh call.
  Future<bool> _refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final refresh = await tokens.read('refresh');
    if (refresh == null) return false;
    try {
      final data = await _send('POST', 'auth/token/refresh/', body: {'refresh': refresh}, auth: false) as Map<String, dynamic>;
      await tokens.write('access', data['access'] as String);
      await tokens.write('refresh', data['refresh'] as String);
      return true;
    } on ApiException catch (e) {
      // A network problem must not log the user out.
      if (e.status == 401) return false;
      rethrow;
    }
  }
}
