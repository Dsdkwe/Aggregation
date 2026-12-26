#!/usr/bin/env python3
"""Phase-1 HTTP Range resume / integrity / pending-repair state machine prototype."""
from __future__ import annotations

import hashlib
import http.client
import json
import os
import re
import time
import urllib.error
import urllib.request
import zipfile
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import Optional

CONTENT_RANGE_RE = re.compile(r"^bytes\s+(\d+)-(\d+)/(\d+)$")


class DownloadError(RuntimeError):
    pass


class RangeProtocolError(DownloadError):
    pass


class HashMismatchError(DownloadError):
    pass


class SourceChangedError(DownloadError):
    pass


class UnsafeArchiveError(DownloadError):
    pass


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _atomic_write_json(path: Path, obj: dict) -> None:
    tmp = path.with_name(path.name + ".tmp")
    with tmp.open("w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def _open(url: str, headers: dict[str, str], timeout: float):
    req = urllib.request.Request(url, headers={**headers, "Accept-Encoding": "identity"})
    try:
        return urllib.request.urlopen(req, timeout=timeout)
    except urllib.error.HTTPError as exc:
        return exc  # HTTPError is a response-like object carrying .status


def _parse_content_range(header: Optional[str]) -> tuple[int, int, int]:
    if not header:
        raise RangeProtocolError("missing Content-Range header")
    m = CONTENT_RANGE_RE.match(header.strip())
    if not m:
        raise RangeProtocolError(f"malformed Content-Range: {header!r}")
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


@dataclass
class RangeSupport:
    supported: bool
    total_size: Optional[int]
    etag: Optional[str]
    last_modified: Optional[str]


def probe_range(url: str, expected_size: Optional[int] = None, timeout: float = 5.0) -> RangeSupport:
    """1-byte Range probe; closes immediately even if server ignores Range and replies 200."""
    resp = _open(url, {"Range": "bytes=0-0"}, timeout)
    try:
        status = getattr(resp, "status", None) or resp.getcode()
        etag = resp.headers.get("ETag")
        lm = resp.headers.get("Last-Modified")
        if status == 206:
            s, e, total = _parse_content_range(resp.headers.get("Content-Range"))
            if s != 0 or e != 0:
                raise RangeProtocolError(f"probe expected bytes 0-0, got {s}-{e}")
            if expected_size is not None and total != expected_size:
                raise RangeProtocolError(f"probe total {total} != expected {expected_size}")
            resp.read(2)  # consume only the single probe byte
            return RangeSupport(True, total, etag, lm)
        if status == 200:
            # Do NOT read body: verify server ignoring Range does not force us to pull a whole stream.
            length = resp.headers.get("Content-Length")
            total = int(length) if length and length.isdigit() else expected_size
            return RangeSupport(False, total, etag, lm)
        raise DownloadError(f"range probe HTTP status {status}")
    finally:
        resp.close()


class RangeDownloader:
    def __init__(self, chunk_size: int = 256, timeout: float = 3.0, backoff_base: float = 0.01, max_chunk_retries: int = 4):
        self.chunk_size = chunk_size
        self.timeout = timeout
        self.backoff_base = backoff_base
        self.max_chunk_retries = max_chunk_retries

    def _reset_part(self, part: Path, meta_path: Path) -> None:
        part.unlink(missing_ok=True)
        meta_path.unlink(missing_ok=True)

    def _write_meta(self, meta_path: Path, total: int, etag: Optional[str], lm: Optional[str], written: int) -> None:
        _atomic_write_json(meta_path, {"totalSize": total, "etag": etag, "lastModified": lm, "written": written})

    def _fetch_chunk(
        self, url: str, start: int, end_inclusive: int, total: int, expected_etag: Optional[str]
    ) -> bytes:
        last_exc: Optional[Exception] = None
        for retry in range(self.max_chunk_retries):
            resp = None
            try:
                resp = _open(url, {"Range": f"bytes={start}-{end_inclusive}"}, self.timeout)
                status = getattr(resp, "status", None) or resp.getcode()
                if status != 206:
                    raise RangeProtocolError(f"requested 206 range {start}-{end_inclusive}, got HTTP {status}")
                resp_etag = resp.headers.get("ETag")
                if expected_etag is not None and resp_etag is not None and resp_etag != expected_etag:
                    raise SourceChangedError(f"ETag changed {expected_etag} -> {resp_etag} during download")
                s, e, t = _parse_content_range(resp.headers.get("Content-Range"))
                if s != start:
                    raise RangeProtocolError(f"Content-Range start {s} != requested {start}")
                if t != total:
                    raise SourceChangedError(f"Content-Range total changed {t} != {total}")
                expected_end = min(end_inclusive, total - 1)
                if e != expected_end:
                    raise RangeProtocolError(f"Content-Range end {e} != expected {expected_end}")
                expected_len = expected_end - start + 1
                data = resp.read(expected_len + 1)
                if len(data) != expected_len:
                    raise DownloadError(f"short/long chunk body: got {len(data)}, expected {expected_len}")
                return data
            except SourceChangedError:
                raise
            except RangeProtocolError:
                raise  # never silently accept malformed ranges by retrying forever
            except (DownloadError, urllib.error.URLError, http.client.HTTPException, OSError) as exc:
                last_exc = exc
                time.sleep(self.backoff_base * (2 ** retry))
            finally:
                if resp is not None:
                    resp.close()
        raise DownloadError(f"chunk {start}-{end_inclusive} failed after retries: {last_exc}")

    def download(
        self,
        urls: list[str] | str,
        target: Path,
        expected_size: int,
        sha256: Optional[str] = None,
        sha1: Optional[str] = None,
    ) -> dict:
        if isinstance(urls, str):
            urls = [urls]
        target.parent.mkdir(parents=True, exist_ok=True)
        part = target.with_name(target.name + ".part")
        meta_path = target.with_name(target.name + ".part.json")
        errors: list[str] = []
        initial_written = self._existing_written(part, meta_path, expected_size)
        expected_etag: Optional[str] = None

        for url in urls:
            # Re-probe at the start of each reset round so ETag changes fetch fresh validators.
            for reset_round in range(4):
                try:
                    support = probe_range(url, expected_size, self.timeout)
                except (DownloadError, urllib.error.URLError, http.client.HTTPException, OSError) as exc:
                    errors.append(f"{url}: probe failed ({exc})")
                    break

                total = support.total_size if support.total_size is not None else expected_size
                if total != expected_size:
                    errors.append(f"{url}: server size {total} != expected {expected_size}")
                    break

                meta = self._read_meta(meta_path, part, total)
                meta_etag = meta.get("etag") if meta else None
                if support.etag is not None and meta_etag is not None and support.etag != meta_etag:
                    # ETag changed between runs / sources -> discard stale partial file.
                    self._reset_part(part, meta_path)
                    meta = None
                written = meta["written"] if meta else 0
                etag = support.etag if support.etag is not None else meta_etag

                try:
                    if support.supported:
                        if written > total:
                            self._reset_part(part, meta_path)
                            written = 0
                        self._write_meta(meta_path, total, etag, support.last_modified, written)
                        while written < total:
                            end_excl = min(written + self.chunk_size - 1, total - 1)
                            chunk = self._fetch_chunk(url, written, end_excl, total, etag)
                            with part.open("ab") as f:
                                f.write(chunk)
                                f.flush()
                                os.fsync(f.fileno())
                            written += len(chunk)
                            self._write_meta(meta_path, total, etag, support.last_modified, written)
                    else:
                        # Single-stream fallback: cannot safely resume mid-stream without Range -> restart cleanly.
                        self._reset_part(part, meta_path)
                        resp = _open(url, {}, self.timeout)
                        try:
                            status = getattr(resp, "status", None) or resp.getcode()
                            if status != 200:
                                raise DownloadError(f"single-stream expected HTTP 200, got {status}")
                            body = resp.read(expected_size + 1)
                            if len(body) != expected_size:
                                raise DownloadError(f"single-stream got {len(body)} bytes, expected {expected_size}")
                        finally:
                            resp.close()
                        with part.open("wb") as f:
                            f.write(body)
                            f.flush()
                            os.fsync(f.fileno())
                except SourceChangedError as exc:
                    errors.append(f"{url}: source changed mid-transfer ({exc}), discarding .part")
                    self._reset_part(part, meta_path)
                    continue  # next reset_round re-probes fresh ETag
                except (DownloadError, urllib.error.URLError, http.client.HTTPException, OSError) as exc:
                    errors.append(f"{url}: transfer error ({exc})")
                    break

                actual_sha = sha256_file(part)
                if sha256 is not None and actual_sha != sha256.lower():
                    errors.append(f"{url}: SHA-256 mismatch ({actual_sha[:12]}... != expected)")
                    self._reset_part(part, meta_path)  # bad hash must never poison next attempt
                    break
                if sha1 is not None and hashlib.sha1(part.read_bytes()).hexdigest() != sha1.lower():
                    errors.append(f"{url}: SHA-1 mismatch")
                    self._reset_part(part, meta_path)
                    break

                os.replace(part, target)
                meta_path.unlink(missing_ok=True)
                _atomic_write_json(target.with_name(target.name + ".sha256.lock"), {"sha256": actual_sha})
                return {
                    "status": "DOWNLOADED", "sha256": actual_sha, "size": expected_size,
                    "sourceUsed": url, "resumedFromBytes": initial_written,
                    "usedRange": support.supported,
                }

        raise DownloadError("all sources failed: " + "; ".join(errors))

    def _read_meta(self, meta_path: Path, part: Path, total: int) -> Optional[dict]:
        if not part.exists() or not meta_path.exists():
            return None
        try:
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            written = meta.get("written")
            actual_size = part.stat().st_size
            if meta.get("totalSize") != total or not isinstance(written, int) or written != actual_size or written > total:
                self._reset_part(part, meta_path)
                return None
            return meta
        except (ValueError, OSError):
            self._reset_part(part, meta_path)
            return None

    def _existing_written(self, part: Path, meta_path: Path, total: int) -> int:
        meta = self._read_meta(meta_path, part, total)
        return meta["written"] if meta else 0


@dataclass(frozen=True)
class FileRequirement:
    path: str
    size: int
    sha256: str
    critical: bool = True


def safe_relative_path(rel: str) -> PurePosixPath:
    norm = rel.replace("\\", "/")
    if norm.startswith("/") or re.match(r"^[A-Za-z]:", norm):
        raise UnsafeArchiveError(f"absolute path not allowed: {rel!r}")
    p = PurePosixPath(norm)
    if ".." in p.parts or any(part in ("", ".") and i == 0 for i, part in enumerate(p.parts)):
        raise UnsafeArchiveError(f"path traversal or malformed entry not allowed: {rel!r}")
    return p


def validate_inside(base_dir: Path, rel: str) -> Path:
    p = safe_relative_path(rel)
    base_real = base_dir.resolve()
    target = (base_real / Path(*p.parts)).resolve()
    if target != base_real and base_real not in target.parents:
        raise UnsafeArchiveError(f"canonical path escapes instance dir: {rel!r}")
    return target


def safe_extract_zip(zip_path: Path, dest_dir: Path) -> list[str]:
    extracted = []
    with zipfile.ZipFile(zip_path) as zf:
        infos = zf.infolist()
        for info in infos:
            safe_relative_path(info.filename)
            mode = (info.external_attr >> 16) & 0o170000
            if mode == 0o120000:
                raise UnsafeArchiveError(f"symlink entry not allowed in archive: {info.filename}")
        dest_dir.mkdir(parents=True, exist_ok=True)
        for info in infos:
            target = validate_inside(dest_dir, info.filename)
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(info, "r") as src, target.open("wb") as dst:
                dst.write(src.read())
            extracted.append(info.filename)
    return extracted


def audit_installation(files: list[FileRequirement], instance_dir: Path) -> dict:
    """Returns READY / READY_WITH_PENDING_REPAIRS / BLOCKED; never reports success on critical missing."""
    blocking = []
    pending = []
    for req in files:
        try:
            target = validate_inside(instance_dir, req.path)
        except UnsafeArchiveError as exc:
            return {
                "status": "BLOCKED", "readyToLaunch": False, "pendingCount": 0,
                "blocking": [{"path": req.path, "reason": "UNSAFE_PATH", "detail": str(exc)}],
                "pendingRepair": [], "error": "UNSAFE_ARCHIVE_PATH",
            }
        ok = False
        reason = "MISSING"
        if target.is_file():
            if target.stat().st_size != req.size:
                reason = "SIZE_MISMATCH"
            else:
                ok = sha256_file(target) == req.sha256.lower()
                reason = "OK" if ok else "SHA256_MISMATCH"
        entry = {"path": req.path, "reason": reason}
        if not ok:
            (pending if not req.critical else blocking).append(entry)
        if not req.critical and not ok:
            # Persist per-item pending repair marker; overwrite below with aggregated list too.
            pass

    status = "BLOCKED" if blocking else ("READY_WITH_PENDING_REPAIRS" if pending else "READY")
    instance_dir.mkdir(parents=True, exist_ok=True)
    registry = {
        "schemaVersion": 1,
        "status": status,
        "items": [{"path": p["path"], "status": "PENDING_REPAIR", "reason": p["reason"]} for p in pending],
    }
    _atomic_write_json(instance_dir / "pending-repair.json", registry)
    return {
        "status": status,
        "readyToLaunch": not blocking,
        "pendingCount": len(pending),
        "blocking": blocking,
        "pendingRepair": pending,
        "pendingRegistryFile": str(instance_dir / "pending-repair.json"),
    }
