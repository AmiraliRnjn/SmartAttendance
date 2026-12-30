from django.contrib.auth.models import AbstractUser, UserManager
from django.db import models
from django.db.models.signals import post_save
from django.dispatch import receiver


class Role(models.TextChoices):
    STUDENT = "student", "دانشجو"
    TEACHER = "teacher", "استاد"
    ADMIN = "admin", "مدیر"


class AppUserManager(UserManager):
    def create_superuser(self, username, email=None, password=None, **extra):
        extra.setdefault("role", Role.ADMIN)
        return super().create_superuser(username, email, password, **extra)


class User(AbstractUser):
    role = models.CharField("نقش", max_length=10, choices=Role.choices, default=Role.STUDENT)
    objects = AppUserManager()


class StudentProfile(models.Model):
    user = models.OneToOneField(User, on_delete=models.CASCADE, related_name="student_profile")
    student_number = models.CharField("شماره دانشجویی", max_length=32, unique=True)
    device_id = models.CharField("دستگاه ثبت‌شده", max_length=64, blank=True)

    def __str__(self):
        return f"{self.user.get_full_name() or self.user.username} ({self.student_number})"


class TeacherProfile(models.Model):
    user = models.OneToOneField(User, on_delete=models.CASCADE, related_name="teacher_profile")
    employee_number = models.CharField("کد استادی", max_length=32, unique=True)

    def __str__(self):
        return self.user.get_full_name() or self.user.username


@receiver(post_save, sender=User)
def ensure_profile(sender, instance, raw=False, **kwargs):
    """Every student/teacher has a profile; its number defaults to the username."""
    if raw:
        return
    if instance.role == Role.STUDENT:
        StudentProfile.objects.get_or_create(user=instance, defaults={"student_number": instance.username[:32]})
    elif instance.role == Role.TEACHER:
        TeacherProfile.objects.get_or_create(user=instance, defaults={"employee_number": instance.username[:32]})
