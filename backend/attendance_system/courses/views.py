from rest_framework import generics, serializers

from accounts.models import Role

from .models import Course


def courses_for(user):
    qs = Course.objects.select_related("teacher__user", "classroom")
    if user.role == Role.ADMIN:
        return qs
    if user.role == Role.TEACHER:
        return qs.filter(teacher__user=user)
    return qs.filter(enrollments__student__user=user)


class CourseSerializer(serializers.ModelSerializer):
    teacher_name = serializers.SerializerMethodField()
    classroom = serializers.StringRelatedField()
    has_location = serializers.SerializerMethodField()

    class Meta:
        model = Course
        fields = ["id", "code", "title", "teacher_name", "classroom", "has_location"]

    def get_teacher_name(self, course):
        return str(course.teacher) if course.teacher else ""

    def get_has_location(self, course):
        return bool(course.classroom and course.classroom.has_location)


class CourseList(generics.ListAPIView):
    serializer_class = CourseSerializer

    def get_queryset(self):
        return courses_for(self.request.user)
