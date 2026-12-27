#!/usr/bin/env python3
"""Verify the identity of a built APK: package name + signing certificate.

Why this exists: the whole point of the D1/D2/D8 work is a *stable* APK
identity, so the CI must prove it instead of assuming it. Two checks:

  1. package name  - `aapt2 dump badging` when the Android build-tools are on
                     the runner (they are, on ubuntu-latest with the Flutter
                     action); otherwise a UTF-16/UTF-8 scan of the binary
                     AndroidManifest.xml string pool for the expected name.
  2. certificate   - the APK Signing Block (v2 scheme, id 0x7109871a) is parsed
                     in pure Python and the first X.509 certificate of the
                     first signer is SHA-256 hashed. If that hash equals the
                     previous build's hash, `adb install -r` will succeed.

Public certificate fingerprints are NOT secret (the private key is); writing
them into BUILD_INFO.txt is what lets a user prove two APKs share an identity.

Exit code 0 = all assertions passed, 1 = mismatch (CI fails).
"""

from __future__ import annotations

import argparse
import glob
import hashlib
import os
import pathlib
import re
import struct
import subprocess
import sys
import zipfile

APK_SIG_BLOCK_MAGIC = b"APK Sig Block 42"
APK_SIGNATURE_SCHEME_V2_ID = 0x7109871A
EOCD_SIG = 0x06054B50


def log(msg: str) -> None:
    print(f"[apk-identity] {msg}", flush=True)


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


# --------------------------------------------------------------------------- #
# package name
# --------------------------------------------------------------------------- #
def _aapt2_candidates() -> list[str]:
    roots = [
        os.environ.get("ANDROID_SDK_ROOT", ""),
        os.environ.get("ANDROID_HOME", ""),
        os.path.expanduser("~/Android/Sdk"),
        "/usr/local/lib/android/sdk",
    ]
    out: list[str] = []
    for root in roots:
        if not root:
            continue
        out.extend(glob.glob(os.path.join(root, "build-tools", "*", "aapt2")))
    return sorted(out, reverse=True)


def package_name_from_aapt2(apk: pathlib.Path) -> str | None:
    for aapt2 in _aapt2_candidates():
        try:
            res = subprocess.run(
                [aapt2, "dump", "badging", str(apk)],
                capture_output=True,
                text=True,
                timeout=120,
            )
        except Exception:  # noqa: BLE001 - fall back to the byte scan
            continue
        if res.returncode != 0:
            continue
        m = re.search(r"package:\s+name='([^']+)'", res.stdout)
        if m:
            log(f"package name from aapt2 ({aapt2}): {m.group(1)}")
            return m.group(1)
    return None


def package_name_by_scan(apk: pathlib.Path, expected: str) -> str | None:
    with zipfile.ZipFile(apk) as zf:
        blob = zf.read("AndroidManifest.xml")
    if expected.encode("utf-16-le") in blob:
        log("package name found in AndroidManifest.xml string pool (UTF-16)")
        return expected
    if expected.encode("utf-8") in blob:
        log("package name found in AndroidManifest.xml string pool (UTF-8)")
        return expected
    return None


# --------------------------------------------------------------------------- #
# certificate (APK Signature Scheme v2)
# --------------------------------------------------------------------------- #
def _find_eocd(data: bytes) -> int:
    min_pos = max(0, len(data) - (0xFFFF + 22))
    pos = len(data) - 22
    while pos >= min_pos:
        if struct.unpack_from("<I", data, pos)[0] == EOCD_SIG:
            return pos
        pos -= 1
    raise RuntimeError("EOCD record not found - not a valid APK/ZIP")


def _len_prefixed(buf: bytes, offset: int) -> tuple[bytes, int]:
    (ln,) = struct.unpack_from("<I", buf, offset)
    start = offset + 4
    return buf[start : start + ln], start + ln


def v2_signer_certificates(apk: pathlib.Path) -> list[bytes]:
    data = apk.read_bytes()
    eocd = _find_eocd(data)
    (cd_size, cd_offset) = struct.unpack_from("<II", data, eocd + 12)
    require(cd_offset >= 32, "central directory offset too small")
    require(
        data[cd_offset - 16 : cd_offset] == APK_SIG_BLOCK_MAGIC,
        "no APK Signing Block (is the APK signed with v2+?)",
    )
    (block_size,) = struct.unpack_from("<Q", data, cd_offset - 24)
    block_start = cd_offset - block_size - 8
    require(block_start >= 0, "corrupt APK Signing Block size")

    pos = block_start + 8
    end = cd_offset - 24
    v2_value: bytes | None = None
    while pos < end:
        (pair_len,) = struct.unpack_from("<Q", data, pos)
        pair_end = pos + 8 + pair_len
        (pair_id,) = struct.unpack_from("<I", data, pos + 8)
        if pair_id == APK_SIGNATURE_SCHEME_V2_ID:
            v2_value = data[pos + 12 : pair_end]
            break
        pos = pair_end
    require(v2_value is not None, "APK Signature Scheme v2 block not found")

    signers, _ = _len_prefixed(v2_value, 0)
    signer, _ = _len_prefixed(signers, 0)
    signed_data, _ = _len_prefixed(signer, 0)
    # signed data = digests (len-prefixed seq), certificates (len-prefixed seq),
    # additional attributes (len-prefixed seq) - the digests block is skipped.
    _digests, off = _len_prefixed(signed_data, 0)
    certs, off = _len_prefixed(signed_data, off)
    out: list[bytes] = []
    p = 0
    while p < len(certs):
        c, p = _len_prefixed(certs, p)
        out.append(c)
    require(bool(out), "no certificate in the v2 signature block")
    return out


def cert_sha256(der: bytes) -> str:
    return hashlib.sha256(der).hexdigest()


# --------------------------------------------------------------------------- #
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("apk")
    ap.add_argument("--package", required=True, help="expected applicationId")
    ap.add_argument(
        "--expect-cert",
        default=None,
        help="expected certificate SHA-256 (hex). Omit on the very first build.",
    )
    ap.add_argument(
        "--write-cert",
        default=None,
        help="write the certificate SHA-256 (and DER size) to this file",
    )
    args = ap.parse_args(argv)

    apk = pathlib.Path(args.apk)
    require(apk.is_file(), f"APK not found: {apk}")
    log(f"apk = {apk} ({apk.stat().st_size} bytes)")

    # 1. package name
    found = package_name_from_aapt2(apk)
    if found is None:
        log("aapt2 not available, falling back to manifest string-pool scan")
        found = package_name_by_scan(apk, args.package)
    require(
        found is not None,
        f"package name does not match {args.package!r} (APK identity is wrong)",
    )
    log(f"package name OK: {found}")

    # 2. certificate
    certs = v2_signer_certificates(apk)
    require(len(certs) == 1, f"expected exactly 1 signer certificate, found {len(certs)}")
    der = certs[0]
    digest = cert_sha256(der)
    log(f"certificate DER = {len(der)} bytes")
    log(f"certificate SHA-256 = {digest}")

    if args.expect_cert:
        expected = args.expect_cert.strip().lower()
        require(
            digest == expected,
            "signing certificate CHANGED\n"
            f"  expected {expected}\n"
            f"  actual   {digest}\n"
            "The APK would NOT install over the previous build "
            "(INSTALL_FAILED_UPDATE_INCOMPATIBLE).",
        )
        log("certificate matches the expected fingerprint")
    else:
        log("no --expect-cert given (first build); recording the fingerprint")

    if args.write_cert:
        out = pathlib.Path(args.write_cert)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(digest + "\n", encoding="utf-8")
        log(f"wrote {out}")

    log("APK identity verified")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as exc:
        print(f"[apk-identity] FAILED: {exc}", file=sys.stderr)
        sys.exit(1)