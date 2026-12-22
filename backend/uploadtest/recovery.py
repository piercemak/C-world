"""Browser-hosted recovery shared by web and native clients."""
import hashlib
import logging
from concurrent.futures import ThreadPoolExecutor
from threading import BoundedSemaphore
from urllib.parse import urlsplit

from django.conf import settings
from django.contrib.auth.forms import PasswordResetForm, SetPasswordForm
from django.contrib.auth.views import (
    INTERNAL_RESET_SESSION_TOKEN, PasswordResetConfirmView,
)
from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.db import close_old_connections, transaction
from django.http import HttpResponseRedirect
from django.urls import reverse_lazy
from django.utils.decorators import method_decorator
from django.views.decorators.cache import never_cache
from django.views.decorators.debug import sensitive_post_parameters
from django.views.generic.edit import FormView
from rest_framework.authtoken.models import Token

from .models import DeviceLoginSession

logger = logging.getLogger(__name__)
_workers = ThreadPoolExecutor(max_workers=2, thread_name_prefix="recovery")
_capacity = BoundedSemaphore(16)


def _deliver(form):
    # Never construct a password link from the incoming Host header.
    origin = urlsplit(settings.CWORLD_PUBLIC_API_URL)
    form.save(
        domain_override=origin.netloc,
        use_https=origin.scheme == "https",
        from_email=settings.EMAIL_HOST_USER or settings.DEFAULT_FROM_EMAIL,
        subject_template_name="recovery/subject.txt",
        email_template_name="recovery/email.txt",
    )


def _worker(form):
    try:
        close_old_connections()
        _deliver(form)
    except Exception as exc:
        logger.error("Password recovery failed (%s)", type(exc).__name__)
    finally:
        close_old_connections()
        _capacity.release()


def enqueue(form):
    # Do the account lookup off the response path, including for unknown addresses.
    if _capacity.acquire(blocking=False):
        try:
            _workers.submit(_worker, form)
        except RuntimeError:
            _capacity.release()
            logger.error("Password recovery worker unavailable")


def rate_allowed(key, maximum, seconds):
    if cache.add(key, 1, seconds):
        return True
    try:
        return cache.incr(key) <= maximum
    except ValueError:
        return False


@method_decorator(never_cache, name="dispatch")
class RequestReset(FormView):
    template_name = "recovery/page.html"
    form_class = PasswordResetForm
    success_url = reverse_lazy("recovery-sent")
    extra_context = {"step": "request", "web_url": settings.CWORLD_PUBLIC_WEB_URL}

    def form_valid(self, form):
        ip = self.request.META.get("REMOTE_ADDR", "")
        email = form.cleaned_data["email"].strip().casefold()
        digest = hashlib.sha256(email.encode()).hexdigest()
        if rate_allowed("recover-ip:" + ip, 10, 3600) and rate_allowed("recover-email:" + digest, 1, 120):
            enqueue(form)
        return super().form_valid(form)


class NewPassword(SetPasswordForm):
    def clean_new_password1(self):
        password = self.cleaned_data["new_password1"]
        if len(password) < 12 or password != password.strip():
            raise ValidationError("Use at least 12 characters without leading or trailing spaces.")
        return password


@method_decorator(sensitive_post_parameters(), name="dispatch")
class ConfirmReset(PasswordResetConfirmView):
    template_name = "recovery/page.html"
    form_class = NewPassword
    success_url = reverse_lazy("recovery-complete")
    extra_context = {"step": "confirm", "web_url": settings.CWORLD_PUBLIC_WEB_URL}

    def get_user(self, uidb64):
        user = super().get_user(uidb64)
        return user if user and user.is_active and user.has_usable_password() else None

    @transaction.atomic
    def form_valid(self, form):
        # Recheck under lock so concurrent submissions can't reuse a link.
        user = type(self.user).objects.select_for_update().filter(pk=self.user.pk, is_active=True).first()
        token = self.request.session.get(INTERNAL_RESET_SESSION_TOKEN)
        if not user or not self.token_generator.check_token(user, token):
            return HttpResponseRedirect(reverse_lazy("recovery-request"))
        form.user = user
        response = super().form_valid(form)
        Token.objects.filter(user=user).delete()
        DeviceLoginSession.objects.filter(user=user, status=DeviceLoginSession.STATUS_APPROVED).delete()
        return response
