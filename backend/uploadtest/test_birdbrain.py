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
