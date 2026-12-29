from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("uploadtest", "0006_accountapprovalrequest")]
    operations = [
        migrations.CreateModel(
            name="BirdBrainProgress",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("snapshot", models.JSONField(default=dict)),
                ("receipts", models.JSONField(default=list)),
                ("answers", models.PositiveBigIntegerField(default=0)),
                ("correct", models.PositiveBigIntegerField(default=0)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                ("profile", models.OneToOneField(on_delete=models.CASCADE, related_name="birdbrain", to="uploadtest.profile")),
            ],
        )
    ]
