from datetime import datetime, timezone
from itertools import islice

from firebase_admin import messaging
from firebase_admin.exceptions import FirebaseError
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.core.auth import AdminIdentity, Identity, firebase_app, get_current_identity, require_admin_roles
from app.db.session import get_session
from app.models import AuditEvent, CustomerProfile, NotificationCampaign, NotificationDevice
from app.schemas.notifications import (
    NotificationCampaignPublic,
    NotificationCampaignWrite,
    NotificationDeviceWrite,
    NotificationRecipientPublic,
    NotificationRecipientsPage,
)

router = APIRouter(tags=["notifications"])


@router.post("/notifications/device", status_code=204)
def register_device(
    body: NotificationDeviceWrite,
    identity: Identity = Depends(get_current_identity),
    session: Session = Depends(get_session),
) -> None:
    profile = session.scalar(select(CustomerProfile).where(CustomerProfile.firebase_uid == identity.uid))
    if profile is None:
        raise HTTPException(status_code=403, detail="Complete your customer profile before enabling notifications")
    device = session.scalar(select(NotificationDevice).where(NotificationDevice.installation_id == body.installation_id))
    if device is None:
        device = NotificationDevice(
            firebase_uid=identity.uid,
            installation_id=body.installation_id,
            platform=body.platform,
        )
        session.add(device)
    else:
        device.firebase_uid = identity.uid
        device.platform = body.platform
        device.updated_at = datetime.now(timezone.utc)
    session.commit()


@router.delete("/notifications/device", status_code=204)
def unregister_devices(
    identity: Identity = Depends(get_current_identity),
    session: Session = Depends(get_session),
) -> None:
    devices = list(session.scalars(select(NotificationDevice).where(NotificationDevice.firebase_uid == identity.uid)))
    for device in devices:
        session.delete(device)
    session.commit()


@router.get("/admin/notifications/recipients", response_model=NotificationRecipientsPage)
def notification_recipients(
    q: str | None = Query(default=None, max_length=120),
    limit: int = Query(default=100, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    session: Session = Depends(get_session),
    _admin: AdminIdentity = Depends(require_admin_roles("admin", "super_admin")),
) -> list[NotificationRecipientPublic]:
    statement = (
        select(
            CustomerProfile.firebase_uid,
            CustomerProfile.name,
            CustomerProfile.email,
            CustomerProfile.customer_type,
            func.count(NotificationDevice.id).label("device_count"),
        )
        .join(NotificationDevice, NotificationDevice.firebase_uid == CustomerProfile.firebase_uid)
    )
    if q and q.strip():
        term = f"%{q.strip()}%"
        statement = statement.where(or_(
            CustomerProfile.name.ilike(term),
            CustomerProfile.email.ilike(term),
            CustomerProfile.company_name.ilike(term),
        ))
    statement = statement.group_by(
        CustomerProfile.firebase_uid, CustomerProfile.name,
        CustomerProfile.email, CustomerProfile.customer_type,
    ).order_by(CustomerProfile.name).limit(limit + 1).offset(offset)
    rows = list(session.execute(statement))
    return NotificationRecipientsPage(
        items=[NotificationRecipientPublic(**row._mapping) for row in rows[:limit]],
        has_more=len(rows) > limit,
    )


def _chunks(values: list[str], size: int = 500):
    iterator = iter(values)
    while chunk := list(islice(iterator, size)):
        yield chunk


@router.post("/admin/notifications/send", response_model=NotificationCampaignPublic)
def send_notification(
    body: NotificationCampaignWrite,
    session: Session = Depends(get_session),
    admin: AdminIdentity = Depends(require_admin_roles("admin", "super_admin")),
) -> NotificationCampaignPublic:
    if body.audience == "all":
        devices = list(session.scalars(select(NotificationDevice)))
    else:
        profiles = set(session.scalars(select(CustomerProfile.firebase_uid).where(
            CustomerProfile.firebase_uid.in_(body.customer_uids),
        )))
        if profiles != set(body.customer_uids):
            raise HTTPException(status_code=422, detail="One or more selected customers are no longer available")
        devices = list(session.scalars(select(NotificationDevice).where(
            NotificationDevice.firebase_uid.in_(body.customer_uids),
        )))

    if not devices:
        raise HTTPException(status_code=409, detail="No selected customers currently have notifications enabled")

    installation_ids = list(dict.fromkeys(device.installation_id for device in devices))
    customer_count = len({device.firebase_uid for device in devices})
    campaign = NotificationCampaign(
        title=body.title.strip(),
        body=body.body.strip(),
        audience=body.audience,
        status="pending",
        screen=body.screen,
        customer_count=customer_count,
        device_count=len(installation_ids),
        created_by=admin.uid,
    )
    session.add(campaign)
    session.flush()
    session.add(AuditEvent(
        actor_uid=admin.uid,
        action="notification_campaign.created",
        entity_type="notification_campaign",
        entity_id=str(campaign.id),
        change_summary={"audience": body.audience, "customers": customer_count, "devices": len(installation_ids)},
    ))
    session.commit()

    delivered = 0
    failed = 0
    invalid_ids: set[str] = set()
    try:
        app = firebase_app()
        for group in _chunks(installation_ids):
            result = messaging.send_each_for_multicast(
                messaging.MulticastMessage(
                    fids=group,
                    notification=messaging.Notification(title=campaign.title, body=campaign.body),
                    android=messaging.AndroidConfig(
                        priority="high",
                        notification=messaging.AndroidNotification(
                            channel_id="enertech_updates",
                            sound="default",
                        ),
                    ),
                    data={"screen": campaign.screen, "campaign_id": str(campaign.id)},
                ),
                app=app,
            )
            delivered += result.success_count
            failed += result.failure_count
            for installation_id, response in zip(group, result.responses):
                if not response.success and isinstance(response.exception, messaging.UnregisteredError):
                    invalid_ids.add(installation_id)
    except HTTPException as error:
        campaign.status = "failed"
        campaign.failed_count = len(installation_ids)
        session.commit()
        raise error
    except (FirebaseError, ValueError, RuntimeError) as error:
        campaign.status = "failed"
        campaign.failed_count = len(installation_ids)
        session.commit()
        raise HTTPException(status_code=502, detail="Firebase could not send this notification. Check Cloud Messaging setup and try again.") from error

    if invalid_ids:
        for device in session.scalars(select(NotificationDevice).where(NotificationDevice.installation_id.in_(invalid_ids))):
            session.delete(device)
    campaign.delivered_count = delivered
    campaign.failed_count = failed
    campaign.status = "sent" if failed == 0 else "partial" if delivered else "failed"
    session.add(AuditEvent(
        actor_uid=admin.uid,
        action="notification_campaign.sent",
        entity_type="notification_campaign",
        entity_id=str(campaign.id),
        change_summary={"status": campaign.status, "delivered": delivered, "failed": failed},
    ))
    session.commit()
    session.refresh(campaign)
    return NotificationCampaignPublic.model_validate(campaign)


@router.get("/admin/notifications/campaigns", response_model=list[NotificationCampaignPublic])
def list_notification_campaigns(
    limit: int = Query(default=50, ge=1, le=100),
    session: Session = Depends(get_session),
    _admin: AdminIdentity = Depends(require_admin_roles("admin", "super_admin")),
) -> list[NotificationCampaignPublic]:
    campaigns = session.scalars(select(NotificationCampaign).order_by(
        NotificationCampaign.created_at.desc(), NotificationCampaign.id.desc(),
    ).limit(limit))
    return [NotificationCampaignPublic.model_validate(campaign) for campaign in campaigns]
