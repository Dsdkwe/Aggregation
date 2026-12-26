#!/usr/bin/env python3
"""Prepare a preinstalled community native plugin as an internal native bundle.

Why not install the upstream plugin APK? Upstream NativeLibPlugin template signs
with a public keystore whose password is hardcoded ("common_plugin"). Installing or
trusting arbitrary APKs with that certificate would allow native code injection.
Instead, this tool verifies the exact commit-pinned AAR by SHA-256, extracts only
the locked arm64 .so and its BSD-2 license into our private bundle store, checks
ELF properties/dependencies with elf_inspector, and atomically switches active.json.

Stdlib + project PoC modules only. Safe for Operit's Ubuntu/Termux Python too.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "tests" / "phase1" / "elf_check"))
import elf_inspector  # noqa: E402

DEFAULT_LOCK = REPO_ROOT / "plugin-manager" / "builtin-plugins" / "dh-zstd-dhcompat.lock.json"


class PreinstallError(Exception):
    pass


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _safe_zip_member(name: str) -> str:
    if "\\" in name or name.startswith("/") or "\x00" in name:
        raise PreinstallError(f"unsafe AAR entry path: {name!r}")
    pp = PurePosixPath(name)
    if any(part in ("", ".", "..") for part in pp.parts):
        raise PreinstallError(f"unsafe AAR entry component: {name!r}")
    return name


def _download_verified(url: str, target: Path, expected_size: int, expected_sha256: str, timeout: int = 40) -> None:
    if not url.startswith("https://"):
        raise PreinstallError("pinned download URL must use HTTPS")
    tmp = target.with_name(target.name + f".part.{os.getpid()}")
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "MinecraftLauncher-phase1-preinstall/1.0"})
        with urllib.request.urlopen(req, timeout=timeout) as resp, tmp.open("wb") as out:
            status = getattr(resp, "status", resp.getcode())
            if status != 200:
                raise PreinstallError(f"HTTP {status} downloading pinned AAR (expected 200)")
            shutil.copyfileobj(resp, out, length=256 * 1024)
        actual_size = tmp.stat().st_size
        actual_sha = sha256_file(tmp)
        if actual_size != expected_size or actual_sha != expected_sha256.lower():
            raise PreinstallError(
                f"downloaded AAR mismatch: size={actual_size}/{expected_size}, sha256={actual_sha[:16]}..."
            )
        os.replace(tmp, target)
    finally:
        if tmp.exists():
            tmp.unlink()


def _write_json_atomic(path: Path, obj: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + f".tmp.{os.getpid()}")
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def prepare_bundle(
    lock_path: Path | str = DEFAULT_LOCK,
    dest_root: Path | str | None = None,
    from_aar: Path | str | None = None,
    offline: bool = True,
    cache_aar: Path | str | None = None,
) -> dict:
    lock_path = Path(lock_path)
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    if lock.get("schemaVersion") != 1 or lock.get("abi") != "arm64-v8a":
        raise PreinstallError("unsupported lock schema or ABI")

    src = lock["source"]
    payload = lock["payload"]
    dest_root = Path(dest_root) if dest_root is not None else REPO_ROOT / "build" / "preinstalled-plugins" / lock["pluginId"]
    dest_root.mkdir(parents=True, exist_ok=True)

    cache_path = Path(cache_aar) if cache_aar is not None else dest_root / "downloads" / src["aarFileName"]
    cache_path.parent.mkdir(parents=True, exist_ok=True)

    source_kind: str
    candidate: Path
    if from_aar is not None:
        candidate = Path(from_aar)
        if not candidate.is_file():
            raise PreinstallError(f"--from-aar not found: {candidate}")
        source_kind = "LOCAL_AAR_OVERRIDE"
    elif cache_path.is_file() and sha256_file(cache_path) == src["aarSha256"]:
        candidate = cache_path
        source_kind = "VERIFIED_CACHE"
    elif offline:
        raise PreinstallError("AAR not in cache and offline=True; supply from_aar or allow HTTPS fetch")
    else:
        _download_verified(src["pinnedDownloadUrl"], cache_path, src["aarSizeBytes"], src["aarSha256"])
        candidate = cache_path
        source_kind = "PINNED_HTTPS_DOWNLOAD"

    aar_sha = sha256_file(candidate)
    if aar_sha != src["aarSha256"].lower():
        raise PreinstallError(f"AAR SHA-256 mismatch: {aar_sha} != {src['aarSha256']}")

    # Extract into isolated staging inside dest_root; never touch current active on failure.
    staging = Path(tempfile.mkdtemp(prefix=".staging-", dir=str(dest_root)))
    try:
        with zipfile.ZipFile(candidate, "r") as zf:
            infos = zf.infolist()
            for info in infos:
                _safe_zip_member(info.filename)
                # Reject symlink entries in archives.
                if (info.external_attr >> 16) & 0o170000 == 0o120000:
                    raise PreinstallError(f"symlink entry rejected: {info.filename}")
            names = {i.filename for i in infos}
            so_entry = payload["aarEntry"]
            lic_entry = lock["licenseEntry"]["aarEntry"]
            if so_entry not in names or lic_entry not in names:
                raise PreinstallError(f"AAR missing required entry: so={so_entry in names}, license={lic_entry in names}")

            so_target = staging / payload["targetRelativePath"]
            so_target.parent.mkdir(parents=True, exist_ok=True)
            so_target.write_bytes(zf.read(so_entry))

            lic_target = staging / lock["licenseEntry"]["targetRelativePath"]
            lic_target.parent.mkdir(parents=True, exist_ok=True)
            lic_target.write_bytes(zf.read(lic_entry))

        so_sha = sha256_file(so_target)
        if so_sha != payload["soSha256"].lower():
            raise PreinstallError(f"extracted .so SHA-256 mismatch: {so_sha[:16]}...")
        if so_target.stat().st_size != payload["soSizeBytes"]:
            raise PreinstallError("extracted .so size mismatch")

        elf = elf_inspector.inspect_file(str(so_target), expected_abi="arm64-v8a", required_page_size=16384)
        if not elf.get("valid"):
            raise PreinstallError(f"ELF invalid: {elf.get('error')}")
        if elf.get("abi") != "arm64-v8a" or elf.get("eType") != 3:
            raise PreinstallError("payload must be AArch64 ET_DYN")
        if elf.get("pageAlignment") != payload["expectedPageAlignment"]:
            raise PreinstallError(f"ELF page alignment {elf.get('pageAlignment')} != {payload['expectedPageAlignment']}")
        forbidden = set(payload["forbiddenDtNeeded"])
        deps = set((elf.get("dependencyClasses") or {}).get("publicNdk", [])) | set(elf.get("dtNeeded", []) or [])
        # Check raw NEEDED via forbidden names by re-reading dependencyClasses across all buckets and raw strings.
        all_deps_text = json.dumps(elf.get("dependencyClasses", {}))
        for bad in forbidden:
            if bad in all_deps_text or f'"{bad}"' in all_deps_text:
                raise PreinstallError(f"forbidden DT_NEEDED found: {bad}")
        if forbidden.intersection(deps):
            raise PreinstallError(f"forbidden DT_NEEDED intersection: {sorted(forbidden.intersection(deps))}")

        so_abs = (dest_root / "packs" / lock["packVersion"] / payload["targetRelativePath"]).resolve()
        runtime_manifest = {
            "schemaVersion": 1,
            "pluginId": lock["pluginId"],
            "packVersion": lock["packVersion"],
            "preinstallPolicy": lock["preinstallPolicy"],
            "requireRoot": lock["requireRoot"],
            "sourceKind": source_kind,
            "sourceCommit": src["commit"],
            "aarSha256": aar_sha,
            "soSha256": so_sha,
            "soRelativePath": payload["targetRelativePath"],
            "soAbsolutePath": str(so_abs),
            "licenseRelativePath": lock["licenseEntry"]["targetRelativePath"],
            "licenseChoice": "BSD-2-Clause",
            "pageAlignment": elf["pageAlignment"],
            "jvmArgs": [lock["runtimeContract"]["vmArgTemplate"].format(soAbsolutePath=str(so_abs))],
            "nativeLibraryDir": str(so_abs.parent),
            "sqliteCoverageCheckedSeparately": True,
        }
        (staging / "manifest.json").write_text(json.dumps(runtime_manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

        pack_dir = dest_root / "packs" / lock["packVersion"]
        pack_dir.parent.mkdir(parents=True, exist_ok=True)
        if pack_dir.exists():
            # Replace only with verified complete staging directory via sibling swap.
            old_dir = pack_dir.with_name(pack_dir.name + f".old.{os.getpid()}")
            os.replace(pack_dir, old_dir)
            os.replace(staging, pack_dir)
            shutil.rmtree(old_dir)
        else:
            os.replace(staging, pack_dir)
        _write_json_atomic(dest_root / "active.json", runtime_manifest)
        return runtime_manifest
    finally:
        if staging.exists():
            shutil.rmtree(staging, ignore_errors=True)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--lock", default=str(DEFAULT_LOCK))
    ap.add_argument("--out", help="destination bundle store directory")
    ap.add_argument("--from-aar", help="use an existing local AAR instead of downloading (still hash-verified)")
    ap.add_argument("--offline", action="store_true", help="never access network; use --from-aar or verified cache")
    args = ap.parse_args(argv)
    try:
        res = prepare_bundle(args.lock, args.out, args.from_aar, offline=args.offline)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0
    except (PreinstallError, OSError, zipfile.BadZipFile, json.JSONDecodeError) as exc:
        print(f"PREINSTALL_ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
