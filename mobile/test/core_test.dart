import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/api_client.dart';
import 'package:mobile/core/jalali.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/features/student/check_in.dart';
import 'package:mobile/features/teacher/live_session.dart';

import 'fakes.dart';

const session = '1234abcd-1111-2222-3333-444455556666';
const beacon = '5a77a77e-1234-abcd-9999-000011112222';

class FakeScanner implements BeaconScanner {
  FakeScanner(this.reading);
  final BeaconReading? reading;
  @override
  Future<BeaconReading?> scan(String sessionId) async => reading;
}

class FakeLocator implements Locator {
  @override
  Future<Position> current() async => const Position(1, 2, 3);
}

class FakeAdvertiser implements BeaconAdvertiser {
  final log = <String>[];
  @override
  Future<void> start(String uuid) async => log.add(uuid);
  @override
  Future<void> stop() async => log.add('stop');
}

http.Response reply(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  test('parses models', () {
    final user = User.fromJson({'username': 'a', 'full_name': 'A', 'role': 'teacher', 'number': '7'});
    expect(user.role, Role.teacher);
  });

  test('converts dates to Jalali', () {
    expect(formatJalali(DateTime(2026, 3, 21)), '1405/01/01');
    expect(formatJalali(DateTime(2026, 12, 30)), '1405/10/09');
    expect(formatJalali(DateTime(2025, 3, 20)), '1403/12/30');
  });

  test('concurrent 401s refresh only once', () async {
    var refreshes = 0;
    final store = MemoryStore({'access': 'old', 'refresh': 'r1'});
    final api = ApiClient(baseUrl: 'http://x', tokens: store, client: MockClient((request) async {
      if (request.url.path.endsWith('refresh/')) {
        refreshes++;
        return reply({'access': 'new', 'refresh': 'r2'});
      }
      return request.headers['Authorization'] == 'Bearer new' ? reply([]) : reply({'code': 'x'}, 401);
    }));
    await Future.wait([api.get('courses/'), api.get('courses/')]);
    expect(refreshes, 1);
    expect(await store.read('refresh'), 'r2');
  });

  test('wrong password gives a readable error', () async {
    final api = ApiClient(baseUrl: 'http://x', tokens: MemoryStore(), client: MockClient((_) async => reply({}, 401)));
    await expectLater(api.login('a', 'b'), throwsA(isA<ApiException>()));
  });

  test('network failure is wrapped and keeps the tokens', () async {
    final store = MemoryStore({'access': 'a', 'refresh': 'r'});
    final api = ApiClient(baseUrl: 'http://x', tokens: store, client: MockClient((_) async => throw http.ClientException('down')));
    await expectLater(api.get('courses/'), throwsA(isA<ApiException>()));
    expect(await store.read('refresh'), 'r');
  });

  test('beacon collector ignores other sessions and weak input', () {
    final collector = BeaconCollector(session)
      ..add(['5a77a77e-ffff-ffff-0000-000000000000'], -40)
      ..add([beacon], null)
      ..add([beacon], -60)
      ..add([beacon], -64);
    expect(collector.result!.uuid, beacon);
    expect(collector.result!.samples, [-60, -64]);
  });

  CheckInService service(BeaconReading? reading, List<Map<String, Object?>> sent, {bool location = false}) => CheckInService(
        scanner: FakeScanner(reading),
        locator: FakeLocator(),
        deviceId: () async => 'device-000000000001',
        requiresLocation: (_) async => location,
        submit: (body) async => sent.add(body),
      );

  test('check-in sends every signal', () async {
    final sent = <Map<String, Object?>>[];
    await service(const BeaconReading(beacon, [-60]), sent, location: true).run('SA1:$session:c:s');
    expect(sent.single['ble_uuid'], beacon);
    expect(sent.single['latitude'], 1);
  });

  test('check-in stops without a beacon or with a foreign QR', () async {
    final sent = <Map<String, Object?>>[];
    await expectLater(service(null, sent).run('SA1:$session:c:s'), throwsA(isA<ApiException>()));
    await expectLater(service(null, sent).run('https://example.com'), throwsA(isA<ApiException>()));
    expect(sent, isEmpty);
  });

  test('live session advertises the beacon and stops', () async {
    final advertiser = FakeAdvertiser();
    final live = LiveSessionController(
      fetch: () async => const Challenge(qr: 'q', bleUuid: beacon, expiresIn: 30, refreshIn: 20),
      advertiser: advertiser,
      onChange: () {},
    );
    await live.start();
    expect(live.challenge!.qr, 'q');
    await live.stop();
    expect(advertiser.log, [beacon, 'stop']);
    expect(live.challenge, isNull);
  });
}
