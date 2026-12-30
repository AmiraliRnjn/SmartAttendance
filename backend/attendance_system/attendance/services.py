"""Business rules. Views stay thin; every rule that protects attendance lives here."""
import math
import statistics
import uuid
from datetime import timedelta

from django.conf import settings
from django.db import IntegrityError, transaction
from django.utils import timezone
from django.utils.crypto import constant_time_compare, salted_hmac

from accounts.models import StudentProfile
from config.errors import DomainError
from courses.models import Course, Enrollment

from .models import Attendance, Challenge, ClassSession

QR_PREFIX = "SA1"
BEACON_APP_PREFIX = "5a77a77e"  # first 32 bits of every SmartAttendance beacon


def policy(name):
    return settings.ATTENDANCE[name]


# ---- sessions ---------------------------------------------------------------

def start_session(teacher, course_id, require_location=False, rssi_threshold=None):
    course = Course.objects.select_related("classroom").filter(pk=course_id, teacher=teacher).first()
    if course is None:
        raise DomainError("not_course_owner", "این درس متعلق به شما نیست.", 403)
    if require_location and not (course.classroom and course.classroom.has_location):
        raise DomainError("classroom_without_location", "برای کلاس این درس مختصات ثبت نشده است.")
    with transaction.atomic():
        # Close an abandoned session so it does not block the course for ever.
        for old in ClassSession.objects.select_for_update().filter(course=course, status=ClassSession.Status.ACTIVE):
            if not old.is_open:
                end_session(old)
        try:
            with transaction.atomic():
                return ClassSession.objects.create(
                    course=course, teacher=teacher, classroom=course.classroom,
                    require_location=require_location,
                    rssi_threshold=policy("BLE_RSSI_THRESHOLD") if rssi_threshold is None else rssi_threshold,
                )
        except IntegrityError:
            raise DomainError("session_already_active", "برای این درس یک جلسه‌ی فعال وجود دارد.", 409)


def end_session(session):
    ClassSession.objects.filter(pk=session.pk, status=ClassSession.Status.ACTIVE).update(
        status=ClassSession.Status.ENDED, ended_at=timezone.now())
    Challenge.objects.filter(session=session).delete()
    session.refresh_from_db()
    return session


# ---- challenges -------------------------------------------------------------

def _signature(session_id, challenge_id):
    return salted_hmac("attendance.qr", f"{session_id}:{challenge_id}", algorithm="sha256").hexdigest()[:32]


def qr_payload(challenge):
    return f"{QR_PREFIX}:{challenge.session_id}:{challenge.id}:{_signature(challenge.session_id, challenge.id)}"


def beacon_prefix(session_id):
    """Lets a student phone pick this session's beacon; the rest of the UUID is secret."""
    return uuid.UUID(BEACON_APP_PREFIX + session_id.hex[:8] + "0" * 16)


def current_challenge(session):
    """Reuse the newest challenge until it is due for rotation."""
    with transaction.atomic():
        session = ClassSession.objects.select_for_update().get(pk=session.pk)
        if not session.is_open:
            raise DomainError("session_not_active", "این جلسه فعال نیست.", 409)
        now = timezone.now()
        latest = session.challenges.order_by("-issued_at").first()
        if latest and now < latest.issued_at + timedelta(seconds=policy("QR_ROTATE_SECONDS")):
            return latest
        session.challenges.filter(expires_at__lt=now - timedelta(minutes=5)).delete()
        random_tail = uuid.uuid4().hex[-16:]
        return Challenge.objects.create(
            session=session,
            ble_uuid=uuid.UUID(BEACON_APP_PREFIX + session.id.hex[:8] + random_tail),
            issued_at=now,
            expires_at=now + timedelta(seconds=policy("QR_TTL_SECONDS")),
        )


def _challenge_from_qr(payload, session):
    invalid = DomainError("qr_invalid", "کد QR معتبر نیست.")
    parts = payload.split(":")
    if len(parts) != 4 or parts[0] != QR_PREFIX:
        raise invalid
    try:
        session_id, challenge_id = uuid.UUID(parts[1]), uuid.UUID(parts[2])
    except ValueError:
        raise invalid
    if not constant_time_compare(parts[3].encode(), _signature(session_id, challenge_id).encode()):
        raise invalid
    if session_id != session.id:
        raise DomainError("qr_wrong_session", "این کد برای جلسه‌ی دیگری است.")
    challenge = session.challenges.filter(pk=challenge_id).first()
    if challenge is None or timezone.now() >= challenge.expires_at:
        raise DomainError("qr_expired", "کد QR منقضی شده است؛ کد جدید را اسکن کنید.")
    return challenge


# ---- check-in ---------------------------------------------------------------

def distance_m(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = (math.sin((p2 - p1) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2)
    return 2 * 6_371_000 * math.asin(math.sqrt(a))


def _check_location(session, data):
    room = session.classroom
    if room is None or not room.has_location:
        raise DomainError("location_unavailable", "مختصات کلاس تنظیم نشده است؛ به استاد اطلاع دهید.")
    lat, lon, accuracy = data.get("latitude"), data.get("longitude"), data.get("accuracy")
    if lat is None or lon is None or accuracy is None:
        raise DomainError("location_required", "برای این جلسه موقعیت مکانی لازم است.")
    if accuracy > 100:
        raise DomainError("location_inaccurate", "دقت موقعیت کافی نیست؛ دوباره تلاش کنید.")
    # Allow for GPS error, but never more than 50 m of it.
    if distance_m(lat, lon, room.latitude, room.longitude) > room.radius_m + min(accuracy, 50):
        raise DomainError("location_out_of_range", "شما خارج از محدوده‌ی کلاس هستید.", 403)


def check_in(student, data):
    """Validate every signal server-side and record attendance exactly once."""
    try:
        with transaction.atomic():
            # Locking the session serialises check-in with "end session".
            session = ClassSession.objects.select_for_update().filter(pk=data["session_id"]).first()
            if session is None:
                raise DomainError("session_not_found", "جلسه پیدا نشد.", 404)
            if not session.is_open:
                raise DomainError("session_not_active", "این جلسه فعال نیست.", 409)
            if not Enrollment.objects.filter(student=student, course_id=session.course_id).exists():
                raise DomainError("not_enrolled", "شما در این درس ثبت‌نام نشده‌اید.", 403)
            _challenge_from_qr(data["qr"], session)
            # The beacon may have rotated between the two scans: any unexpired one of this session.
            if not session.challenges.filter(ble_uuid=data["ble_uuid"], expires_at__gt=timezone.now()).exists():
                raise DomainError("beacon_invalid", "سیگنال بلوتوث این جلسه معتبر نیست.")
            samples = data["rssi_samples"]
            if len(samples) < policy("BLE_MIN_SAMPLES"):
                raise DomainError("rssi_insufficient", "نمونه‌ی کافی از سیگنال دریافت نشد.")
            rssi = round(statistics.median(samples))
            if rssi < session.rssi_threshold:
                raise DomainError("rssi_too_weak", "سیگنال ضعیف است؛ به استاد نزدیک‌تر شوید.", 403)
            if session.require_location:
                _check_location(session, data)

            if Attendance.objects.filter(session=session, student=student).exists():
                raise DomainError("already_recorded", "حضور شما قبلاً ثبت شده است.", 409)
            device_id = data["device_id"]
            if policy("BIND_STUDENT_DEVICE"):
                locked = StudentProfile.objects.select_for_update().get(pk=student.pk)
                if locked.device_id and locked.device_id != device_id:
                    raise DomainError("device_mismatch", "این حساب روی دستگاه دیگری ثبت شده است؛ با مدیر تماس بگیرید.", 403)
                if not locked.device_id:
                    locked.device_id = device_id
                    locked.save(update_fields=["device_id"])
            if Attendance.objects.filter(session=session, device_id=device_id).exists():
                raise DomainError("device_already_used", "با این دستگاه در این جلسه حضور دیگری ثبت شده است.", 403)
            return Attendance.objects.create(session=session, student=student, rssi_median=rssi, device_id=device_id)
    except IntegrityError:
        # A concurrent request won the race; the database constraint is the last word.
        if Attendance.objects.filter(session_id=data["session_id"], student=student).exists():
            raise DomainError("already_recorded", "حضور شما قبلاً ثبت شده است.", 409)
        raise DomainError("device_already_used", "با این دستگاه در این جلسه حضور دیگری ثبت شده است.", 403)


def mark_manually(session, student_id):
    if not Enrollment.objects.filter(student_id=student_id, course_id=session.course_id).exists():
        raise DomainError("not_enrolled", "این دانشجو در درس ثبت‌نام نشده است.", 403)
    record, _ = Attendance.objects.get_or_create(
        session=session, student_id=student_id, defaults={"method": Attendance.Method.MANUAL})
    return record
