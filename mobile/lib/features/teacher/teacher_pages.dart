import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/jalali.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../core/widgets.dart';
import 'live_session_screen.dart';
import 'report_screen.dart';

/// Courses with a start button, or "continue" when a session is already open.
class TeacherDashboard extends StatefulWidget {
  const TeacherDashboard({super.key});
  @override
  State<TeacherDashboard> createState() => _TeacherDashboardState();
}

class _TeacherDashboardState extends State<TeacherDashboard> {
  bool _busy = false;

  Future<List<(Course, ClassSession?)>> _load() async {
    final repo = context.read<Repository>();
    final (courses, active) = await (repo.courses(), repo.activeSessions()).wait;
    return [for (final c in courses) (c, active.where((s) => s.courseCode == c.code).firstOrNull)];
  }

  Future<void> _open(Course course, ClassSession? session, Future<void> Function() reload) async {
    if (_busy) return;
    final repo = context.read<Repository>();
    var target = session;
    if (target == null) {
      var requireLocation = false;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialog) => AlertDialog(
            title: Text('شروع جلسه‌ی ${course.title}'),
            content: SwitchListTile(
              title: const Text('بررسی موقعیت مکانی'),
              subtitle: course.hasLocation ? null : const Text('مختصات کلاس ثبت نشده است'),
              value: requireLocation,
              onChanged: course.hasLocation ? (v) => setDialog(() => requireLocation = v) : null,
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('شروع')),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _busy = true);
      try {
        target = await repo.startSession(course.id, requireLocation: requireLocation);
      } catch (e) {
        if (mounted) showError(context, e);
        await reload();
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (target == null || !mounted) return;
    final live = target;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LiveSessionScreen(session: live)));
    await reload();
  }

  @override
  Widget build(BuildContext context) => AsyncList<(Course, ClassSession?)>(
        load: _load,
        emptyText: 'درسی به شما اختصاص داده نشده است.',
        itemBuilder: (context, item, reload) {
          final (course, session) = item;
          return Card(
            child: ListTile(
              title: Text(course.title),
              subtitle: Text(session == null ? course.code : 'جلسه در حال برگزاری'),
              trailing: FilledButton(
                onPressed: _busy ? null : () => _open(course, session, reload),
                child: Text(session == null ? 'شروع جلسه' : 'ادامه'),
              ),
            ),
          );
        },
      );
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) => AsyncList<ClassSession>(
        load: context.read<Repository>().sessions,
        emptyText: 'هنوز جلسه‌ای برگزار نشده است.',
        itemBuilder: (context, s, _) => Card(
          child: ListTile(
            title: Text(s.courseTitle),
            subtitle: Text(formatJalaliTime(s.startedAt)),
            trailing: s.isOpen ? const Chip(label: Text('فعال')) : null,
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReportScreen(session: s))),
          ),
        ),
      );
}
