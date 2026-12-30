import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/platform.dart';
import '../../core/repository.dart';
import 'check_in.dart';

/// Permissions first, then camera, then beacon and server verification.
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({super.key, required this.session});
  final ClassSession session;
  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

enum _Phase { preparing, scanning, working, success, failed }

class _CheckInScreenState extends State<CheckInScreen> {
  final _scanner = UniversalBleScanner();
  final _locator = GeoLocator();
  _Phase _phase = _Phase.preparing;
  String _message = 'آماده‌سازی…';

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  void _show(_Phase phase, [String message = '']) {
    if (mounted) {
      setState(() {
        _phase = phase;
        _message = message;
      });
    }
  }

  Future<void> _prepare() async {
    _show(_Phase.preparing, 'آماده‌سازی…');
    try {
      await _scanner.prepare();
      if (widget.session.requireLocation) await _locator.prepare();
      _show(_Phase.scanning);
    } catch (e) {
      _show(_Phase.failed, '$e');
    }
  }

  Future<void> _onQr(String text) async {
    // The camera reports the same code many times; handle only the first.
    if (_phase != _Phase.scanning) return;
    _show(_Phase.working, 'کد خوانده شد…');
    final repository = context.read<Repository>();
    final service = CheckInService(
      scanner: _scanner,
      locator: _locator,
      deviceId: () => installationId(repository.api.tokens),
      requiresLocation: (id) async {
        if (id != widget.session.id) {
          throw const ApiException('qr_wrong_session', 'این کد برای جلسه‌ی دیگری است.');
        }
        return widget.session.requireLocation;
      },
      submit: repository.verify,
    );
    try {
      await service.run(text, onStep: (step) => _show(_Phase.working, switch (step) {
            CheckInStep.beacon => 'در حال جست‌وجوی سیگنال کلاس…',
            CheckInStep.location => 'در حال دریافت موقعیت…',
            CheckInStep.sending => 'در حال ثبت حضور…',
          }));
      _show(_Phase.success, 'حضور شما ثبت شد.');
    } catch (e) {
      _show(_Phase.failed, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.session.courseTitle)),
        body: _phase == _Phase.scanning
            ? Column(children: [
                const Padding(padding: EdgeInsets.all(16), child: Text('کد QR نمایش‌داده‌شده توسط استاد را اسکن کنید.')),
                Expanded(child: _QrCamera(onText: _onQr)),
              ])
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    switch (_phase) {
                      _Phase.success => const Icon(Icons.check_circle, size: 96, color: Colors.green),
                      _Phase.failed => Icon(Icons.error, size: 96, color: Theme.of(context).colorScheme.error),
                      _ => const CircularProgressIndicator(),
                    },
                    const SizedBox(height: 16),
                    Text(_message, textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    if (_phase == _Phase.failed) FilledButton(onPressed: _prepare, child: const Text('تلاش دوباره')),
                    if (_phase == _Phase.success) FilledButton(onPressed: () => Navigator.pop(context), child: const Text('بازگشت')),
                  ]),
                ),
              ),
      );
}

class _QrCamera extends StatefulWidget {
  const _QrCamera({required this.onText});
  final void Function(String) onText;
  @override
  State<_QrCamera> createState() => _QrCameraState();
}

class _QrCameraState extends State<_QrCamera> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          for (final code in capture.barcodes) {
            final value = code.rawValue;
            if (value != null) return widget.onText(value);
          }
        },
      );
}
