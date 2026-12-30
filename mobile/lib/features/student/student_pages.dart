import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/jalali.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../core/widgets.dart';
import 'check_in_screen.dart';

class StudentDashboard extends StatelessWidget {
  const StudentDashboard({super.key});

  @override
  Widget build(BuildContext context) => AsyncList<ClassSession>(
        load: context.read<Repository>().activeSessions,
        emptyText: 'در حال حاضر جلسه‌ی فعالی ندارید.\nبرای بررسی دوباره، صفحه را پایین بکشید.',
        itemBuilder: (context, s, reload) => Card(
          child: ListTile(
            leading: Icon(s.attended ? Icons.check_circle : Icons.sensors, color: s.attended ? Colors.green : null),
            title: Text(s.courseTitle),
            subtitle: Text(s.attended ? 'حضور شما ثبت شده است' : formatJalaliTime(s.startedAt)),
            trailing: s.attended
                ? null
                : FilledButton(
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CheckInScreen(session: s)));
                      await reload();
                    },
                    child: const Text('ثبت حضور'),
                  ),
          ),
        ),
      );
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) => AsyncList<HistoryItem>(
        load: context.read<Repository>().history,
        emptyText: 'هنوز سابقه‌ای ثبت نشده است.',
        itemBuilder: (context, h, _) => Card(
          child: ListTile(
            title: Text(h.courseTitle),
            subtitle: Text(formatJalaliTime(h.startedAt)),
            trailing: Chip(
              label: Text(h.present ? 'حاضر' : 'غایب'),
              backgroundColor: (h.present ? Colors.green : Colors.red).withValues(alpha: 0.15),
            ),
          ),
        ),
      );
}
