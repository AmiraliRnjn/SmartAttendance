from django.contrib import admin
from django.contrib.auth.admin import UserAdmin

from .models import StudentProfile, TeacherProfile, User


@admin.register(User)
class AppUserAdmin(UserAdmin):
    list_display = ("username", "first_name", "last_name", "role", "is_active")
    list_filter = ("role", "is_active")
    fieldsets = UserAdmin.fieldsets + (("نقش", {"fields": ("role",)}),)
    add_fieldsets = UserAdmin.add_fieldsets + (("مشخصات", {"fields": ("role", "first_name", "last_name")}),)


@admin.register(StudentProfile)
class StudentAdmin(admin.ModelAdmin):
    list_display = ("student_number", "user", "device_id")
    search_fields = ("student_number", "user__first_name", "user__last_name")
    actions = ["reset_device"]

    @admin.action(description="آزادسازی دستگاه ثبت‌شده")
    def reset_device(self, request, queryset):
        queryset.update(device_id="")


@admin.register(TeacherProfile)
class TeacherAdmin(admin.ModelAdmin):
    list_display = ("employee_number", "user")
    search_fields = ("employee_number", "user__first_name", "user__last_name")
