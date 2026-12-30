import uuid
from datetime import timedelta
from threading import Barrier, Thread
from unittest import skipUnless

from django.conf import settings
from django.core.cache import cache
from django.db import connection, connections
from django.test import TransactionTestCase, override_settings
from django.utils import timezone
from rest_framework.test import APIClient, APITestCase

from accounts.models import Role, User
from attendance import services
from attendance.models import Attendance, AuditEvent, Challenge, ClassSession
from courses.models import Classroom, Course, Enrollment

PASSWORD = "Str0ng-test-pass!"


def make_user(name, role):
    return User.objects.create_user(name, password=PASSWORD, role=role)


class Fixture:
    def build(self):
        cache.clear()
        self.teacher = make_user("t1", Role.TEACHER)
        self.other_teacher = make_user("t2", Role.TEACHER)
        self.student = make_user("s1", Role.STUDENT)
        self.student2 = make_user("s2", Role.STUDENT)
        self.outsider = make_user("s3", Role.STUDENT)
        self.room = Classroom.objects.create(name="101", latitude=35.7, longitude=51.4)
        self.course = Course.objects.create(code="C1", title="C", teacher=self.teacher.teacher_profile, classroom=self.room)
        for s in (self.student, self.student2):
            Enrollment.objects.create(student=s.student_profile, course=self.course)

    def client_for(self, user):
        client = APIClient()
        client.force_authenticate(user)
        return client

    def start(self, **kwargs):
        return services.start_session(self.teacher.teacher_profile, self.course.id, **kwargs)

    def payload(self, session, device="device-aaaaaaaaaaaa", **extra):
        c = services.current_challenge(session)
        return {"session_id": str(session.id), "qr": services.qr_payload(c), "ble_uuid": str(c.ble_uuid),
                "rssi_samples": [-60, -62, -90], "device_id": device, **extra}


class AttendanceApiTests(Fixture, APITestCase):
    def setUp(self):
        self.build()

    def verify(self, data, user=None):
        return self.client_for(user or self.student).post("/api/attendance/verify/", data, format="json")

    def assertRejected(self, response, code):
        self.assertEqual(response.data["code"], code, response.data)

    # ---- authentication
    def test_login_refresh_me_logout(self):
        tokens = self.client.post("/api/auth/token/", {"username": "s1", "password": PASSWORD}).data
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
        self.assertEqual(self.client.get("/api/auth/me/").data["role"], "student")
        new = self.client.post("/api/auth/token/refresh/", {"refresh": tokens["refresh"]})
        self.assertEqual(new.status_code, 200)
        self.assertEqual(self.client.post("/api/auth/token/refresh/", {"refresh": tokens["refresh"]}).status_code, 401)
        self.assertEqual(self.client.post("/api/auth/logout/", {"refresh": new.data["refresh"]}).status_code, 204)
        self.assertEqual(self.client.post("/api/auth/token/refresh/", {"refresh": new.data["refresh"]}).status_code, 401)

    def test_bad_login_is_audited_and_throttled(self):
        codes = [self.client.post("/api/auth/token/", {"username": "s1", "password": "no"}).status_code for _ in range(11)]
        self.assertEqual(codes[0], 401)
        self.assertEqual(codes[-1], 429)
        self.assertTrue(AuditEvent.objects.filter(event="login_failed").exists())

    def test_anonymous_cannot_verify(self):
        self.assertEqual(self.client.post("/api/attendance/verify/", {}).status_code, 401)

    # ---- permissions and sessions
    def test_teacher_starts_and_ends_session(self):
        client = self.client_for(self.teacher)
        created = client.post("/api/sessions/", {"course": self.course.id}, format="json")
        self.assertEqual(created.status_code, 201)
        self.assertRejected(client.post("/api/sessions/", {"course": self.course.id}, format="json"), "session_already_active")
        url = f"/api/sessions/{created.data['id']}/"
        challenge = client.get(url + "challenge/")
        self.assertEqual(challenge.status_code, 200)
        self.assertNotIn(challenge.data["ble_uuid"].replace("-", ""), challenge.data["qr"])
        self.assertEqual(client.post(url + "end/").data["status"], "ended")
        self.assertRejected(client.get(url + "challenge/"), "session_not_active")

    def test_student_cannot_manage_sessions(self):
        session = self.start()
        client = self.client_for(self.student)
        self.assertEqual(client.post("/api/sessions/", {"course": self.course.id}).status_code, 403)
        for path in ("challenge/", "attendance/"):
            self.assertEqual(client.get(f"/api/sessions/{session.id}/{path}").status_code, 403)

    def test_teacher_cannot_touch_another_teachers_session(self):
        session = self.start()
        client = self.client_for(self.other_teacher)
        self.assertRejected(client.post("/api/sessions/", {"course": self.course.id}), "not_course_owner")
        self.assertEqual(client.get(f"/api/sessions/{session.id}/").status_code, 404)
        self.assertEqual(client.get(f"/api/sessions/{session.id}/challenge/").status_code, 403)
        self.assertEqual(client.post(f"/api/sessions/{session.id}/end/").status_code, 403)
        self.assertEqual(client.get(f"/api/sessions/{session.id}/attendance/").status_code, 403)

    def test_lists_are_scoped(self):
        self.start()
        self.assertEqual(len(self.client_for(self.student).get("/api/courses/").data), 1)
        self.assertEqual(len(self.client_for(self.outsider).get("/api/courses/").data), 0)
        self.assertEqual(len(self.client_for(self.outsider).get("/api/sessions/?status=active").data), 0)
        self.assertEqual(len(self.client_for(self.student).get("/api/sessions/?status=active").data), 1)

    # ---- check-in
    def test_success_then_duplicate(self):
        session = self.start()
        response = self.verify(self.payload(session))
        self.assertEqual(response.status_code, 201, response.data)
        self.assertEqual(Attendance.objects.get().rssi_median, -62)
        self.assertRejected(self.verify(self.payload(session)), "already_recorded")
        self.assertEqual(Attendance.objects.count(), 1)
        self.assertTrue(AuditEvent.objects.filter(event="attendance_rejected").exists())

    def test_same_qr_serves_all_students(self):
        session = self.start()
        data = self.payload(session)
        self.assertEqual(self.verify(data).status_code, 201)
        self.assertEqual(self.verify({**data, "device_id": "device-bbbbbbbbbbbb"}, self.student2).status_code, 201)

    def test_expired_qr(self):
        session = self.start()
        data = self.payload(session)
        Challenge.objects.update(expires_at=timezone.now() - timedelta(seconds=1))
        self.assertRejected(self.verify(data), "qr_expired")

    def test_tampered_qr_and_wrong_session(self):
        session = self.start()
        data = self.payload(session)
        self.assertRejected(self.verify({**data, "qr": data["qr"][:-1] + ("0" if data["qr"][-1] != "0" else "1")}), "qr_invalid")
        self.assertRejected(self.verify({**data, "qr": data["qr"][:-1] + "é"}), "qr_invalid")
        services.end_session(session)
        second = self.start()
        fresh = self.payload(second)
        self.assertRejected(self.verify({**fresh, "qr": data["qr"]}), "qr_wrong_session")
        self.assertRejected(self.verify({**fresh, "ble_uuid": data["ble_uuid"]}), "beacon_invalid")
        self.assertRejected(self.verify(data), "session_not_active")

    def test_beacon_and_signal(self):
        session = self.start()
        data = self.payload(session)
        self.assertRejected(self.verify({**data, "ble_uuid": str(uuid.uuid4())}), "beacon_invalid")
        self.assertRejected(self.verify({**data, "rssi_samples": [-85, -88, -90]}), "rssi_too_weak")
        self.assertRejected(self.verify({**data, "rssi_samples": [-50]}), "rssi_insufficient")

    def test_not_enrolled(self):
        self.assertRejected(self.verify(self.payload(self.start()), self.outsider), "not_enrolled")

    def test_device_rules(self):
        session = self.start()
        self.assertEqual(self.verify(self.payload(session)).status_code, 201)
        self.assertRejected(self.verify(self.payload(session), self.student2), "device_already_used")
        services.end_session(session)
        self.assertRejected(self.verify(self.payload(self.start(), device="device-cccccccccccc")), "device_mismatch")

    def test_location(self):
        session = self.start(require_location=True)
        data = self.payload(session)
        self.assertRejected(self.verify(data), "location_required")
        self.assertRejected(self.verify({**data, "latitude": 35.71, "longitude": 51.4, "accuracy": 10}), "location_out_of_range")
        self.assertRejected(self.verify({**data, "latitude": 35.7, "longitude": 51.4, "accuracy": 500}), "location_inaccurate")
        self.assertEqual(self.verify({**data, "latitude": 35.7001, "longitude": 51.4, "accuracy": 10}).status_code, 201)

    def test_abandoned_session_closes(self):
        session = self.start()
        data = self.payload(session)
        ClassSession.objects.update(started_at=timezone.now() - timedelta(hours=10))
        self.assertRejected(self.verify(data), "session_not_active")
        self.assertNotEqual(self.start().id, session.id)

    def test_reports_and_manual_mark(self):
        session = self.start()
        self.verify(self.payload(session))
        client = self.client_for(self.teacher)
        url = f"/api/sessions/{session.id}/attendance/"
        report = client.get(url).data
        self.assertEqual((report["present_count"], report["total"]), (1, 2))
        self.assertEqual(client.post(url, {"student_id": self.student2.student_profile.id}).status_code, 201)
        self.assertRejected(client.post(url, {"student_id": self.outsider.student_profile.id}), "not_enrolled")
        services.end_session(session)
        services.end_session(self.start())
        history = self.client_for(self.student).get("/api/students/me/attendance/").data
        self.assertEqual(sorted(h["present"] for h in history), [False, True])

    def test_verify_is_rate_limited(self):
        codes = [self.verify({}).status_code for _ in range(11)]
        self.assertEqual(codes[-1], 429)


@skipUnless(connection.vendor == "postgresql", "needs real row locks (PostgreSQL)")
class ConcurrencyTests(Fixture, TransactionTestCase):
    def test_parallel_requests_create_one_record(self):
        self.build()
        data = self.payload(self.start())
        data["session_id"] = uuid.UUID(data["session_id"])
        data["ble_uuid"] = uuid.UUID(data["ble_uuid"])
        student, barrier, results = self.student.student_profile, Barrier(8), []

        def run():
            try:
                barrier.wait()
                services.check_in(student, data)
                results.append("ok")
            except Exception as e:
                results.append(getattr(e, "error_code", repr(e)))
            finally:
                connections.close_all()

        threads = [Thread(target=run) for _ in range(8)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(sorted(results), ["already_recorded"] * 7 + ["ok"])
        self.assertEqual(Attendance.objects.count(), 1)
