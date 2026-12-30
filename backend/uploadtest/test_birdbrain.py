from uuid import uuid4

from django.contrib.auth.models import User
from rest_framework.test import APITestCase

from .models import BirdBrainProgress, Profile


def snapshot(n):
    empty = dict(easy=False, groups=[], imageCount=3, scores={})
    score = {"total": n, "correct": n}
    sight = dict(empty, scores={"jay": score}, daily={"2026-12-28": score}) if n else empty
    return {"sight": sight, "audio": empty}


class ProfileProgressTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user("birder")
        self.profile = Profile.objects.create(user=self.user, name="One")
        self.client.force_authenticate(self.user)

    def sync(self, n, base=0, profile=None, **extras):
        payload = dict(id=str(uuid4()), current=snapshot(n), base=snapshot(base))
        payload.update(extras)
        return self.client.post("/api/birdbrain/progress/", payload, format="json",
                                HTTP_X_PROFILE_ID=str((profile or self.profile).pk))

    def test_private(self):
        other = Profile.objects.create(user=User.objects.create_user("other"), name="Other")
        self.assertEqual(self.sync(10, profile=other).status_code, 404)
        self.sync(20)
        sibling = Profile.objects.create(user=self.user, name="Two")
        self.assertEqual(self.sync(0, profile=sibling).data, snapshot(0))
        self.client.force_authenticate(None)
        self.assertIn(self.sync(0).status_code, [401, 403])

    def test_import_then_restore_and_retry(self):
        self.sync(0)
        self.assertEqual(self.sync(627, 627, importCatalyst=True).data, snapshot(627))
        self.assertEqual(self.sync(45, 45, importCatalyst=True).data, snapshot(627))
        token = str(uuid4())
        self.sync(628, 627, id=token)
        self.sync(629, 627)
        self.assertEqual(self.sync(628, 627, id=token).data, snapshot(630))
        self.assertEqual(self.sync(0).data, snapshot(630))
        self.assertEqual(BirdBrainProgress.objects.get().answers, 630)

    def test_trail_pass_survives_sync_and_lower_replay(self):
        self.sync(10)
        key = "trail:v1:feeder:0"
        for correct in (4, 2):
            current = snapshot(14)
            current["sight"]["badgeFacts"] = {key: correct}
            reply = self.sync(14, 10, current=current)
            self.assertEqual(reply.data["sight"]["badgeFacts"][key], 4)
        self.assertEqual(self.sync(0).data["sight"]["badgeFacts"][key], 4)

    def test_clear_and_stale_reconnect(self):
        self.sync(20)
        self.sync(0, 20)
        self.assertEqual(self.sync(20, 20).data, snapshot(0))

    def test_validation(self):
        self.sync(20)
        invalid = snapshot(4)
        invalid["sight"]["scores"]["jay"]["correct"] = 7
        self.assertEqual(self.sync(0, current=invalid).status_code, 400)
        self.assertEqual(self.sync(0).data, snapshot(20))

    def test_field_badges_merge_and_reset(self):
        first, second = snapshot(5), snapshot(4)
        first["sight"]["badgeFacts"] = {"run": 5, "at:fire:1": 1800000000}
        second["sight"]["badgeFacts"] = {"run": 3, "at:fire:1": 1799999999, "area:Asia": 1}
        self.sync(0, current=first)
        result = self.sync(0, current=second).data
        self.assertEqual(result["sight"]["badgeFacts"], {"run": 5, "at:fire:1": 1799999999, "area:Asia": 1})
        self.assertEqual(self.sync(0, 9).data, snapshot(0))

    def test_opt_in_circle_requires_acceptance_and_filters_children(self):
        friend = Profile.objects.create(user=self.user, name="Two")
        child = Profile.objects.create(user=self.user, name="Kid", is_kid=True)
        def call(p, action="status", value=""):
            return self.client.post("/api/birdbrain/circle/", dict(action=action,value=str(value)),
                                    format="json", HTTP_X_PROFILE_ID=str(p.pk))
        self.assertFalse(call(self.profile).data["enabled"])
        self.assertEqual(call(child,"join").status_code,403)
        self.sync(5)
        mine = call(self.profile,"join").data["me"]["id"]
        self.assertEqual(call(self.profile,"feature","sight").data["me"]["featured"],"sight")
        theirs = call(friend,"join").data["me"]["id"]
        code = call(friend,"invite").data["invite"]
        self.assertEqual(call(self.profile,"request",code).data["friends"],[])
        self.assertEqual(call(self.profile,"request",code).status_code,400)
        self.assertEqual(call(self.profile,"cheer",theirs).status_code,400)
        row = call(friend,"accept",mine).data["friends"][0]
        self.assertEqual(row["discoveries"],1)
        self.assertNotIn("scores",row)
        self.assertEqual(call(self.profile,"feature","perfect").status_code,400)
        call(self.profile,"cheer",theirs)
        self.assertTrue(call(friend).data["friends"][0]["received"])
        call(friend,"leave")
        self.assertEqual(call(self.profile).data["friends"],[])

    def test_cross_account_shared_goals(self):
        from django.utils import timezone
        from datetime import timedelta
        today = timezone.now().date()
        week = today - timedelta(days=today.weekday())
        other = Profile.objects.create(user=User.objects.create_user("friend"), name="Other")
        def act(profile, action, value=""):
            self.client.force_authenticate(profile.user)
            return self.client.post("/api/birdbrain/circle/", {"action":action,"value":str(value)}, format="json",
                                    HTTP_X_PROFILE_ID=str(profile.pk)).data
        for profile in [self.profile, other]:
            record = snapshot(10)
            record["sight"]["daily"] = {str(today): {"total":10, "correct":8}}
            record["sight"]["badgeFacts"] = {f"visit:{week}:Europe":1, f"trip:{today.year}-{today.month}:jay":1}
            BirdBrainProgress.objects.create(profile=profile,snapshot=record)
            act(profile,"join")
        code = act(other,"invite")["invite"]
        sender = act(self.profile,"request",code)["me"]["id"]
        row = act(other,"accept",sender)["friends"][0]
        self.assertEqual(row["position"],1)
        self.assertEqual(act(self.profile,"status")["friends"][0]["position"],1)
        self.assertEqual((row["streak"],row["together"],row["regions"],row["expedition"]),(1,16,1,1))
        self.assertEqual(act(other,"remove",sender)["friends"],[])
        self.assertEqual(act(self.profile,"status")["friends"],[])

    def test_circle_invites_and_local_week(self):
        from datetime import datetime, timezone
        from unittest.mock import patch
        other = Profile.objects.create(user=self.user, name="Friend")
        def call(p, action="status", value="", offset="-300"):
            return self.client.post("/api/birdbrain/circle/", dict(action=action,value=str(value),offset=offset),
                                    format="json", HTTP_X_PROFILE_ID=str(p.pk))
        saved = snapshot(2)
        saved["sight"]["daily"] = {"2026-12-27":{"correct":2,"total":2}}
        self.sync(0,current=saved)
        with patch("uploadtest.birdcircle.timezone.now",return_value=datetime(2026,12,28,1,tzinfo=timezone.utc)):
            self.assertEqual(call(self.profile,"join").data["me"]["weekly"],2)
            self.assertEqual(call(self.profile,offset="0").data["me"]["weekly"],0)
        self.assertEqual(call(self.profile,offset="900").status_code,400)
        friend = call(other,"join").data["me"]["id"]
        old = call(other,"invite").data["invite"]
        call(other,"revoke")
        self.assertEqual(call(self.profile,"request",old).status_code,400)
        code = call(other,"invite").data["invite"]
        result = call(self.profile,"request",code[:8]+"-"+code[8:])
        self.assertEqual(result.data["outgoing"][0]["id"],friend)
        fresh = call(other,"invite").data["invite"]
        self.assertEqual(call(self.profile,"request",fresh).status_code,409)
        self.assertEqual(call(other).data["invite"],fresh)
        self.assertEqual(call(self.profile,"cancel",friend).data["outgoing"],[])
        self.assertEqual(call(other).data["incoming"],[])
