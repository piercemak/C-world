from uploadtest.birdbrain import birdbrain_progress
from uploadtest.birdcircle import circle
from uploadtest.request_search import request_search
from uploadtest.views import (
    get_signed_url,
    get_signed_episode_url,
    send_request_email,
    register_user,
    login_user,
    logout_user,
    me,
    profiles,
    profile_detail,
    progress,
    history,
    device_login_start,
    device_login_poll,
    device_login_approve,
    device_login_qr,
    account_approval,
)
from uploadtest.catalog_views import catalog_media_v1, catalog_v1, playback_session, episode_availability
from uploadtest.hls import hls_manifest
from django.conf import settings
from django.views.generic import TemplateView
from uploadtest.recovery import RequestReset, ConfirmReset
from django.urls import path
from django.contrib import admin

def recovery_page(step):
    return TemplateView.as_view(template_name="recovery/page.html",
                                extra_context={"step": step, "web_url": settings.CWORLD_PUBLIC_WEB_URL})


urlpatterns = [
    path("api/auth/forgot-password/", RequestReset.as_view(), name="recovery-request"),
    path("api/auth/forgot-password/sent/", recovery_page("sent"), name="recovery-sent"),
    path("api/auth/reset-password/complete/", recovery_page("complete"), name="recovery-complete"),
    path("api/auth/reset-password/<uidb64>/<token>/", ConfirmReset.as_view(), name="recovery-confirm"),
    path("api/request-search/", request_search),
    path('admin/', admin.site.urls),
    path('api/signed-url/', get_signed_url),
    path('api/signed-episode-url/', get_signed_episode_url),
    path('api/send-request/', send_request_email),
    path("api/auth/register/", register_user),
    path("api/auth/login/", login_user),
    path("api/auth/logout/", logout_user),
    path("api/auth/me/", me),
    path("api/auth/device/start/", device_login_start),
    path("api/auth/device/poll/", device_login_poll),
    path("api/auth/device/approve/", device_login_approve),
    path("api/auth/device/qr/", device_login_qr),
    path("api/auth/approval/<str:token>/", account_approval, name="account-approval"),
    path("api/profiles/", profiles),
    path("api/profiles/<int:profile_id>/", profile_detail),
    path("api/progress/", progress),
    path("api/birdbrain/progress/", birdbrain_progress),
    path("api/birdbrain/circle/", circle),
    path("api/history/", history),
    path("api/catalog/v1/", catalog_v1),
    path("api/catalog/v1/media/<str:media_id>/", catalog_media_v1),
    path("api/catalog/v1/media/<str:media_id>/availability/", episode_availability),
    path("api/playback/session/", playback_session),
    path("api/playback/hls/<str:media_id>/<path:manifest_path>", hls_manifest),
]
