import asyncio
from io import BytesIO
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi import HTTPException
from starlette.datastructures import UploadFile

from app.api import customer_requests, media
from app.core.auth import AdminIdentity, Identity


def _settings(tmp_path: Path) -> SimpleNamespace:
    return SimpleNamespace(
        media_storage_path=str(tmp_path),
        public_api_base_url="https://api.example.test",
        app_env="production",
    )


def test_media_upload_saves_file_to_local_persistent_storage(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    session = Mock()
    payload = b"\x89PNG\r\n\x1a\nimage-bytes"
    upload = UploadFile(filename="company-logo.png", file=BytesIO(payload))
    admin = AdminIdentity(uid="cms-admin", email="admin@example.test", name="CMS Admin", role="super_admin")

    result = asyncio.run(media.upload_media(upload, session=session, admin=admin))

    assert result.content_type == "image/png"
    assert result.size_bytes == len(payload)
    assert result.bucket == "local"
    assert str(result.url) == f"https://api.example.test/api/v1/media/files/{result.path}"
    assert (tmp_path / result.path).read_bytes() == payload
    session.add.assert_called_once()
    session.commit.assert_called_once()


def test_media_upload_rejects_files_over_the_size_limit(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    upload = UploadFile(filename="too-large.png", file=BytesIO(b"\x89PNG\r\n\x1a\n" + b"x" * media.MAX_FILE_BYTES))
    admin = AdminIdentity(uid="cms-admin", email="admin@example.test", name="CMS Admin", role="super_admin")

    with pytest.raises(HTTPException) as error:
        asyncio.run(media.upload_media(upload, session=Mock(), admin=admin))

    assert error.value.status_code == 413


def test_media_upload_accepts_pdf_brochures(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    session = Mock()
    upload = UploadFile(filename="brochure.pdf", file=BytesIO(b"%PDF-1.7\ncontent"))
    admin = AdminIdentity(uid="cms-admin", email="admin@example.test", name="CMS Admin", role="super_admin")

    result = asyncio.run(media.upload_media(upload, session=session, admin=admin))
    assert result.content_type == "application/pdf"
    assert str(result.url).endswith(".pdf")
    assert (tmp_path / result.path).read_bytes().startswith(b"%PDF-")


def test_faq_video_upload_accepts_mp4_and_rejects_other_files(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    admin = AdminIdentity(uid="cms-admin", email="admin@example.test", name="CMS Admin", role="super_admin")
    payload = b"\x00\x00\x00\x18ftypisomvideo"
    result = asyncio.run(media.upload_faq_video(
        UploadFile(filename="faq.mp4", file=BytesIO(payload)), session=Mock(), admin=admin,
    ))
    assert result.content_type == "video/mp4"
    assert "/cms/faq-videos/" in result.url.path
    assert (tmp_path / result.path).read_bytes() == payload

    with pytest.raises(HTTPException) as error:
        asyncio.run(media.upload_faq_video(
            UploadFile(filename="fake.mp4", file=BytesIO(b"not a video")), session=Mock(), admin=admin,
        ))
    assert error.value.status_code == 415


def test_customer_service_photo_upload_saves_to_local_storage(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    session = Mock()
    session.scalar.return_value = 0
    identity = Identity(uid="cust-1", email="cust@example.test", name="Customer", claims={"email_verified": True})

    payload = b"\xff\xd8\xff\xe0test-jpeg-bytes"
    upload = UploadFile(filename="fault.jpg", file=BytesIO(payload))
    result = asyncio.run(customer_requests.upload_service_request_photo(upload, identity=identity, session=session))
    assert result.content_type == "image/jpeg"
    assert result.path.startswith("service-requests/cust-1/")
    assert (tmp_path / result.path).read_bytes() == payload

    pdf_upload = UploadFile(filename="doc.pdf", file=BytesIO(b"%PDF-1.7\nnot-an-image"))
    with pytest.raises(HTTPException) as error:
        asyncio.run(customer_requests.upload_service_request_photo(pdf_upload, identity=identity, session=session))
    assert error.value.status_code == 415


def test_public_media_route_serves_files_and_blocks_traversal(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr(media, "get_settings", lambda: _settings(tmp_path))
    file_path = tmp_path / "cms" / "product.pdf"
    file_path.parent.mkdir()
    file_path.write_bytes(b"%PDF-1.7\nfile")

    response = media.serve_public_media("cms/product.pdf")
    assert Path(response.path) == file_path
    assert response.media_type == "application/pdf"

    with pytest.raises(HTTPException) as error:
        media.serve_public_media("../outside.pdf")
    assert error.value.status_code == 404


def test_media_upload_requires_public_https_api_url(monkeypatch, tmp_path: Path) -> None:
    settings = _settings(tmp_path)
    settings.public_api_base_url = ""
    monkeypatch.setattr(media, "get_settings", lambda: settings)
    admin = AdminIdentity(uid="cms-admin", email="admin@example.test", name="CMS Admin", role="super_admin")
    upload = UploadFile(filename="company-logo.png", file=BytesIO(b"\x89PNG\r\n\x1a\nimage-bytes"))

    with pytest.raises(HTTPException) as error:
        asyncio.run(media.upload_media(upload, session=Mock(), admin=admin))
    assert error.value.status_code == 503
