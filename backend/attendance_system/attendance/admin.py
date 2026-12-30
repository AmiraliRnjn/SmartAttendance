from django.contrib import admin

from .models import Attendance, AuditEvent, ClassSession


@admin.register(ClassSession)
class SessionAdmin(admin.ModelAdmin):
    list_display = ("course", "teacher", "status", "started_at", "ended_at")
    list_filter = ("status", "course")


@admin.register(Attendance)
class AttendanceAdmin(admin.ModelAdmin):
    list_display = ("session", "student", "method", "rssi_median", "recorded_at")
    list_filter = ("method", "session__course")
    search_fields = ("student__student_number",)


@admin.register(AuditEvent)
class AuditAdmin(admin.ModelAdmin):
    """The audit trail is read-only."""
    list_display = ("created_at", "event", "actor", "ip", "detail")
    list_filter = ("event",)

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False
