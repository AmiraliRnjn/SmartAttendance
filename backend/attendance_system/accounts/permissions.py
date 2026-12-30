from rest_framework.permissions import BasePermission

from .models import Role


class _HasRole(BasePermission):
    role = None
    profile = None

    def has_permission(self, request, view):
        user = request.user
        return bool(user and user.is_authenticated and user.role == self.role and hasattr(user, self.profile))


class IsStudent(_HasRole):
    role, profile = Role.STUDENT, "student_profile"


class IsTeacher(_HasRole):
    role, profile = Role.TEACHER, "teacher_profile"
