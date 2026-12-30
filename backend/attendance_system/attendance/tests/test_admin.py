from django.contrib import admin
from django.core.cache import cache
from django.test import TestCase
from django.urls import reverse

from accounts.models import User


class AdminSmokeTests(TestCase):
    def test_every_admin_page_renders(self):
        cache.clear()
        self.client.force_login(User.objects.create_superuser("root", password="x-Str0ng-pass"))
        for model, model_admin in admin.site._registry.items():
            name = f"admin:{model._meta.app_label}_{model._meta.model_name}"
            self.assertEqual(self.client.get(reverse(f"{name}_changelist")).status_code, 200, name)
            if model._meta.app_label != "token_blacklist" and model._meta.model_name != "auditevent":
                self.assertEqual(self.client.get(reverse(f"{name}_add")).status_code, 200, name)

    def test_malformed_login_body_is_not_a_server_error(self):
        response = self.client.post("/api/auth/token/", "[1]", content_type="application/json")
        self.assertEqual(response.status_code, 400)
