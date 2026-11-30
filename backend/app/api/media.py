import logging
import os
from pathlib import Path, PurePosixPath
from tempfile import NamedTemporaryFile
from uuid import uuid4
from urllib.parse import quote, urlsplit

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from fastapi.responses import FileResponse
from pydantic import BaseModel, HttpUrl
from sqlalchemy.orm import Session

from app.core.auth import AdminIdentity, require_admin_roles
from app.core.config import get_settings
from app.db.session import get_session
from app.models import AuditEvent

logger = logging.getLogger(__name__)
ROUTER_TAG = "media library"
router = APIRouter(prefix="/admin/media", tags=[ROUTER_TAG])
public_router = APIRouter(prefix="/media", tags=[ROUTER_TAG])
EDITOR_ROLES = ("content_editor", "admin", "super_admin")
MAX_FILE_BYTES = 20 * 1024 * 1024
MAX_FAQ_VIDEO_BYTES = 50 * 1024 * 1024
ALLOWED_SIGNATURES = {
    "image/jpeg": (b"\xff\xd8\xff", ".jpg"),
    "image/png": (b"\x89PNG\r\n\x1a\n", ".png"),
    "application/pdf": (b"%PDF-", ".pdf"),
}
PUBLIC_FILE_TYPES = {
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".png": "image/png",
    ".webp": "image/webp",
    ".pdf": "application/pdf",
    ".mp4": "video/mp4",
    ".webm": "video/webm",
}


class MediaAssetPublic(BaseModel):
    url: HttpUrl
    path: str
    bucket: str
    content_type: str
    size_bytes: int


def detect_media_payload(payload: bytes, *, allow_pdf: bool = True) -> tuple[str, str] | None:
    """Detect supported image (or optional PDF) MIME type and extension from magic bytes."""
    for content_type, (signature, extension) in ALLOWED_SIGNATURES.items():
        if not allow_pdf and content_type == "application/pdf":
            continue
        if payload.startswith(signature):
            return content_type, extension
    if len(payload) >= 12 and payload.startswith(b"RIFF") and payload[8:12] == b"WEBP":
        return "image/webp", ".webp"
    return None


def _storage_root() -> Path:
    return Path(get_settings().media_storage_path).expanduser().resolve()


def _safe_relative_path(value: str) -> Path:
    """Accept only clean POSIX relative paths; reject traversal and platform separators."""
    if not value or "\\" in value or "\x00" in value:
        raise ValueError("Invalid media path")
    relative = PurePosixPath(value)
    if relative.is_absolute() or any(part in ("", ".", "..") for part in relative.parts):
        raise ValueError("Invalid media path")
    return Path(*relative.parts)


def _public_media_url(relative_path: str) -> str:
    base_url = get_settings().public_api_base_url.strip().rstrip("/")
    parsed_base = urlsplit(base_url)
    if not parsed_base.scheme or not parsed_base.hostname or parsed_base.username or parsed_base.password or parsed_base.query or parsed_base.fragment or parsed_base.path:
        if not base_url:
            raise HTTPException(status_code=503, detail="Set PUBLIC_API_BASE_URL before uploading media")
        raise HTTPException(status_code=503, detail="Set PUBLIC_API_BASE_URL to an API origin without a path or credentials")
    if get_settings().app_env.lower() == "production" and parsed_base.scheme != "https":
        raise HTTPException(status_code=503, detail="Set PUBLIC_API_BASE_URL to the public HTTPS API address")
    return f"{base_url}/api/v1/media/files/{quote(relative_path, safe='/')}"


def _save_media_file(relative_path: str, payload: bytes) -> Path:
    try:
        relative = _safe_relative_path(relative_path)
        root = _storage_root()
        destination = (root / relative).resolve()
        destination.relative_to(root)
        destination.parent.mkdir(parents=True, exist_ok=True)
        # Replace atomically so interrupted uploads never leave partial files at the public URL.
        temporary_path: Path | None = None
        try:
            with NamedTemporaryFile(mode="wb", dir=destination.parent, prefix=".upload-", delete=False) as temporary:
                temporary_path = Path(temporary.name)
                temporary.write(payload)
            os.replace(temporary_path, destination)
        except Exception:
            if temporary_path is not None:
                temporary_path.unlink(missing_ok=True)
            raise
        return destination
    except (OSError, ValueError) as error:
        logger.exception("Local media write failed")
        raise HTTPException(status_code=503, detail="Could not save media to the persistent server storage") from error


async def upload_media_bytes_to_storage(
    *,
    payload: bytes,
    content_type: str,
    extension: str,
    folder: str,
    actor_uid: str,
    audit_action: str,
    session: Session,
) -> MediaAssetPublic:
    """Atomically save validated media to the VPS volume and record an audit event."""
    clean_folder = folder.strip("/")
    try:
        folder_path = _safe_relative_path(clean_folder) if clean_folder else Path()
    except ValueError as error:
        raise HTTPException(status_code=500, detail="Invalid media storage folder") from error
    storage_path = (folder_path / f"{uuid4().hex}{extension}").as_posix()
    public_url = _public_media_url(storage_path)
    _save_media_file(storage_path, payload)
    session.add(AuditEvent(
        actor_uid=actor_uid,
        action=audit_action,
        entity_type="media_asset",
        entity_id=storage_path,
        change_summary={"content_type": content_type, "size_bytes": len(payload)},
    ))
    try:
        session.commit()
    except Exception:
        session.rollback()
        # The newly written file is harmless and can be removed; never return a URL
        # for an upload whose audit transaction failed.
        try:
            (_storage_root() / _safe_relative_path(storage_path)).unlink(missing_ok=True)
        except (OSError, ValueError):
            logger.exception("Could not clean up media after database commit failed")
        raise
    return MediaAssetPublic(
        url=public_url,
        path=storage_path,
        bucket="local",
        content_type=content_type,
        size_bytes=len(payload),
    )


@router.post("/upload", response_model=MediaAssetPublic, status_code=status.HTTP_201_CREATED)
async def upload_media(
    file: UploadFile = File(...),
    session: Session = Depends(get_session),
    admin: AdminIdentity = Depends(require_admin_roles(*EDITOR_ROLES)),
) -> MediaAssetPublic:
    payload = await file.read(MAX_FILE_BYTES + 1)
    if not payload or len(payload) > MAX_FILE_BYTES:
        raise HTTPException(status_code=413, detail="Choose a file smaller than 20 MB")
    detected = detect_media_payload(payload, allow_pdf=True)
    if detected is None:
        raise HTTPException(status_code=415, detail="Upload a PNG, JPEG, WebP image, or PDF document")
    content_type, extension = detected
    return await upload_media_bytes_to_storage(
        payload=payload,
        content_type=content_type,
        extension=extension,
        folder="cms",
        actor_uid=admin.uid,
        audit_action="media.uploaded",
        session=session,
    )


@router.post("/upload-video", response_model=MediaAssetPublic, status_code=status.HTTP_201_CREATED)
async def upload_faq_video(
    file: UploadFile = File(...),
    session: Session = Depends(get_session),
    admin: AdminIdentity = Depends(require_admin_roles(*EDITOR_ROLES)),
) -> MediaAssetPublic:
    payload = await file.read(MAX_FAQ_VIDEO_BYTES + 1)
    if not payload or len(payload) > MAX_FAQ_VIDEO_BYTES:
        raise HTTPException(status_code=413, detail="Choose a video smaller than 50 MB")
    if len(payload) >= 12 and payload[4:8] == b"ftyp":
        content_type, extension = "video/mp4", ".mp4"
    elif payload.startswith(b"\x1a\x45\xdf\xa3"):
        content_type, extension = "video/webm", ".webm"
    else:
        raise HTTPException(status_code=415, detail="Upload an MP4 or WebM video")
    return await upload_media_bytes_to_storage(
        payload=payload,
        content_type=content_type,
        extension=extension,
        folder="cms/faq-videos",
        actor_uid=admin.uid,
        audit_action="media.faq_video_uploaded",
        session=session,
    )


@public_router.get("/files/{path:path}", include_in_schema=False)
def serve_public_media(path: str) -> FileResponse:
    try:
        relative = _safe_relative_path(path)
        root = _storage_root()
        target = (root / relative).resolve(strict=True)
        target.relative_to(root)
    except (OSError, ValueError):
        raise HTTPException(status_code=404, detail="Media file not found")
    content_type = PUBLIC_FILE_TYPES.get(target.suffix.lower())
    if content_type is None or not target.is_file():
        raise HTTPException(status_code=404, detail="Media file not found")
    return FileResponse(
        target,
        media_type=content_type,
        headers={"Cache-Control": "public, max-age=86400"},
    )
