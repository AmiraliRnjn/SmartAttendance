/// Plain data classes for the API. No Flutter imports, so they are unit-testable.
library;

enum Role { student, teacher, admin }

class User {
  const User({required this.username, required this.fullName, required this.role, required this.number});
  factory User.fromJson(Map<String, dynamic> j) => User(
        username: j['username'] as String,
        fullName: j['full_name'] as String,
        role: Role.values.byName(j['role'] as String),
        number: (j['number'] ?? '') as String,
      );
  final String username, fullName, number;
  final Role role;
}

class Course {
  const Course({required this.id, required this.code, required this.title, required this.teacherName, required this.classroom, required this.hasLocation});
  factory Course.fromJson(Map<String, dynamic> j) => Course(
        id: j['id'] as int,
        code: j['code'] as String,
        title: j['title'] as String,
        teacherName: (j['teacher_name'] ?? '') as String,
        classroom: (j['classroom'] ?? '') as String,
        hasLocation: (j['has_location'] ?? false) as bool,
      );
  final int id;
  final String code, title, teacherName, classroom;
  final bool hasLocation;
}

class ClassSession {
  const ClassSession({required this.id, required this.courseTitle, required this.courseCode, required this.isOpen, required this.startedAt, required this.requireLocation, required this.beaconPrefix, required this.attended});
  factory ClassSession.fromJson(Map<String, dynamic> j) => ClassSession(
        id: j['id'] as String,
        courseTitle: j['course_title'] as String,
        courseCode: j['course_code'] as String,
        isOpen: j['is_open'] as bool,
        startedAt: DateTime.parse(j['started_at'] as String).toLocal(),
        requireLocation: j['require_location'] as bool,
        beaconPrefix: j['beacon_prefix'] as String,
        attended: (j['attended'] ?? false) as bool,
      );
  final String id, courseTitle, courseCode, beaconPrefix;
  final bool isOpen, requireLocation, attended;
  final DateTime startedAt;
}

class Challenge {
  const Challenge({required this.qr, required this.bleUuid, required this.expiresIn, required this.refreshIn});
  factory Challenge.fromJson(Map<String, dynamic> j) => Challenge(
        qr: j['qr'] as String,
        bleUuid: j['ble_uuid'] as String,
        expiresIn: j['expires_in'] as int,
        refreshIn: j['refresh_in'] as int,
      );
  final String qr, bleUuid;
  final int expiresIn, refreshIn;
}

class ReportRow {
  const ReportRow({required this.studentId, required this.studentNumber, required this.fullName, required this.present, required this.manual});
  factory ReportRow.fromJson(Map<String, dynamic> j) => ReportRow(
        studentId: j['student_id'] as int,
        studentNumber: j['student_number'] as String,
        fullName: j['full_name'] as String,
        present: j['present'] as bool,
        manual: j['method'] == 'manual',
      );
  final int studentId;
  final String studentNumber, fullName;
  final bool present, manual;
}

class HistoryItem {
  const HistoryItem({required this.courseTitle, required this.startedAt, required this.present});
  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
        courseTitle: j['course_title'] as String,
        startedAt: DateTime.parse(j['started_at'] as String).toLocal(),
        present: j['present'] as bool,
      );
  final String courseTitle;
  final DateTime startedAt;
  final bool present;
}
