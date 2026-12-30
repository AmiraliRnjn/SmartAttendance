from django.contrib import admin

from .models import Classroom, Course, Enrollment


class EnrollmentInline(admin.TabularInline):
    model = Enrollment
    autocomplete_fields = ["student"]
    extra = 1


@admin.register(Course)
class CourseAdmin(admin.ModelAdmin):
    list_display = ("code", "title", "teacher", "classroom")
    search_fields = ("code", "title")
    autocomplete_fields = ["teacher"]
    inlines = [EnrollmentInline]


@admin.register(Classroom)
class ClassroomAdmin(admin.ModelAdmin):
    list_display = ("name", "building", "latitude", "longitude", "radius_m")


@admin.register(Enrollment)
class EnrollmentAdmin(admin.ModelAdmin):
    list_display = ("student", "course", "enrolled_at")
    list_filter = ("course",)
    autocomplete_fields = ["student", "course"]
