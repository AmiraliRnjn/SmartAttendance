/// The only file that touches BLE, GPS and secure storage plugins.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart' show FlutterSecureStorage;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:universal_ble/universal_ble.dart';

import '../features/student/check_in.dart';
import '../features/teacher/live_session.dart';
import 'api_client.dart';

class SecureTokenStore implements TokenStore {
  const SecureTokenStore([this._storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage _storage;
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Random per-installation id, kept across logouts for device binding.
Future<String> installationId(TokenStore store) async {
  final saved = await store.read('device_id');
  if (saved != null) return saved;
  final random = Random.secure();
  final id = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  await store.write('device_id', id);
  return id;
}

class UniversalBleScanner implements BeaconScanner {
  /// Ask before the camera opens, so dialogs do not eat the QR lifetime.
  Future<void> prepare() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (_) {
      throw const ApiException('ble_permission', 'اجازه‌ی بلوتوث داده نشد.');
    }
    if (await UniversalBle.getBluetoothAvailabilityState() != AvailabilityState.poweredOn) {
      throw const ApiException('ble_off', 'بلوتوث را روشن کنید.');
    }
  }

  @override
  Future<BeaconReading?> scan(String sessionId) async {
    final collector = BeaconCollector(sessionId);
    final enough = Completer<void>();
    final subscription = UniversalBle.scanStream.listen((device) {
      collector.add(device.services, device.rssi);
      if (collector.isEnough && !enough.isCompleted) enough.complete();
    });
    try {
      await UniversalBle.startScan(platformConfig: PlatformConfig(android: AndroidOptions(scanMode: AndroidScanMode.lowLatency)));
      await enough.future.timeout(const Duration(seconds: 6), onTimeout: () {});
    } catch (e) {
      throw ApiException('ble_scan', 'اسکن بلوتوث انجام نشد: $e');
    } finally {
      await subscription.cancel();
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
    }
    return collector.result;
  }
}

class PeripheralAdvertiser implements BeaconAdvertiser {
  final _peripheral = FlutterBlePeripheral();

  @override
  Future<void> start(String uuid) async {
    if (!await _peripheral.isSupported) {
      throw const ApiException('ble_unsupported', 'این گوشی از ارسال بیکن بلوتوث پشتیبانی نمی‌کند.');
    }
    await _peripheral.stop();
    final state = await _peripheral.start(advertiseData: AdvertiseDataCore(serviceUuid: uuid));
    if (state != PeripheralBluetoothState.ready) {
      throw const ApiException('ble_advertise', 'ارسال بیکن فعال نشد. بلوتوث و دسترسی آن را بررسی کنید.');
    }
  }

  @override
  Future<void> stop() async => _peripheral.stop();
}

class GeoLocator implements Locator {
  Future<void> prepare() async {
    if (!await geo.Geolocator.isLocationServiceEnabled()) {
      throw const ApiException('location_off', 'موقعیت مکانی گوشی را روشن کنید.');
    }
    var permission = await geo.Geolocator.checkPermission();
    if (permission == geo.LocationPermission.denied) permission = await geo.Geolocator.requestPermission();
    if (permission == geo.LocationPermission.denied || permission == geo.LocationPermission.deniedForever) {
      throw const ApiException('location_permission', 'اجازه‌ی دسترسی به موقعیت داده نشد.');
    }
  }

  @override
  Future<Position> current() async {
    await prepare();
    final geo.Position p;
    try {
      p = await geo.Geolocator.getCurrentPosition(
          locationSettings: const geo.LocationSettings(accuracy: geo.LocationAccuracy.high, timeLimit: Duration(seconds: 8)));
    } on TimeoutException {
      throw const ApiException('location_timeout', 'موقعیت مکانی دریافت نشد.');
    }
    if (p.isMocked) throw const ApiException('location_mocked', 'موقعیت مکانی ساختگی پذیرفته نمی‌شود.');
    return Position(p.latitude, p.longitude, p.accuracy);
  }
}
