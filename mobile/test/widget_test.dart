import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app.dart';
import 'package:mobile/core/api_client.dart';
import 'package:mobile/core/repository.dart';
import 'package:mobile/features/auth/auth_controller.dart';

import 'fakes.dart';

http.Response reply(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

Future<void> pumpApp(WidgetTester tester, Future<http.Response> Function(http.Request) handler) async {
  final repository = Repository(ApiClient(baseUrl: 'http://x', tokens: MemoryStore(), client: MockClient(handler)));
  final auth = AuthController(repository)..restore();
  await tester.pumpWidget(SmartAttendanceApp(repository: repository, auth: auth));
  await tester.pumpAndSettle();
}

Future<void> login(WidgetTester tester) async {
  await tester.enterText(find.byType(EditableText).at(0), 'student1');
  await tester.enterText(find.byType(EditableText).at(1), 'secret');
  await tester.tap(find.text('ورود'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('student logs in and sees the empty dashboard', (tester) async {
    await pumpApp(tester, (request) async {
      final path = request.url.path;
      if (path.endsWith('auth/token/')) return reply({'access': 'a', 'refresh': 'r'});
      if (path.endsWith('auth/me/')) return reply({'username': 'student1', 'full_name': 'S', 'role': 'student'});
      return reply([]);
    });
    await login(tester);
    expect(find.textContaining('جلسه‌ی فعالی ندارید'), findsOneWidget);
  });

  testWidgets('wrong password shows an error', (tester) async {
    await pumpApp(tester, (_) async => reply({}, 401));
    await login(tester);
    expect(find.textContaining('نادرست'), findsOneWidget);
  });
}
