import uuid
from datetime import timedelta

from django.conf import settings
from django.db import models
from django.db.models import Q
from django.utils import timezone


class ClassSession(models.Model):
    class Status(models.TextChoices):
        ACTIVE = "active", "فعال"
        ENDED = "ended", "پایان‌یافته"

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    course = models.ForeignKey("courses.Course", on_delete=models.PROTECT, related_name="sessions")
    teacher = models.ForeignKey("accounts.TeacherProfile", on_delete=models.PROTECT, related_name="sessions")
    classroom = models.ForeignKey("courses.Classroom", null=True, blank=True, on_delete=models.SET_NULL)
    status = models.CharField(max_length=8, choices=Status.choices, default=Status.ACTIVE)
    started_at = models.DateTimeField(default=timezone.now)
    ended_at = models.DateTimeField(null=True, blank=True)
    require_location = models.BooleanField(default=False)
    rssi_threshold = models.SmallIntegerField()

    class Meta:
        ordering = ["-started_at"]
        constraints = [models.UniqueConstraint(fields=["course"], condition=Q(status="active"), name="one_active_session_per_course")]
        indexes = [models.Index(fields=["course", "-started_at"]), models.Index(fields=["teacher", "status"])]

    @property
    def is_open(self):
        """Active and not abandoned: a forgotten session stops accepting check-ins."""
        limit = timedelta(hours=settings.ATTENDANCE["SESSION_MAX_HOURS"])
        return self.status == self.Status.ACTIVE and timezone.now() < self.started_at + limit


class Challenge(models.Model):
    """One rotation: the signed QR credential and the separate random BLE beacon UUID."""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    session = models.ForeignKey(ClassSession, on_delete=models.CASCADE, related_name="challenges")
    ble_uuid = models.UUIDField(unique=True)
    issued_at = models.DateTimeField(default=timezone.now)
    expires_at = models.DateTimeField()

    class Meta:
        indexes = [models.Index(fields=["session", "-issued_at"])]


class Attendance(models.Model):
    class Method(models.TextChoices):
        QR_BLE = "qr_ble", "QR و بلوتوث"
        MANUAL = "manual", "دستی توسط استاد"

    session = models.ForeignKey(ClassSession, on_delete=models.CASCADE, related_name="records")
    student = models.ForeignKey("accounts.StudentProfile", on_delete=models.PROTECT, related_name="attendance")
    method = models.CharField(max_length=8, choices=Method.choices, default=Method.QR_BLE)
    rssi_median = models.SmallIntegerField(null=True, blank=True)
    device_id = models.CharField(max_length=64, blank=True)
    recorded_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["session", "student"], name="uniq_attendance_per_student"),
            models.UniqueConstraint(fields=["session", "device_id"], condition=~Q(device_id=""), name="uniq_attendance_per_device"),
        ]


class AuditEvent(models.Model):
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    event = models.CharField(max_length=40, db_index=True)
    actor = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=models.SET_NULL)
    ip = models.GenericIPAddressField(null=True)
    detail = models.JSONField(default=dict)

    class Meta:
        ordering = ["-created_at"]
