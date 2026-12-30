import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../core/widgets.dart';
import 'auth/auth_controller.dart';
import 'student/student_pages.dart';
import 'teacher/teacher_pages.dart';

/// Role-aware shell: bottom navigation for students and teachers.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user!;
    final repo = context.read<Repository>();
    final student = user.role == Role.student;

    final pages = <(String, IconData, Widget)>[
      if (student) ('خانه', Icons.home_outlined, const StudentDashboard()),
      if (user.role == Role.teacher) ('جلسات', Icons.qr_code, const TeacherDashboard()),
      if (user.role != Role.admin)
        ('درس‌ها', Icons.menu_book_outlined, AsyncList<Course>(
          load: repo.courses,
          emptyText: 'درسی برای شما ثبت نشده است.',
          itemBuilder: (context, c, _) => Card(
            child: ListTile(
              title: Text(c.title),
              subtitle: Text([c.code, if (student) c.teacherName, c.classroom].where((s) => s.isNotEmpty).join(' • ')),
            ),
          ),
        )),
      if (student) ('سوابق', Icons.history, const HistoryPage()),
      if (user.role == Role.teacher) ('گزارش‌ها', Icons.assessment_outlined, const ReportsPage()),
      ('پروفایل', Icons.person_outline, ProfilePage(user: user)),
    ];
    final index = _index.clamp(0, pages.length - 1);
    return Scaffold(
      appBar: AppBar(title: Text(pages[index].$1)),
      body: KeyedSubtree(key: ValueKey(index), child: pages[index].$3),
      bottomNavigationBar: pages.length < 2
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [for (final p in pages) NavigationDestination(icon: Icon(p.$2), label: p.$1)],
            ),
    );
  }
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.user});
  final User user;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const CircleAvatar(radius: 40, child: Icon(Icons.person, size: 40)),
        const SizedBox(height: 12),
        Text(user.fullName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
        Text(user.number.isEmpty ? user.username : user.number, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        if (user.role == Role.admin)
          const Message(icon: Icons.admin_panel_settings_outlined, text: 'مدیریت سامانه از پنل وب (نشانی /admin/) انجام می‌شود.'),
        OutlinedButton.icon(
          onPressed: () => context.read<AuthController>().logout(),
          icon: const Icon(Icons.logout),
          label: const Text('خروج'),
        ),
      ]);
}
