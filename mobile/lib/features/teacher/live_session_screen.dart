import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/models.dart';
import '../../core/platform.dart';
import '../../core/repository.dart';
import '../../core/widgets.dart';
import 'live_session.dart';
import 'report_screen.dart';

class LiveSessionScreen extends StatefulWidget {
  const LiveSessionScreen({super.key, required this.session});
  final ClassSession session;
  @override
  State<LiveSessionScreen> createState() => _LiveSessionScreenState();
}

class _LiveSessionScreenState extends State<LiveSessionScreen> with WidgetsBindingObserver {
  late final Repository _repo = context.read<Repository>();
  late final LiveSessionController _live = LiveSessionController(
    fetch: () => _repo.challenge(widget.session.id),
    advertiser: PeripheralAdvertiser(),
    onChange: () {
      if (mounted) setState(() {});
    },
  );
  Timer? _poll;
  int? _present, _total;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  void _resume() {
    unawaited(WakelockPlus.enable());
    unawaited(_live.start());
    _count();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _count());
  }

  void _pause() {
    _poll?.cancel();
    unawaited(_live.stop());
    unawaited(WakelockPlus.disable());
  }

  Future<void> _count() async {
    try {
      final rows = await _repo.report(widget.session.id);
      if (mounted) {
        setState(() {
          _present = rows.where((r) => r.present).length;
          _total = rows.length;
        });
      }
    } catch (_) {
      // The challenge loop already reports connectivity problems.
    }
  }

  // Advertising is only reliable in the foreground (and required on iOS).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pause();
    if (state == AppLifecycleState.resumed) _resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pause();
    super.dispose();
  }

  Future<void> _end() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text('جلسه پایان یابد؟ پس از آن ثبت حضور ممکن نیست.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('پایان جلسه')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repo.endSession(widget.session.id);
      if (mounted) {
        await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => ReportScreen(session: widget.session)));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final challenge = _live.challenge;
    final error = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: Text(widget.session.courseTitle)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(
          child: challenge == null
              ? const SizedBox.square(dimension: 280, child: Center(child: CircularProgressIndicator()))
              : QrImageView(data: challenge.qr, size: 280, backgroundColor: Colors.white),
        ),
        const SizedBox(height: 8),
        if (_live.error != null) Text(_live.error!, textAlign: TextAlign.center, style: TextStyle(color: error)),
        ListTile(
          leading: Icon(_live.beaconError == null ? Icons.bluetooth_searching : Icons.bluetooth_disabled),
          title: Text(_live.beaconError ?? (challenge == null ? 'در انتظار…' : 'بیکن بلوتوث فعال است')),
        ),
        ListTile(
          leading: const Icon(Icons.groups_outlined),
          title: Text(_present == null ? 'در حال شمارش…' : 'حاضر: $_present از $_total'),
          trailing: TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReportScreen(session: widget.session))),
            child: const Text('فهرست'),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _end, icon: const Icon(Icons.stop_circle_outlined), label: const Text('پایان جلسه')),
      ]),
    );
  }
}
