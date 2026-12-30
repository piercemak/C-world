"""Private, profile-scoped synchronization. Counters are self-reported, not competitive scores."""
import json
import math
from uuid import UUID

from django.db import transaction
from rest_framework.decorators import api_view, authentication_classes, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .authentication import ExpiringTokenAuthentication
from .models import BirdBrainProgress, Profile
from .views import _get_active_profile


MODES = ("sight", "audio")
HISTORY = ("scores", "daily", "reviews", "confusions", "lastCorrectDay", "discoveries", "badgeFacts")


def require(ok):
    if not ok:
        raise ValueError("Invalid progress")


def integer(x):
    return type(x) is int and 0 <= x <= 1_000_000_000


def number(x):
    return type(x) in (int, float) and abs(x) < 1e12 and math.isfinite(x)


def validate(snapshot):
    require(isinstance(snapshot, dict) and set(snapshot) == set(MODES))
    for p in snapshot.values():
        require(isinstance(p, dict) and type(p["easy"]) is bool and p["imageCount"] in (1, 2, 3, 4, 5))
        require(integer(p["imageCount"]) and isinstance(p["scores"], dict))
        for name in HISTORY:
            require(isinstance(p.get(name, {}), dict))
        for name in ("groups", "favorites"):
            values = p.get(name, [])
            require(isinstance(values, list) and all(isinstance(x, str) for x in values))
        for name in ("lessonLength", "retention", "dailyGoal"):
            require(name not in p or integer(p[name]) and 1 <= p[name] <= 100)
        if "localFilter" in p:
            f = p["localFilter"]
            require(isinstance(f["region"], str) and isinstance(f["habitat"], str)
                    and integer(f["period"]) and f["period"] <= 12)
        for name in ("scores", "daily"):
            for s in p.get(name, {}).values():
                require(integer(s["total"]) and integer(s["correct"]) and s["correct"] <= s["total"])
        require(all(len(k) <= 256 and type(v) is int and 0 <= v < 10**11
                    for k, v in p.get("badgeFacts", {}).items()))
        for r in p.get("reviews", {}).values():
            require(integer(r["level"]) and integer(r["last"]) and isinstance(r["file"], str) and number(r["due"]))
            for k in ("after", "lapses", "model", "misses", "grade"):
                require(k not in r or integer(r[k]))
            for k in ("anchor", "seconds", "difficulty"):
                require(k not in r or number(r[k]))
            photos = r.get("priorPhotos", [])
            require(isinstance(photos, list) and all(isinstance(x, str) for x in photos))
        require(all(number(x) for x in p.get("discoveries", {}).values()))
        require(all(isinstance(x, str) for x in p.get("lastCorrectDay", {}).values()))
        for counts in p.get("confusions", {}).values():
            require(isinstance(counts, dict) and all(integer(n) for n in counts.values()))


def totals(snapshot):
    scores = [s for mode in snapshot.values() for s in mode["scores"].values()]
    return sum(s["total"] for s in scores), sum(s["correct"] for s in scores)


def merge(remote, base, current):
    # Apply only this device's changes since its last acknowledgement.
    if base.get("scores") and not current["scores"]:
        for field in HISTORY:
            remote.pop(field, None)
        remote["scores"] = {}
    for field in ("scores", "daily", "confusions"):
        for key, counts in current.get(field, {}).items():
            old = base.get(field, {}).get(key, {})
            if old == counts:
                continue
            dest = remote.setdefault(field, {}).setdefault(key, {})
            for k, value in counts.items():
                dest[k] = dest.get(k, 0) + max(0, value - old.get(k, 0))
    for field in ("reviews", "lastCorrectDay", "discoveries"):
        for key, value in current.get(field, {}).items():
            if value == base.get(field, {}).get(key):
                continue
            dest = remote.setdefault(field, {})
            if field == "discoveries" and key in dest:
                value = min(dest[key], value)
            if field == "reviews" and dest.get(key, {}).get("anchor", 0) > value.get("anchor", 0):
                continue
            dest[key] = value
    # Concurrent devices keep the best run and earliest unlock of each tier.
    for key, value in current.get("badgeFacts", {}).items():
        if value != base.get("badgeFacts", {}).get(key):
            facts = remote.setdefault("badgeFacts", {})
            combine = min if key.startswith("at:") else max
            facts[key] = combine(value, facts.get(key, value))
    for field in ("favorites", "groups"):
        before, after = set(base.get(field, [])), set(current.get(field, []))
        if before != after:
            remote[field] = sorted((set(remote.get(field, [])) - (before - after)) | (after - before))
    for field in ("localFilter", "easy", "imageCount", "dailyGoal", "lessonLength", "retention"):
        if base.get(field) != current.get(field):
            if field in current:
                remote[field] = current[field]
            else:
                remote.pop(field, None)


@api_view(["POST"])
@authentication_classes([ExpiringTokenAuthentication])
@permission_classes([IsAuthenticated])
def birdbrain_progress(request):
    profile, error = _get_active_profile(request)
    if error is not None:
        return error
    data = request.data
    try:
        receipt = str(UUID(data["id"]))
        current, base = data["current"], data["base"]
        validate(current)
        validate(base)
    except (ValueError, KeyError, TypeError, AttributeError, OverflowError):
        return Response({"error": "Invalid BirdBrain save"}, status=400)

    with transaction.atomic():
        Profile.objects.select_for_update().get(pk=profile.pk, user=request.user)
        row, _ = BirdBrainProgress.objects.get_or_create(profile=profile)
        if receipt not in row.receipts:
            # Prefer the original larger Catalyst history during initial migration.
            # Empty clients only hydrate. Never add two copies of legacy history.
            if not row.snapshot or (data.get("importCatalyst") is True and totals(base)[0] > row.answers):
                row.snapshot = current
            else:
                for mode in MODES:
                    merge(row.snapshot[mode], base[mode], current[mode])
            if len(json.dumps(row.snapshot, separators=(",", ":"))) > 1_100_000:
                return Response({"error": "BirdBrain save too large"}, status=413)
            row.answers, row.correct = totals(row.snapshot)
            row.receipts = (row.receipts + [receipt])[-512:]
            row.save()
        return Response(row.snapshot, headers={"Cache-Control": "private, no-store"})
