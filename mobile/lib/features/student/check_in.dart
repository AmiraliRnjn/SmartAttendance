/// The check-in flow as plain Dart: hardware sits behind interfaces so it can be tested.
library;

import '../../core/api_client.dart';

const beaconAppPrefix = '5a77a77e';

class QrData {
  const QrData(this.raw, this.sessionId);
  final String raw, sessionId;

  /// Cheap local check only; the server verifies the signature and expiry.
  static QrData parse(String raw) {
    final parts = raw.split(':');
    final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
    if (parts.length != 4 || parts[0] != 'SA1' || !uuid.hasMatch(parts[1])) {
      throw const ApiException('qr_foreign', 'این کد مربوط به سامانه‌ی حضور و غیاب نیست.');
    }
    return QrData(raw, parts[1]);
  }
}

class BeaconReading {
  const BeaconReading(this.uuid, this.samples);
  final String uuid;
  final List<int> samples;
}

/// True when [serviceUuid] is a beacon of the given session.
bool isSessionBeacon(String serviceUuid, String sessionId) =>
    serviceUuid.toLowerCase().replaceAll('-', '').startsWith('$beaconAppPrefix${sessionId.substring(0, 8)}');

/// Groups sightings by UUID. The newest UUID wins, as it survives rotation longest.
class BeaconCollector {
  BeaconCollector(this.sessionId);
  final String sessionId;
  final Map<String, List<int>> _samples = {};
  String? _latest;

  void add(Iterable<String> serviceUuids, int? rssi) {
    if (rssi == null || rssi < -127 || rssi > 20) return;
    for (final uuid in serviceUuids) {
      if (!isSessionBeacon(uuid, sessionId)) continue;
      final list = _samples.putIfAbsent(uuid, () => []);
      if (list.length < 50) list.add(rssi);
      _latest = uuid;
    }
  }

  bool get isEnough => (_samples[_latest]?.length ?? 0) >= 7;

  BeaconReading? get result => _latest == null ? null : BeaconReading(_latest!, List.of(_samples[_latest]!));
}

class Position {
  const Position(this.latitude, this.longitude, this.accuracy);
  final double latitude, longitude, accuracy;
}

abstract class BeaconScanner {
  Future<BeaconReading?> scan(String sessionId);
}

abstract class Locator {
  Future<Position> current();
}

enum CheckInStep { beacon, location, sending }

class CheckInService {
  CheckInService({required this.scanner, required this.locator, required this.deviceId, required this.requiresLocation, required this.submit});
  final BeaconScanner scanner;
  final Locator locator;
  final Future<String> Function() deviceId;
  final Future<bool> Function(String sessionId) requiresLocation;
  final Future<void> Function(Map<String, Object?> body) submit;

  Future<void> run(String qrText, {void Function(CheckInStep)? onStep}) async {
    final qr = QrData.parse(qrText);
    onStep?.call(CheckInStep.beacon);
    final beacon = await scanner.scan(qr.sessionId);
    if (beacon == null) {
      throw const ApiException('beacon_not_found', 'سیگنال بلوتوث کلاس پیدا نشد. نزدیک‌تر شوید و دوباره اسکن کنید.');
    }
    Position? position;
    if (await requiresLocation(qr.sessionId)) {
      onStep?.call(CheckInStep.location);
      position = await locator.current();
    }
    onStep?.call(CheckInStep.sending);
    await submit({
      'session_id': qr.sessionId,
      'qr': qr.raw,
      'ble_uuid': beacon.uuid,
      'rssi_samples': beacon.samples,
      'device_id': await deviceId(),
      if (position != null) ...{'latitude': position.latitude, 'longitude': position.longitude, 'accuracy': position.accuracy},
    });
  }
}
