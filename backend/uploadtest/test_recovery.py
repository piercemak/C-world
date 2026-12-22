from datetime import timedelta
from unittest.mock import patch
from urllib.parse import urlsplit

from django.contrib.auth.models import User
from django.core import mail
from django.core.cache import cache
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.authtoken.models import Token

from .models import DeviceLoginSession
from .recovery import _deliver


@override_settings(CWORLD_PUBLIC_API_URL="https://api.example.org")
class RecoveryTests(TestCase):
    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)
        self.user = User.objects.create_user("sample", "sample@example.org", "other-initial-password")
        self.url = reverse("recovery-request")
        self.new = "different-test-password-2030"

    def request_link(self, email):
        with patch("uploadtest.recovery.enqueue", side_effect=_deliver):
            response = self.client.post(self.url, {"email": email})
        self.assertRedirects(response, reverse("recovery-sent"))

    def link(self):
        self.request_link(self.user.email)
        self.assertEqual(mail.outbox[0].to, [self.user.email])
        link = next(line for line in mail.outbox[0].body.splitlines() if line.startswith("https://"))
        self.assertEqual(urlsplit(link).netloc, "api.example.org")
        return urlsplit(link).path

    def test_reset(self):
        Token.objects.create(user=self.user)
        DeviceLoginSession.objects.create(user=self.user, status="approved", expires_at=timezone.now()+timedelta(minutes=3))
        link = self.link()
        form = self.client.get(link).url
        self.assertIn("/set-password/", form)
        self.assertContains(self.client.get(form), "Choose a new password")
        for a, b in [("Tiny-123", "Tiny-123"), (self.new, "wrong"), ("123456789123", "123456789123")]:
            res = self.client.post(form, {"new_password1": a, "new_password2": b})
            self.assertTrue(res.context["form"].errors)
        self.assertTrue(Token.objects.filter(user=self.user).exists())
        result = self.client.post(form, {"new_password1": self.new, "new_password2": self.new})
        self.assertRedirects(result, reverse("recovery-complete"))
        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password(self.new))
        self.assertFalse(Token.objects.filter(user=self.user).exists())
        self.assertFalse(DeviceLoginSession.objects.filter(user=self.user).exists())
        self.assertContains(self.client.get(link), "no longer valid")

    def test_private_throttled_requests(self):
        User.objects.create_user("disabled", "disabled@example.org", "old-test-password", is_active=False)
        for email in ["unknown@example.org", "disabled@example.org", self.user.email, self.user.email.upper()]:
            self.request_link(email)
        self.assertEqual(len(mail.outbox), 1)

    def test_expiration(self):
        link = self.link()
        with override_settings(PASSWORD_RESET_TIMEOUT=-1):
            self.assertContains(self.client.get(link), "no longer valid")

    def test_csrf(self):
        client = Client(enforce_csrf_checks=True)
        self.assertContains(client.get(self.url), "csrfmiddlewaretoken")
        self.assertEqual(client.post(self.url, {"email": self.user.email}).status_code, 403)
