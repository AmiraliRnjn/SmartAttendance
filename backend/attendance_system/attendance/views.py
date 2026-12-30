from django.conf import settings
from django.db.models import Q
from django.http import Http404
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from accounts.models import Role, StudentProfile
from accounts.permissions import IsStudent, IsTeacher
from config.errors import DomainError
from courses.models import Enrollment

from . import services
from .audit import audit
from .models import Attendance, ClassSession
from .serializers import ManualMarkSerializer, SessionSerializer, StartSessionSerializer, VerifySerializer


def visible_sessions(user):
    """Object-level access: sessions a user may see at all. Others are a 404."""
    qs = ClassSession.objects.select_related("course")
    if user.role == Role.ADMIN:
        return qs
    if user.role == Role.TEACHER:
        return qs.filter(teacher__user=user)
    return qs.filter(course__enrollments__student__user=user)


def session_data(sessions, user, many=False):
    attended = set()
    if user.role == Role.STUDENT:
        attended = set(Attendance.objects.filter(student__user=user).values_list("session_id", flat=True))
    return SessionSerializer(sessions, many=many, context={"attended_ids": attended}).data


def owned_session(request, pk, allow_admin=False):
    user = request.user
    session = get_object_or_404(ClassSession.objects.select_related("course"), pk=pk)
    if allow_admin and user.role == Role.ADMIN:
        return session
    if user.role == Role.TEACHER and session.teacher.user_id == user.id:
        return session
    audit("session_access_denied", request, session=str(pk))
    raise DomainError("forbidden", "اجازه‌ی دسترسی به این جلسه را ندارید.", 403)


class SessionList(APIView):
    def get(self, request):
        sessions = visible_sessions(request.user)
        if request.query_params.get("status") == "active":
            sessions = [s for s in sessions.filter(status=ClassSession.Status.ACTIVE) if s.is_open]
        else:
            sessions = sessions[:100]
        return Response(session_data(sessions, request.user, many=True))

    def post(self, request):
        if not IsTeacher().has_permission(request, self):
            raise DomainError("forbidden", "فقط استاد می‌تواند جلسه شروع کند.", 403)
        data = StartSessionSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        v = data.validated_data
        session = services.start_session(request.user.teacher_profile, v["course"], v["require_location"], v.get("rssi_threshold"))
        audit("session_started", request, session=str(session.id))
        return Response(session_data(session, request.user), status=201)


class SessionDetail(APIView):
    def get(self, request, pk):
        session = visible_sessions(request.user).filter(pk=pk).first()
        if session is None:
            raise Http404
        return Response(session_data(session, request.user))


class ChallengeView(APIView):
    permission_classes = [IsTeacher]

    def get(self, request, pk):
        session = owned_session(request, pk)
        challenge = services.current_challenge(session)
        now = timezone.now()
        rotate = settings.ATTENDANCE["QR_ROTATE_SECONDS"] - (now - challenge.issued_at).total_seconds()
        response = Response({
            "qr": services.qr_payload(challenge),
            "ble_uuid": str(challenge.ble_uuid),
            "expires_in": max(0, int((challenge.expires_at - now).total_seconds())),
            "refresh_in": max(1, int(rotate) + 1),
        })
        response["Cache-Control"] = "no-store"
        return response


class EndSession(APIView):
    permission_classes = [IsTeacher]

    def post(self, request, pk):
        session = services.end_session(owned_session(request, pk))
        audit("session_ended", request, session=str(session.id))
        return Response(session_data(session, request.user))


class SessionAttendance(APIView):
    def get(self, request, pk):
        session = owned_session(request, pk, allow_admin=True)
        records = {r.student_id: r for r in session.records.all()}
        enrolled = Enrollment.objects.filter(course_id=session.course_id)
        # Current students plus anyone recorded who has since dropped the course.
        ids = set(enrolled.values_list("student_id", flat=True)) | set(records)
        students = []
        for s in StudentProfile.objects.filter(pk__in=ids).select_related("user").order_by("student_number"):
            r = records.get(s.pk)
            students.append({
                "student_id": s.pk, "student_number": s.student_number,
                "full_name": s.user.get_full_name() or s.user.username,
                "present": r is not None, "method": r.method if r else None,
                "recorded_at": r.recorded_at if r else None,
            })
        return Response({"session": session_data(session, request.user),
                         "present_count": len(records), "total": len(students), "students": students})

    def post(self, request, pk):
        """Manual mark, the fallback for phones without working BLE."""
        session = owned_session(request, pk, allow_admin=True)
        data = ManualMarkSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        student_id = data.validated_data["student_id"]
        services.mark_manually(session, student_id)
        audit("attendance_manual", request, session=str(session.id), student=student_id)
        return Response(status=201)


class VerifyThrottle(UserRateThrottle):
    scope = "verify"


class VerifyAttendance(APIView):
    permission_classes = [IsStudent]
    throttle_classes = [VerifyThrottle]

    def throttled(self, request, wait):
        audit("verify_throttled", request)
        super().throttled(request, wait)

    def post(self, request):
        data = VerifySerializer(data=request.data)
        data.is_valid(raise_exception=True)
        session_id = str(data.validated_data["session_id"])
        try:
            record = services.check_in(request.user.student_profile, data.validated_data)
        except DomainError as error:
            # Logged outside the rolled-back transaction so the event survives.
            audit("attendance_rejected", request, session=session_id, reason=error.error_code)
            raise
        audit("attendance_recorded", request, session=session_id)
        return Response({"code": "recorded", "detail": "حضور شما ثبت شد.", "recorded_at": record.recorded_at}, status=201)


class MyAttendance(APIView):
    """Every finished or attended session of my courses, so absences show up too."""
    permission_classes = [IsStudent]

    def get(self, request):
        student = request.user.student_profile
        records = {r.session_id: r for r in student.attendance.all()}
        joined = {e.course_id: e.enrolled_at for e in student.enrollments.all()}
        sessions = ClassSession.objects.select_related("course").filter(Q(course_id__in=joined) | Q(pk__in=records))
        items = []
        for s in sessions:
            record = records.get(s.pk)
            if record is None and (s.is_open or (s.ended_at and s.ended_at < joined[s.course_id])):
                continue
            items.append({"session_id": str(s.id), "course_title": s.course.title, "course_code": s.course.code,
                          "started_at": s.started_at, "present": record is not None,
                          "method": record.method if record else None})
        return Response(items)
