import pytest

from app.tools.migrate_legacy_media import _object_from_url, _rewrite_value, _source_origin


def test_legacy_public_media_url_maps_to_vps_path_and_url() -> None:
    source = _source_origin("https://old-storage.example.test")
    raw = "https://old-storage.example.test/storage/v1/object/public/enertech-public/cms/brochure.pdf?download=1"

    result = _object_from_url(raw, source)
    assert result == (
        "legacy/enertech-public/cms/brochure.pdf",
        "https://old-storage.example.test/storage/v1/object/public/enertech-public/cms/brochure.pdf?download=1",
    )
    rewritten, objects = _rewrite_value(
        {"documents": [raw]},
        source,
        "https://api.example.test",
    )
    assert rewritten == {
        "documents": ["https://api.example.test/api/v1/media/files/legacy/enertech-public/cms/brochure.pdf"]
    }
    assert objects == {("legacy/enertech-public/cms/brochure.pdf", result[1])}


def test_legacy_migration_leaves_external_urls_untouched() -> None:
    source = _source_origin("https://old-storage.example.test")
    raw = "https://enertechups.com/wp-content/uploads/product.jpg"

    rewritten, objects = _rewrite_value(raw, source, "https://api.example.test")
    assert rewritten == raw
    assert not objects


def test_legacy_migration_fails_closed_for_private_or_unsafe_paths() -> None:
    source = _source_origin("https://old-storage.example.test")
    with pytest.raises(ValueError, match="unsupported"):
        _object_from_url("https://old-storage.example.test/storage/v1/object/sign/private/file.pdf?token=x", source)
    with pytest.raises(ValueError, match="Unsafe"):
        _object_from_url("https://old-storage.example.test/storage/v1/object/public/bucket/a/../secret.pdf", source)
