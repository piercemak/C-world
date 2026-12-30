"""Private opt-in circles. Never return another profile's raw progress."""
import secrets
from datetime import timedelta

from django.db import transaction
from django.db.models import Q
from django.utils import timezone
from rest_framework.decorators import api_view, authentication_classes, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .authentication import ExpiringTokenAuthentication
from .models import BirdCircle, BirdCheer, Profile
from .views import _get_active_profile

PINS = {"flight", "fire", "perfect", "globe", "owl", "early", "pair", "recall",
        "natural", "brain", "sight", "sound", "both", "days"}


def earned(snapshot, pin):
    if pin not in PINS:
        return False
    if any(k.startswith("at:" + pin + ":") for mode in snapshot.values()
           for k in mode.get("badgeFacts", {})):
        return True
    # The four original badges predate timestamps.
    def identified(mode):
        return {k for k, v in snapshot.get(mode, {}).get("scores", {}).items() if v["correct"]}
    if pin == "days":
        return len({day for mode in snapshot.values() for day, score in mode.get("daily", {}).items()
                    if score["total"]}) >= 3
    if pin == "sight":
        return bool(identified("sight"))
    if pin == "sound":
        return bool(identified("audio"))
    return pin == "both" and bool(identified("sight") & identified("audio"))


def summary(member, today):
    snapshot = getattr(getattr(member.profile, "birdbrain", None), "snapshot", {})
    monday = today - timedelta(days=today.weekday())
    active, trip, visits, discoveries = set(), set(), set(), set()
    weekly = 0
    month = f"trip:{today.year}-{today.month}:"
    for mode in snapshot.values():
        for key, score in mode.get("daily", {}).items():
            try:
                year, month_num, date_num = map(int, key.split("-"))
                day = today.replace(year=year, month=month_num, day=date_num)
            except (ValueError, OverflowError):
                continue
            if score["total"]:
                active.add(day)
            if monday <= day <= today:
                weekly += score["correct"]
        for key in mode.get("badgeFacts", {}):
            if key.startswith(month):
                trip.add(key)
            if key.startswith("visit:" + str(monday) + ":"):
                visits.add(key)
        discoveries.update(k for k, v in mode["scores"].items() if v["correct"])
    return dict(id=member.pk, name=member.profile.name, weekly=weekly, discoveries=len(discoveries),
                featured=member.featured if earned(snapshot, member.featured) else ""), active, trip, visits


def shared_days(a, b, today):
    common = a & b
    day = today if today in common else today - timedelta(days=1)
    count = 0
    while day in common:
        count += 1
        day -= timedelta(days=1)
    return count


def identity(member):
    return {"id": member.pk, "name": member.profile.name}


@api_view(["POST"])
@authentication_classes([ExpiringTokenAuthentication])
@permission_classes([IsAuthenticated])
@transaction.atomic
def circle(request):
    profile, error = _get_active_profile(request)
    if error is not None:
        return error
    if profile.is_kid or not isinstance(request.data, dict):
        return Response(status=403)
    action = request.data.get("action", "status")
    value = request.data.get("value", "")
    if not isinstance(value, str) or len(value) > 32:
        return Response(status=400)
    now = timezone.now()
    # Scores and expedition stamps use the learner's calendar on both clients.
    offset = request.data.get("offset", "0")
    try:
        minutes = int(offset)
    except (ValueError, TypeError, OverflowError):
        return Response(status=400)
    if not -720 <= minutes <= 840:
        return Response(status=400)
    today = (now + timedelta(minutes=minutes)).date()
    invalid = Response({"error": "Invite or selection unavailable"}, status=400)
    if action == "join":
        Profile.objects.select_for_update().get(pk=profile.pk)
        BirdCircle.objects.get_or_create(profile=profile)
    members = BirdCircle.objects.filter(profile__is_kid=False)
    me = members.filter(profile=profile).first()
    if not me:
        return Response({"enabled": False}) if action == "status" else invalid
    if action == "leave":
        me.delete()
        return Response({"enabled": False})
    if action == "revoke":
        me.invite = me.expires = None
        me.save(update_fields=["invite", "expires"])
    elif action == "invite":
        me.invite = secrets.token_hex(8).upper()
        me.expires = now + timedelta(hours=24)
        me.save(update_fields=["invite", "expires"])
    elif action == "request":
        code = "".join(value.split()).replace("-", "").upper()
        target = members.select_for_update().filter(invite=code, expires__gt=now).first()
        if not target or target == me or me.friends.filter(pk=target.pk).exists() or me.incoming.filter(pk=target.pk).exists():
            return invalid
        if me.requests.filter(pk=target.pk).exists():
            return Response({"error":"Pending request"}, status=409)
        me.requests.add(target)
        target.invite = None
        target.save(update_fields=["invite"])
    elif action in ("accept", "decline", "remove", "cheer", "cancel"):
        if not value.isascii() or not value.isdigit() or len(value) > 18:
            return invalid
        relation = me.incoming if action in ("accept", "decline") else me.friends
        if action == "cancel":
            relation = me.requests
        other = relation.filter(profile__is_kid=False, pk=int(value)).first()
        if not other:
            return invalid
        if action == "cancel":
            me.requests.remove(other)
        elif action in ("accept", "decline"):
            me.incoming.remove(other)
            if action == "accept":
                me.friends.add(other)
        elif action == "remove":
            me.friends.remove(other)
            BirdCheer.objects.filter(Q(sender=me, recipient=other) | Q(sender=other, recipient=me)).delete()
        else:
            BirdCheer.objects.get_or_create(sender=me, recipient=other, day=now.date())
    elif action == "feature":
        if value and not earned(getattr(getattr(profile, "birdbrain", None), "snapshot", {}), value):
            return invalid
        me.featured = value
        me.save(update_fields=["featured"])
    elif action not in ("status", "join"):
        return invalid
    own, active, trip, visits = summary(me, today)
    rows = []
    sent = set(me.sent.filter(day=now.date()).values_list("recipient_id", flat=True))
    received = set(me.received.filter(day=now.date()).values_list("sender_id", flat=True))
    for other in me.friends.filter(profile__is_kid=False).select_related("profile__birdbrain"):
        row, days, other_trip, regions = summary(other, today)
        row.update(streak=shared_days(active, days, today), expedition=len(trip | other_trip),
                   regions=len(visits | regions), together=own["weekly"]+row["weekly"],
                   cheered=other.pk in sent, received=other.pk in received)
        rows.append(row)
    # Equal scores share a rank, with stable ordering across profiles.
    board = sorted([own, *rows], key=lambda r: (-r["weekly"], r["id"]))
    for i, row in enumerate(board):
        row["position"] = board[i-1]["position"] if i and row["weekly"] == board[i-1]["weekly"] else i+1
    return Response(dict(enabled=True, me=own, friends=rows,
                         outgoing=[identity(m) for m in me.requests.filter(profile__is_kid=False).select_related("profile")],
                         invite=me.invite if me.expires and me.expires > now else None,
                         incoming=[identity(m) for m in me.incoming.filter(profile__is_kid=False).select_related("profile")]),
                    headers={"Cache-Control": "private, no-store"})
