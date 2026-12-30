import 'api_client.dart';
import 'models.dart';

class Repository {
  Repository(this.api);
  final ApiClient api;

  Future<List<T>> _list<T>(String path, T Function(Map<String, dynamic>) parse) async =>
      (await api.get(path) as List).map((e) => parse(e as Map<String, dynamic>)).toList();

  Future<User> me() async => User.fromJson(await api.get('auth/me/') as Map<String, dynamic>);
  Future<List<Course>> courses() => _list('courses/', Course.fromJson);
  Future<List<ClassSession>> activeSessions() => _list('sessions/?status=active', ClassSession.fromJson);
  Future<List<ClassSession>> sessions() => _list('sessions/', ClassSession.fromJson);
  Future<List<HistoryItem>> history() => _list('students/me/attendance/', HistoryItem.fromJson);

  Future<ClassSession> startSession(int courseId, {bool requireLocation = false}) async => ClassSession.fromJson(
      await api.post('sessions/', {'course': courseId, 'require_location': requireLocation}) as Map<String, dynamic>);

  Future<Challenge> challenge(String sessionId) async =>
      Challenge.fromJson(await api.get('sessions/$sessionId/challenge/') as Map<String, dynamic>);

  Future<void> endSession(String sessionId) async => api.post('sessions/$sessionId/end/');

  Future<List<ReportRow>> report(String sessionId) async {
    final data = await api.get('sessions/$sessionId/attendance/') as Map<String, dynamic>;
    return (data['students'] as List).map((e) => ReportRow.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> markPresent(String sessionId, int studentId) async =>
      api.post('sessions/$sessionId/attendance/', {'student_id': studentId});

  Future<void> verify(Map<String, Object?> body) async => api.post('attendance/verify/', body);
}
