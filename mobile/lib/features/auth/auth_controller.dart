import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/repository.dart';

enum AuthStatus { loading, signedOut, signedIn, offline }

class AuthController extends ChangeNotifier {
  AuthController(this.repository) {
    repository.api.onSessionExpired = () => _set(AuthStatus.signedOut);
  }
  final Repository repository;
  AuthStatus status = AuthStatus.loading;
  User? user;

  void _set(AuthStatus next, [User? value]) {
    status = next;
    user = value;
    notifyListeners();
  }

  Future<void> restore() async {
    _set(AuthStatus.loading);
    if (await repository.api.tokens.read('refresh') == null) return _set(AuthStatus.signedOut);
    try {
      _set(AuthStatus.signedIn, await repository.me());
    } on ApiException catch (e) {
      _set(e.status == 401 ? AuthStatus.signedOut : AuthStatus.offline);
    }
  }

  Future<void> login(String username, String password) async {
    await repository.api.login(username.trim(), password);
    _set(AuthStatus.signedIn, await repository.me());
  }

  Future<void> logout() async {
    await repository.api.logout();
    _set(AuthStatus.signedOut);
  }
}
