import 'dart:async';

import '../../core/models.dart';

abstract class BeaconAdvertiser {
  Future<void> start(String uuid);
  Future<void> stop();
}

/// Keeps the QR and the BLE beacon in step with the server's rotation.
class LiveSessionController {
  LiveSessionController({required this.fetch, required this.advertiser, required this.onChange});
  final Future<Challenge> Function() fetch;
  final BeaconAdvertiser advertiser;
  final void Function() onChange;

  Challenge? challenge;
  String? error, beaconError;
  bool _advertising = false, _stopped = true;
  int _generation = 0;
  Timer? _next, _expiry;

  Future<void> start() {
    _stopped = false;
    return _tick(++_generation);
  }

  Future<void> _tick(int generation) async {
    bool stale() => _stopped || generation != _generation;
    _next?.cancel();
    var wait = 3;
    try {
      final next = await fetch();
      if (stale()) return;
      final changed = next.bleUuid != challenge?.bleUuid;
      challenge = next;
      error = null;
      wait = next.refreshIn;
      _expiry?.cancel();
      // Never keep showing a code the server will refuse.
      _expiry = Timer(Duration(seconds: next.expiresIn), () {
        challenge = null;
        onChange();
      });
      onChange();
      if (changed || !_advertising) {
        try {
          await advertiser.start(next.bleUuid);
          _advertising = true;
          beaconError = null;
        } catch (e) {
          _advertising = false;
          beaconError = '$e';
        }
        // The screen may have closed while the radio was starting.
        if (_stopped) await advertiser.stop();
      }
    } catch (e) {
      if (stale()) return;
      error = '$e';
    }
    if (stale()) return;
    onChange();
    _next = Timer(Duration(seconds: wait), () => _tick(generation));
  }

  Future<void> stop() async {
    _stopped = true;
    _generation++;
    _next?.cancel();
    _expiry?.cancel();
    challenge = null;
    _advertising = false;
    try {
      await advertiser.stop();
    } catch (_) {
      // Stopping a radio that never started is harmless.
    }
  }
}
