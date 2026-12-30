import 'package:flutter/material.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/platform.dart';
import 'core/repository.dart';
import 'features/auth/auth_controller.dart';

/// Override with --dart-define=API_BASE_URL=https://example.org
/// The default reaches the host machine from the Android emulator.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = Repository(ApiClient(baseUrl: apiBaseUrl, tokens: const SecureTokenStore()));
  final auth = AuthController(repository)..restore();
  runApp(SmartAttendanceApp(repository: repository, auth: auth));
}
