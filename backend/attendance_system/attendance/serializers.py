from rest_framework import serializers

from .models import ClassSession


class SessionSerializer(serializers.ModelSerializer):
    course_title = serializers.CharField(source="course.title", read_only=True)
    course_code = serializers.CharField(source="course.code", read_only=True)
    is_open = serializers.BooleanField(read_only=True)
    beacon_prefix = serializers.SerializerMethodField()
    attended = serializers.SerializerMethodField()

    class Meta:
        model = ClassSession
        fields = ["id", "course", "course_title", "course_code", "status", "is_open", "started_at",
                  "ended_at", "require_location", "rssi_threshold", "beacon_prefix", "attended"]

    def get_beacon_prefix(self, session):
        return session.id.hex[:8]

    def get_attended(self, session):
        """For students: whether *they* are already recorded."""
        return session.id in self.context.get("attended_ids", set())


class StartSessionSerializer(serializers.Serializer):
    course = serializers.IntegerField(min_value=1)
    require_location = serializers.BooleanField(default=False)
    rssi_threshold = serializers.IntegerField(min_value=-100, max_value=-30, required=False)


class VerifySerializer(serializers.Serializer):
    session_id = serializers.UUIDField()
    qr = serializers.CharField(max_length=200)
    ble_uuid = serializers.UUIDField()
    rssi_samples = serializers.ListField(
        child=serializers.IntegerField(min_value=-127, max_value=20), min_length=1, max_length=50)
    device_id = serializers.RegexField(r"^[A-Za-z0-9_-]{16,64}$")
    latitude = serializers.FloatField(min_value=-90, max_value=90, required=False, allow_null=True)
    longitude = serializers.FloatField(min_value=-180, max_value=180, required=False, allow_null=True)
    accuracy = serializers.FloatField(min_value=0, required=False, allow_null=True)


class ManualMarkSerializer(serializers.Serializer):
    student_id = serializers.IntegerField(min_value=1)
