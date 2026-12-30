import secrets

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError

from accounts.models import Role, User
from courses.models import Classroom, Course, Enrollment


class Command(BaseCommand):
    help = "Create demo users and a course (DEBUG only). Passwords are printed, not stored in git."

    def add_arguments(self, parser):
        parser.add_argument("--password", help="Password for all demo users (random if omitted).")

    def handle(self, *args, **options):
        if not settings.DEBUG:
            raise CommandError("seed_demo only runs with DJANGO_DEBUG=True.")
        password = options["password"] or secrets.token_urlsafe(9)

        def user(username, role, first, last):
            obj, _ = User.objects.get_or_create(username=username, defaults={"role": role, "first_name": first, "last_name": last})
            obj.set_password(password)
            if role == Role.ADMIN:
                obj.is_staff = obj.is_superuser = True
            obj.save()
            return obj

        user("admin", Role.ADMIN, "مدیر", "سیستم")
        teacher = user("teacher1", Role.TEACHER, "سارا", "احمدی")
        room, _ = Classroom.objects.get_or_create(name="۱۰۱", building="مهندسی")
        course, _ = Course.objects.get_or_create(code="CS101", defaults={
            "title": "مبانی برنامه‌نویسی", "teacher": teacher.teacher_profile, "classroom": room})
        for i, (first, last) in enumerate([("علی", "رضایی"), ("مریم", "کریمی")], start=1):
            student = user(f"student{i}", Role.STUDENT, first, last)
            Enrollment.objects.get_or_create(student=student.student_profile, course=course)
        self.stdout.write(f"Users: admin, teacher1, student1, student2 — password: {password}")
