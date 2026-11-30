from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, model_validator


class NotificationDeviceWrite(BaseModel):
    installation_id: str = Field(min_length=10, max_length=200)
    platform: Literal["android"] = "android"


class NotificationRecipientPublic(BaseModel):
    firebase_uid: str
    name: str
    email: str
    customer_type: str
    device_count: int


class NotificationRecipientsPage(BaseModel):
    items: list[NotificationRecipientPublic]
    has_more: bool


class NotificationCampaignWrite(BaseModel):
    title: str = Field(min_length=3, max_length=120)
    body: str = Field(min_length=3, max_length=500)
    audience: Literal["all", "selected"]
    customer_uids: list[str] = Field(default_factory=list, max_length=1000)
    screen: Literal["home", "products", "requests", "support", "account"] = "home"

    @model_validator(mode="after")
    def validate_audience(self):
        if self.audience == "selected" and not self.customer_uids:
            raise ValueError("Choose at least one customer")
        if self.audience == "all" and self.customer_uids:
            raise ValueError("Do not select individual customers for an all-customer message")
        if len(set(self.customer_uids)) != len(self.customer_uids):
            raise ValueError("A customer may only be selected once")
        return self


class NotificationCampaignPublic(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    title: str
    body: str
    audience: str
    status: str
    screen: str
    customer_count: int
    device_count: int
    delivered_count: int
    failed_count: int
    created_by: str
    created_at: datetime
