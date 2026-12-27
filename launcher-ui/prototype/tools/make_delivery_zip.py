#!/usr/bin/env python3
"""Assemble the ROUND2 delivery ZIP and hard-assert that it leaks nothing.

Contents (see docs/ui/ROUND2/03_包名与签名方案.md §6):

    Aggregation-UI-Prototype-v2.zip
      app-debug.apk
      SHA256SUMS.txt
      README.md
      CHANGELOG.md
      TEST_REPORT_TEMPLATE.md
      BUILD_INFO.txt

Hard assertions (any hit = exit 1, CI stops before uploading):

  * every file above must exist and be non-empty
  * BUILD_INFO.txt must name the expected package id and a 64-hex cert digest
  * no forbidden pattern may appear in any *text* member
    (jks / keystore / key.properties / AWS / SAS / sig= / token / Bearer /
     BEGIN PRIVATE KEY).  `jks`, `keystore`, `key.properties` and
    `BEGIN PRIVATE KEY` are matched case-insensitively; the short ones
    (`AWS`, `SAS`, `sig=`, `token`, `Bearer`) case-sensitively, otherwise
    legitimate Dart identifiers such as `GlassTokens` would false-positive.
  * no forbidden *entry name* inside the APK and no signing material file
  * the values of the signing environment variables (and the base64 bundle)
    must not appear anywhere in the archive
"""

from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import re
import sys
import zipfile

FORBIDDEN_TEXT = [
    (re.compile(r"jks", re.I), "jks"),
    (re.compile(r"keystore", re.I), "keystore"),
    (re.compile(r"key\.properties", re.I), "key.properties"),
    (re.compile(r"BEGIN PRIVATE KEY", re.I), "BEGIN PRIVATE KEY"),
    (re.compile(r"AWS"), "AWS"),
    (re.compile(r"SAS"), "SAS"),
    (re.compile(r"sig="), "sig="),
    (re.compile(r"token"), "token"),
    (re.compile(r"Bearer"), "Bearer"),
]

FORBIDDEN_NAMES = re.compile(r"(\.jks$|\.keystore$|key\.properties$|\.p12$|\.pfx$)", re.I)

SECRET_ENV = (
    "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_PASSWORD",
    "ANDROID_KEYSTORE_BASE64",
)

TEXT_MEMBERS = ("README.md", "CHANGELOG.md", "TEST_REPORT_TEMPLATE.md", "BUILD_INFO.txt")


def log(msg: str) -> None:
    print(f"[delivery] {msg}", flush=True)


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


def sha256_of(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def scan_text(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8", errors="replace")
    for rx, name in FORBIDDEN_TEXT:
        m = rx.search(text)
        require(
            m is None,
            f"forbidden pattern {name!r} found in {path.name} "
            f"(offset {m.start() if m else -1}) - refusing to package",
        )
    for key in SECRET_ENV:
        value = os.environ.get(key, "").strip()
        if len(value) >= 6:
            require(
                value not in text,
                f"the value of {key} appears in {path.name} - refusing to package",
            )


def scan_apk(apk: pathlib.Path) -> None:
    with zipfile.ZipFile(apk) as zf:
        for name in zf.namelist():
            require(
                FORBIDDEN_NAMES.search(name) is None,
                f"signing material found inside the APK: {name}",
            )
    for key in SECRET_ENV:
        value = os.environ.get(key, "").strip()
        if len(value) >= 16:
            blob = apk.read_bytes()
            require(
                value.encode("utf-8") not in blob,
                f"the value of {key} is embedded in the APK - refusing to package",
            )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--apk", required=True)
    ap.add_argument("--build-info", required=True)
    ap.add_argument("--readme", required=True)
    ap.add_argument("--changelog", required=True)
    ap.add_argument("--template", required=True)
    ap.add_argument("--out", required=True, help="output .zip path")
    ap.add_argument("--package", default="com.dsdkwe.aggregation")
    args = ap.parse_args(argv)

    src_apk = pathlib.Path(args.apk)
    sources = {
        "app-debug.apk": src_apk,
        "BUILD_INFO.txt": pathlib.Path(args.build_info),
        "README.md": pathlib.Path(args.readme),
        "CHANGELOG.md": pathlib.Path(args.changelog),
        "TEST_REPORT_TEMPLATE.md": pathlib.Path(args.template),
    }
    for name, path in sources.items():
        require(path.is_file(), f"missing delivery input {name}: {path}")
        require(path.stat().st_size > 0, f"delivery input is empty: {path}")

    info = sources["BUILD_INFO.txt"].read_text(encoding="utf-8")
    require(
        args.package in info,
        f"BUILD_INFO.txt does not mention the package id {args.package!r}",
    )
    m = re.search(r"cert_sha256\s*[=:]\s*([0-9a-fA-F]{64})", info)
    require(
        m is not None,
        "BUILD_INFO.txt has no cert_sha256=<64 hex> line "
        "(run tools/verify_apk_identity.py --write-cert first)",
    )
    log(f"cert_sha256 = {m.group(1).lower()}")

    for name in TEXT_MEMBERS:
        scan_text(sources[name])
    scan_apk(src_apk)
    log("leak scan passed (text members + APK entry names + secret env values)")

    out = pathlib.Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for name, path in sources.items():
            zf.write(path, arcname=name)

    sums: list[str] = []
    for name, path in sources.items():
        digest = sha256_of(path)
        sums.append(f"{digest}  {name}")
        log(f"{digest}  {name}")
    sums_text = "\n".join(sums) + "\n"

    with zipfile.ZipFile(out, "a", zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        zf.writestr("SHA256SUMS.txt", sums_text)

    with zipfile.ZipFile(out) as zf:
        names = sorted(zf.namelist())
    expected = sorted(list(sources) + ["SHA256SUMS.txt"])
    require(names == expected, f"zip members mismatch: {names}")
    log(f"wrote {out} ({out.stat().st_size} bytes), members = {', '.join(names)}")
    log("delivery zip OK")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as exc:
        print(f"[delivery] FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
