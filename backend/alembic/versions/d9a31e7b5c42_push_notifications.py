"""Add FCM devices and CMS notification campaign history."""
from collections.abc import Sequence
from typing import Union

from alembic import op
import sqlalchemy as sa


revision: str = "d9a31e7b5c42"
down_revision: Union[str, None] = "2b7e4c6d910a"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "notification_devices",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("firebase_uid", sa.String(128), nullable=False),
        sa.Column("installation_id", sa.String(200), nullable=False),
        sa.Column("platform", sa.String(20), server_default="android", nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
    )
    op.create_index("ix_notification_devices_firebase_uid", "notification_devices", ["firebase_uid"])
    op.create_index("ix_notification_devices_installation_id", "notification_devices", ["installation_id"], unique=True)

    op.create_table(
        "notification_campaigns",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("body", sa.String(500), nullable=False),
        sa.Column("audience", sa.String(20), nullable=False),
        sa.Column("status", sa.String(20), server_default="pending", nullable=False),
        sa.Column("screen", sa.String(24), server_default="home", nullable=False),
        sa.Column("customer_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("device_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("delivered_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("failed_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("created_by", sa.String(128), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
    )
    op.create_index("ix_notification_campaigns_created_by", "notification_campaigns", ["created_by"])
    op.create_index("ix_notification_campaigns_created_at", "notification_campaigns", ["created_at"])
    op.create_index("ix_notification_campaigns_status", "notification_campaigns", ["status"])


def downgrade() -> None:
    op.drop_index("ix_notification_campaigns_status", table_name="notification_campaigns")
    op.drop_index("ix_notification_campaigns_created_at", table_name="notification_campaigns")
    op.drop_index("ix_notification_campaigns_created_by", table_name="notification_campaigns")
    op.drop_table("notification_campaigns")
    op.drop_index("ix_notification_devices_installation_id", table_name="notification_devices")
    op.drop_index("ix_notification_devices_firebase_uid", table_name="notification_devices")
    op.drop_table("notification_devices")
