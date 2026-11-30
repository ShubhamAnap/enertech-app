"""One-time copy of existing public media into the VPS media volume.

Run from the API container after deploying local file storage:
  python -m app.tools.migrate_legacy_media --legacy-base-url https://old-storage.example.test
  python -m app.tools.migrate_legacy_media --legacy-base-url https://old-storage.example.test --execute
  python -m app.tools.migrate_legacy_media --legacy-base-url https://old-storage.example.test --verify

The first command is a dry run. Supply the former project's HTTPS origin;
the script downloads only public objects referenced by this database.
"""

from __future__ import annotations

import argparse
import logging
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path, PurePosixPath
from tempfile import NamedTemporaryFile
from typing import Any

from sqlalchemy import JSON, String, and_, select

from app.core.config import get_settings
from app.db.base import Base
from app.db.session import engine
from app import models  # noqa: F401 - register every application table in Base.metadata

LOGGER = logging.getLogger("media_migration")
URL_PATTERN = re.compile(r"https?://[^\s\"'<>]+", re.IGNORECASE)
PUBLIC_OBJECT_PREFIX = "/storage/v1/object/public/"
CHUNK_BYTES = 1024 * 1024
MAX_OBJECT_BYTES = 1024 * 1024 * 1024


def _source_origin(raw: str) -> tuple[str, str]:
    parsed = urllib.parse.urlsplit(raw.strip().rstrip("/"))
    if (
        parsed.scheme != "https"
        or not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.path not in ("", "/")
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("Legacy source must be an HTTPS project URL, without credentials or a path")
    return parsed.scheme.lower(), parsed.netloc.lower()


def _object_from_url(raw: str, source: tuple[str, str]) -> tuple[str, str] | None:
    parsed = urllib.parse.urlsplit(raw)
    if (parsed.scheme.lower(), parsed.netloc.lower()) != source:
        return None
    if not parsed.path.startswith(PUBLIC_OBJECT_PREFIX):
        raise ValueError(f"Found an unsupported private/non-public media URL: {raw[:180]}")
    key = urllib.parse.unquote(parsed.path[len(PUBLIC_OBJECT_PREFIX):])
    pieces = PurePosixPath(key).parts
    if (
        len(pieces) < 2
        or any(piece in ("", ".", "..") for piece in pieces)
        or any("\\" in piece or "\x00" in piece for piece in pieces)
    ):
        raise ValueError(f"Unsafe or incomplete object path in URL: {raw[:180]}")
    bucket, object_path = pieces[0], "/".join(pieces[1:])
    target = f"legacy/{bucket}/{object_path}"
    return target, urllib.parse.urlunsplit((parsed.scheme, parsed.netloc, parsed.path, parsed.query, ""))


def _rewrite_value(value: Any, source: tuple[str, str], public_base: str) -> tuple[Any, set[tuple[str, str]]]:
    objects: set[tuple[str, str]] = set()
    if isinstance(value, str):
        def replace(match: re.Match[str]) -> str:
            raw_url = match.group(0).rstrip(".,;:!?)]")
            punctuation = match.group(0)[len(raw_url):]
            found = _object_from_url(raw_url, source)
            if found is None:
                return match.group(0)
            target_path, download_url = found
            objects.add((target_path, download_url))
            new_url = f"{public_base}/api/v1/media/files/{urllib.parse.quote(target_path, safe='/')}"
            return new_url + punctuation

        return URL_PATTERN.sub(replace, value), objects
    if isinstance(value, list):
        rewritten = []
        for item in value:
            new_item, item_objects = _rewrite_value(item, source, public_base)
            rewritten.append(new_item)
            objects.update(item_objects)
        return rewritten, objects
    if isinstance(value, dict):
        rewritten_dict = {}
        for key, item in value.items():
            new_item, item_objects = _rewrite_value(item, source, public_base)
            rewritten_dict[key] = new_item
            objects.update(item_objects)
        return rewritten_dict, objects
    return value, objects


def _scan(connection, source: tuple[str, str], public_base: str):
    changes: list[tuple[Any, dict[str, Any], dict[str, Any]]] = []
    objects: dict[str, str] = {}
    reference_count = 0
    for table in Base.metadata.sorted_tables:
        candidate_columns = [
            column for column in table.columns
            if isinstance(column.type, (String, JSON))
        ]
        if not candidate_columns or not table.primary_key.columns:
            continue
        statement = select(table)
        for row in connection.execute(statement).mappings():
            primary_key = {column.name: row[column.name] for column in table.primary_key.columns}
            updated: dict[str, Any] = {}
            for column in candidate_columns:
                value = row[column.name]
                rewritten, found_objects = _rewrite_value(value, source, public_base)
                if rewritten != value:
                    updated[column.name] = rewritten
                    reference_count += len(found_objects)
                    for target_path, download_url in found_objects:
                        previous = objects.setdefault(target_path, download_url)
                        if previous != download_url:
                            raise ValueError(f"Multiple source URLs map to the same local path: {target_path}")
            if updated:
                changes.append((table, primary_key, updated))
    return changes, objects, reference_count


def _local_migration_paths(connection, public_base: str) -> set[str]:
    expected = urllib.parse.urlsplit(f"{public_base.rstrip('/')}/api/v1/media/files/")
    paths: set[str] = set()

    def collect(value: Any) -> None:
        if isinstance(value, str):
            for match in URL_PATTERN.finditer(value):
                parsed = urllib.parse.urlsplit(match.group(0).rstrip(".,;:!?)]"))
                if (parsed.scheme.lower(), parsed.netloc.lower()) != (expected.scheme.lower(), expected.netloc.lower()):
                    continue
                prefix = "/api/v1/media/files/legacy/"
                if parsed.path.startswith(prefix):
                    paths.add(urllib.parse.unquote(parsed.path[len("/api/v1/media/files/"):]))
        elif isinstance(value, list):
            for item in value:
                collect(item)
        elif isinstance(value, dict):
            for item in value.values():
                collect(item)

    for table in Base.metadata.sorted_tables:
        columns = [column for column in table.columns if isinstance(column.type, (String, JSON))]
        if not columns:
            continue
        for row in connection.execute(select(*columns)).mappings():
            for column in columns:
                collect(row[column.name])
    return paths


def _download_object(url: str, target: Path, root: Path) -> int:
    destination = (root / PurePosixPath(target.as_posix())).resolve()
    destination.relative_to(root)
    if destination.exists():
        if not destination.is_file() or destination.stat().st_size == 0:
            raise OSError(f"Existing destination is not a valid file: {target}")
        return destination.stat().st_size
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination = (root / PurePosixPath(target.as_posix())).resolve()
    destination.relative_to(root)
    request = urllib.request.Request(url, headers={"User-Agent": "EnerTechMediaMigration/1.0"})
    opener = urllib.request.build_opener(_NoRedirectHandler())
    temp_path: Path | None = None
    total = 0
    try:
        with opener.open(request, timeout=120) as response:
            if response.status != 200:
                raise OSError(f"Source returned HTTP {response.status}: {url}")
            with NamedTemporaryFile(mode="wb", dir=destination.parent, prefix=".migrate-", delete=False) as temporary:
                temp_path = Path(temporary.name)
                while chunk := response.read(CHUNK_BYTES):
                    total += len(chunk)
                    if total > MAX_OBJECT_BYTES:
                        raise OSError(f"Media object exceeds 1 GiB safety limit: {url}")
                    temporary.write(chunk)
        if total == 0:
            raise OSError(f"Source returned an empty media object: {url}")
        os.replace(temp_path, destination)
        return total
    except Exception:
        if temp_path is not None:
            temp_path.unlink(missing_ok=True)
        raise


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def run(args: argparse.Namespace) -> int:
    settings = get_settings()
    if engine is None:
        raise RuntimeError("DATABASE_URL is not configured in the API container")
    if not settings.public_api_base_url.startswith("https://"):
        raise RuntimeError("PUBLIC_API_BASE_URL must be configured as the public HTTPS API domain")
    source = _source_origin(args.legacy_base_url)
    root = Path(settings.media_storage_path).expanduser().resolve()
    root.mkdir(parents=True, exist_ok=True)

    with engine.connect() as connection:
        changes, objects, reference_count = _scan(
            connection, source, settings.public_api_base_url.rstrip("/")
        )

    print(f"Database rows containing legacy media links: {len(changes)}")
    print(f"Unique public files to copy: {len(objects)}")
    print(f"References to rewrite: {reference_count}")
    print(f"VPS storage directory: {root}")
    for path in sorted(objects)[:20]:
        print(f"  {path}")
    if len(objects) > 20:
        print(f"  ... and {len(objects) - 20} more")

    if args.verify:
        if objects:
            print("Verification failed: legacy media links remain.")
            return 2
        with engine.connect() as connection:
            paths = _local_migration_paths(connection, settings.public_api_base_url.rstrip("/"))
        missing = []
        for path in sorted(paths):
            try:
                relative = PurePosixPath(path)
                if relative.is_absolute() or any(part in ("", ".", "..") for part in relative.parts):
                    raise ValueError("unsafe path")
                local_file = (root / Path(*relative.parts)).resolve(strict=True)
                local_file.relative_to(root)
                if not local_file.is_file() or local_file.stat().st_size == 0:
                    raise ValueError("not a valid file")
            except (OSError, ValueError):
                missing.append(path)
        if missing:
            print(f"Verification failed: {len(missing)} migrated media files are missing or invalid.")
            for path in missing[:20]:
                print(f"  {path}")
            return 2
        print(f"Verification passed: no old source links remain; all {len(paths)} migrated files exist on the VPS.")
        return 0
    if not args.execute:
        print("Dry run only; no files or database values were changed. Add --execute to migrate.")
        return 0

    total_bytes = 0
    for index, (path, url) in enumerate(sorted(objects.items()), start=1):
        total_bytes += _download_object(url, Path(path), root)
        print(f"Copied {index}/{len(objects)}: {path}")
    print(f"Copied or reused {len(objects)} files ({total_bytes} bytes).")

    with engine.begin() as connection:
        for table, primary_key, values in changes:
            where = and_(*(table.c[key] == value for key, value in primary_key.items()))
            connection.execute(table.update().where(where).values(**values))
    print(f"Updated {len(changes)} database rows. Run this command again with --verify before removing the old project.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy-base-url", required=True, help="Former storage project's HTTPS origin")
    parser.add_argument("--execute", action="store_true", help="Download the files and update database URLs; default is a dry run")
    parser.add_argument("--verify", action="store_true", help="Only check whether matching links remain in application tables")
    args = parser.parse_args()
    if args.execute and args.verify:
        parser.error("Choose either --execute or --verify")
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    try:
        return run(args)
    except (OSError, ValueError, urllib.error.URLError) as error:
        LOGGER.error("Migration stopped safely: %s", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
