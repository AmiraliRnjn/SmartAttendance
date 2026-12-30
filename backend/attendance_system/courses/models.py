from django.core.validators import MaxValueValidator, MinValueValidator
from django.db import models


class Classroom(models.Model):
    name = models.CharField("نام", max_length=60)
    building = models.CharField("ساختمان", max_length=60, blank=True)
    latitude = models.FloatField("عرض جغرافیایی", null=True, blank=True,
                                 validators=[MinValueValidator(-90), MaxValueValidator(90)])
    longitude = models.FloatField("طول جغرافیایی", null=True, blank=True,
                                  validators=[MinValueValidator(-180), MaxValueValidator(180)])
    radius_m = models.PositiveIntegerField("شعاع مجاز (متر)", default=75)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["building", "name"], name="uniq_room_in_building")]

    def __str__(self):
        return f"{self.building} {self.name}".strip()

    @property
    def has_location(self):
        return self.latitude is not None and self.longitude is not None


class Course(models.Model):
    code = models.CharField("کد درس", max_length=20, unique=True)
    title = models.CharField("عنوان", max_length=120)
    teacher = models.ForeignKey("accounts.TeacherProfile", null=True, blank=True,
                                on_delete=models.SET_NULL, related_name="courses", verbose_name="استاد")
    classroom = models.ForeignKey(Classroom, null=True, blank=True, on_delete=models.SET_NULL, verbose_name="کلاس")

    class Meta:
        ordering = ["code"]

    def __str__(self):
        return f"{self.code} - {self.title}"


class Enrollment(models.Model):
    student = models.ForeignKey("accounts.StudentProfile", on_delete=models.CASCADE, related_name="enrollments")
    course = models.ForeignKey(Course, on_delete=models.CASCADE, related_name="enrollments")
    enrolled_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["student", "course"], name="uniq_enrollment")]
