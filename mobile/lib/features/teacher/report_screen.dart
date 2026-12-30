import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../core/widgets.dart';

/// Present and absent students, with manual marking as the no-BLE fallback.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.session});
  final ClassSession session;

  Future<void> _mark(BuildContext context, ReportRow row, Future<void> Function() reload) async {
    final repo = context.read<Repository>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text('حضور ${row.fullName} به صورت دستی ثبت شود؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('ثبت')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await repo.markPresent(session.id, row.studentId);
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('حاضر و غایب - ${session.courseTitle}')),
        body: AsyncList<ReportRow>(
          load: () => context.read<Repository>().report(session.id),
          emptyText: 'دانشجویی در این درس ثبت‌نام نکرده است.',
          itemBuilder: (context, row, reload) => ListTile(
            leading: Icon(row.present ? Icons.check_circle : Icons.cancel, color: row.present ? Colors.green : Colors.red),
            title: Text(row.fullName),
            subtitle: Text('${row.studentNumber}${row.manual ? ' • ثبت دستی' : ''}'),
            trailing: row.present ? null : TextButton(onPressed: () => _mark(context, row, reload), child: const Text('ثبت دستی')),
          ),
        ),
      );
}
