#!/usr/bin/env python3
"""Apply the Android overlay (D5-A) on top of a freshly generated `android/`.

This script is the only thing that touches the CI-generated Android project.
It is intentionally fail-fast: every patch has an anchor and raises
RuntimeError when the anchor is missing, so a Flutter template change can
never silently degrade the build into "namespace still com.example".

It performs, in order:
  1. D8 guard  : the four signing env vars must be present and the keystore
                 file must exist. No secrets -> no build (never fall back to
                 the per-runner random debug keystore, that was the root cause
                 of "must uninstall before every install").
  2. gradle    : namespace / applicationId (D1), upload signingConfig wired to
                 both debug and release, androidx.core dependency.
  3. manifest  : screenOrientation="sensorLandscape" + configChanges sanity.
  4. kotlin    : drop the generated MainActivity and write the overlay one
                 (immersive navigation bar hiding, see docs/ui/ROUND2/05).

Usage:
    python3 tools/apply_android_overlay.py \
        --namespace com.dsdkwe.aggregation \
        --application-id com.dsdkwe.aggregation
"""

from __future__ import annotations

import argparse
import os
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
PROJECT_DEFAULT = HERE.parent
OVERLAY_KOTLIN = PROJECT_DEFAULT / "android_overlay" / "kotlin" / "MainActivity.kt"

SIGNING_ENV = (
    "ANDROID_KEYSTORE_PATH",
    "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_ALIAS",
    "ANDROID_KEY_PASSWORD",
)

ANDROIDX_DEP = "androidx.core:core-ktx:1.13.1"
# --- storage (docs/ui/ROUND3/02_存储架构审计与方案.md §2 / §4) -------------
# targetSdk is pinned so the MANAGE_EXTERNAL_STORAGE behaviour never changes
# silently when the Flutter SDK bumps `flutter.targetSdkVersion` on its own.
PINNED_TARGET_SDK = 35
STORAGE_PERMISSIONS = (
    '    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />\n'
    '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"\n'
    '        android:maxSdkVersion="29" />\n'
    '    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"\n'
    '        android:maxSdkVersion="29" />\n'
)


def log(msg: str) -> None:
    print(f"[overlay] {msg}", flush=True)


def require(cond: bool, msg: str) -> None:
    """Fail loudly. A silent skip here produces an APK with the wrong identity."""
    if not cond:
        raise RuntimeError(msg)


# --------------------------------------------------------------------------- #
# 1. secrets / signing environment (D8)
# --------------------------------------------------------------------------- #
def require_signing_env() -> None:
    missing = [k for k in SIGNING_ENV if not os.environ.get(k, "").strip()]
    if missing:
        raise RuntimeError(
            "missing signing secret(s): "
            + ", ".join(missing)
            + "\nD8: the CI must FAIL when the upload key is not configured "
            "instead of signing with a random debug keystore."
        )
    ks = pathlib.Path(os.environ["ANDROID_KEYSTORE_PATH"])
    require(ks.is_file(), f"ANDROID_KEYSTORE_PATH does not exist: {ks}")
    require(ks.stat().st_size > 0, f"keystore is empty: {ks}")
    log(f"signing env OK, keystore = {ks} ({ks.stat().st_size} bytes)")


# --------------------------------------------------------------------------- #
# 2. gradle
# --------------------------------------------------------------------------- #
SIGNING_BLOCK_KTS = """
    // Injected by tools/apply_android_overlay.py (D2/D8).
    // Passwords come from the environment, they are never written to a file.
    signingConfigs {
        create("upload") {
            storeFile = file(System.getenv("ANDROID_KEYSTORE_PATH"))
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
"""

SIGNING_BLOCK_GROOVY = """
    // Injected by tools/apply_android_overlay.py (D2/D8).
    // Passwords come from the environment, they are never written to a file.
    signingConfigs {
        upload {
            storeFile file(System.getenv("ANDROID_KEYSTORE_PATH"))
            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias System.getenv("ANDROID_KEY_ALIAS")
            keyPassword System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
"""

DEBUG_BLOCK_KTS = """
        // Injected by tools/apply_android_overlay.py: the debug APK is the
        // deliverable, so it must carry the same (stable) upload identity.
        debug {
            signingConfig = signingConfigs.getByName("upload")
        }
"""

DEBUG_BLOCK_GROOVY = """
        // Injected by tools/apply_android_overlay.py: the debug APK is the
        // deliverable, so it must carry the same (stable) upload identity.
        debug {
            signingConfig signingConfigs.upload
        }
"""


def _sub_once(pattern: str, repl: str, text: str, what: str) -> str:
    new, n = re.subn(pattern, repl, text, count=1)
    require(n == 1, f"gradle anchor not found exactly once: {what}")
    return new


def _insert_after(anchor_pattern: str, payload: str, text: str, what: str) -> str:
    m = re.search(anchor_pattern, text, flags=re.MULTILINE)
    require(m is not None, f"gradle anchor not found: {what}")
    return text[: m.end()] + payload + text[m.end():]


def patch_gradle(gradle: pathlib.Path, namespace: str, app_id: str) -> None:
    require(gradle.is_file(), f"gradle build file not found: {gradle}")
    kts = gradle.suffix == ".kts"
    s = gradle.read_text(encoding="utf-8")
    original = s

    # --- D1: namespace + applicationId -------------------------------------
    s = _sub_once(
        r'(namespace\s*=?\s*)"[^"]*"',
        r'\1"' + namespace + '"',
        s,
        "namespace",
    )
    s = _sub_once(
        r'(applicationId\s*=?\s*)"[^"]*"',
        r'\1"' + app_id + '"',
        s,
        "applicationId",
    )

    # --- signingConfigs + buildTypes --------------------------------------
    # NB: the template already contains the *string* signingConfigs.getByName,
    # so the guard has to look for the block itself, not for the word.
    if re.search(r"signingConfigs\s*\{", s) is None:
        s = _insert_after(
            r"^[ \t]*android[ \t]*\{[ \t]*$",
            (SIGNING_BLOCK_KTS if kts else SIGNING_BLOCK_GROOVY),
            s,
            "android {",
        )
        log("inserted signingConfigs block")

    if 'signingConfigs.getByName("upload")' not in s and "signingConfigs.upload" not in s:
        s = _insert_after(
            r"^[ \t]*buildTypes[ \t]*\{[ \t]*$",
            (DEBUG_BLOCK_KTS if kts else DEBUG_BLOCK_GROOVY),
            s,
            "buildTypes {",
        )
        log("inserted debug { signingConfig upload }")

    # The template wires release to the per-runner debug key; point it to upload.
    s = s.replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("upload")')
    s = s.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.upload")

    require(
        'signingConfigs.getByName("upload")' in s or "signingConfigs.upload" in s,
        "signingConfigs upload was not wired into any build type",
    )
    require(
        'getByName("debug")' not in s,
        "a build type still points at the random per-runner debug keystore",
    )

    # --- androidx.core (WindowInsetsControllerCompat) ----------------------
    if ANDROIDX_DEP not in s:
        dep = (
            f'implementation("{ANDROIDX_DEP}")'
            if kts
            else f"implementation '{ANDROIDX_DEP}'"
        )
        s = s.rstrip("\n") + (
            "\n\n// Injected by tools/apply_android_overlay.py: WindowCompat / "
            "WindowInsetsControllerCompat.\ndependencies {\n"
            f"    {dep}\n}}\n"
        )
        log(f"appended dependency {ANDROIDX_DEP}")

    require(
        f'namespace = "{namespace}"' in s or f"namespace '{namespace}'" in s
        or f'namespace="{namespace}"' in s,
        "namespace was not written",
    )
    require(
        f'applicationId = "{app_id}"' in s or f"applicationId '{app_id}'" in s
        or f'applicationId="{app_id}"' in s,
        "applicationId was not written",
    )
    # --- pinned targetSdk: storage permission behaviour must not drift -----
    if re.search(r"targetSdk(?:Version)?\s*=?\s*%d\b" % PINNED_TARGET_SDK, s) is None:
        s, n = re.subn(
            r"(targetSdk(?:Version)?\s*=?\s*)flutter\.targetSdkVersion",
            lambda m: m.group(1) + str(PINNED_TARGET_SDK),
            s,
        )
        require(n == 1, "targetSdk anchor (flutter.targetSdkVersion) not found")
        log(f"pinned targetSdk = {PINNED_TARGET_SDK}")
    require(
        f"targetSdk = {PINNED_TARGET_SDK}" in s
        or f"targetSdk {PINNED_TARGET_SDK}" in s
        or f"targetSdkVersion {PINNED_TARGET_SDK}" in s,
        "targetSdk was not pinned",
    )
    if s == original:
        # Fully patched already - keep the run idempotent instead of failing.
        log(f"{gradle.name} already up to date: namespace={namespace} applicationId={app_id}")
    else:
        gradle.write_text(s, encoding="utf-8")
        log(f"patched {gradle.name}: namespace={namespace} applicationId={app_id}")


# --------------------------------------------------------------------------- #
# 3. manifest
# --------------------------------------------------------------------------- #
def patch_manifest(manifest: pathlib.Path) -> None:
    require(manifest.is_file(), f"AndroidManifest.xml not found: {manifest}")
    s = manifest.read_text(encoding="utf-8")

    # The default Flutter configChanges must survive, otherwise rotating or
    # backgrounding recreates the Activity and the immersive state is lost.
    for key in ("orientation", "screenSize", "smallestScreenSize", "uiMode"):
        require(
            key in s,
            f"AndroidManifest.xml lost configChanges entry '{key}' "
            "(Flutter template changed?)",
        )

    if "android:screenOrientation" in s:
        log("screenOrientation already present")
    else:
        new, n = re.subn(
            r"<activity\b",
            '<activity android:screenOrientation="sensorLandscape"',
            s,
            count=1,
        )
        require(n == 1, "no <activity> tag found in AndroidManifest.xml")
        s = new
        manifest.write_text(s, encoding="utf-8")
        log('patched screenOrientation="sensorLandscape"')

    require(
        "android:screenOrientation" in manifest.read_text(encoding="utf-8"),
        "screenOrientation patch did not stick",
    )
    original = manifest.read_text(encoding='utf-8')
    extra = ''
    if 'android.permission.RECORD_AUDIO' not in original:
        extra += '    <uses-permission android:name="android.permission.RECORD_AUDIO" />' + chr(10)
    if 'android.hardware.microphone' not in original:
        extra += '    <uses-feature android:name="android.hardware.microphone" android:required="false" />' + chr(10)
    if extra:
        require('<application' in original, 'missing application')
        manifest.write_text(original.replace('<application', extra + '    <application', 1), encoding='utf-8')
    # --- all-files access (storage data root, see 02_存储架构 §2) -------------
    s = manifest.read_text(encoding="utf-8")
    if "MANAGE_EXTERNAL_STORAGE" in s:
        log("storage permissions already present")
    else:
        new, n = re.subn(
            r"([ \t]*)(<application\b)",
            lambda m: STORAGE_PERMISSIONS + m.group(1) + m.group(2),
            s,
            count=1,
        )
        require(n == 1, "no <application> tag found in AndroidManifest.xml")
        manifest.write_text(new, encoding="utf-8")
        log("patched storage permissions (MANAGE_EXTERNAL_STORAGE + legacy <=29)")
    require(
        "MANAGE_EXTERNAL_STORAGE" in manifest.read_text(encoding="utf-8"),
        "storage permission patch did not stick",
    )


# --------------------------------------------------------------------------- #
# 4. kotlin
# --------------------------------------------------------------------------- #
def install_main_activity(android_dir: pathlib.Path, namespace: str) -> pathlib.Path:
    require(
        OVERLAY_KOTLIN.is_file(),
        f"overlay MainActivity.kt missing: {OVERLAY_KOTLIN}",
    )
    src = OVERLAY_KOTLIN.read_text(encoding="utf-8")
    require("__NAMESPACE__" in src, "overlay MainActivity.kt has no __NAMESPACE__ placeholder")
    require(
        "applyImmersiveNav" in src,
        "overlay MainActivity.kt lost applyImmersiveNav()",
    )
    require(
        "hide(systemBars" not in src,
        "overlay MainActivity.kt must never hide systemBars() (status bar stays visible)",
    )
    require(
        "com.dsdkwe.aggregation/storage" in src,
        "overlay MainActivity.kt lost the storage MethodChannel",
    )
    require(
        "isExternalStorageManager" in src and "requestManageAllFiles" in src,
        "overlay MainActivity.kt lost the storage channel handlers",
    )

    kotlin_root = android_dir / "app" / "src" / "main" / "kotlin"
    require(kotlin_root.is_dir(), f"kotlin source root not found: {kotlin_root}")

    # Remove every generated MainActivity.kt (the template writes one under
    # com/example/...); leaving it behind would keep a second Activity class.
    removed = []
    for old in kotlin_root.rglob("MainActivity.kt"):
        old.unlink()
        removed.append(str(old.relative_to(kotlin_root)))
    require(removed, "no generated MainActivity.kt was found to replace")
    log("removed generated " + ", ".join(removed))

    # Also drop the now-empty com/example tree, otherwise stale package dirs
    # accumulate in the build.
    for d in sorted(
        [p for p in kotlin_root.rglob("*") if p.is_dir()],
        key=lambda p: len(p.parts),
        reverse=True,
    ):
        try:
            if not any(d.iterdir()):
                d.rmdir()
        except OSError:
            pass

    target_dir = kotlin_root.joinpath(*namespace.split("."))
    target_dir.mkdir(parents=True, exist_ok=True)
    target = target_dir / "MainActivity.kt"
    target.write_text(src.replace("__NAMESPACE__", namespace), encoding="utf-8")

    written = target.read_text(encoding="utf-8")
    require("__NAMESPACE__" not in written, "namespace placeholder was not replaced")
    require(
        f"package {namespace}" in written,
        "MainActivity.kt package line does not match the namespace",
    )
    return target


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--namespace", required=True, help="e.g. com.dsdkwe.aggregation")
    ap.add_argument(
        "--application-id",
        default=None,
        help="defaults to --namespace",
    )
    ap.add_argument(
        "--project-dir",
        default=str(PROJECT_DEFAULT),
        help="Flutter project root (must already contain android/)",
    )
    args = ap.parse_args(argv)

    namespace = args.namespace.strip()
    app_id = (args.application_id or namespace).strip()
    require(
        re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+", namespace)
        is not None,
        f"illegal namespace: {namespace!r}",
    )
    require(
        re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+", app_id)
        is not None,
        f"illegal applicationId: {app_id!r}",
    )

    project = pathlib.Path(args.project_dir).resolve()
    android_dir = project / "android"
    require(
        (android_dir / "app").is_dir(),
        f"{android_dir} not found - run `flutter create --platforms=android ...` first",
    )

    require_signing_env()

    gradle_kts = android_dir / "app" / "build.gradle.kts"
    gradle_groovy = android_dir / "app" / "build.gradle"
    gradle = gradle_kts if gradle_kts.is_file() else gradle_groovy
    patch_gradle(gradle, namespace, app_id)

    patch_manifest(android_dir / "app" / "src" / "main" / "AndroidManifest.xml")

    target = install_main_activity(android_dir, namespace)
    log(f"installed {target}")

    # Final self-check: the three guards the docs promise to grep for.
    manifest_text = (android_dir / "app" / "src" / "main" / "AndroidManifest.xml").read_text(
        encoding="utf-8"
    )
    require("screenOrientation" in manifest_text, "manifest self-check failed")
    require(
        "MANAGE_EXTERNAL_STORAGE" in manifest_text,
        "manifest self-check failed: MANAGE_EXTERNAL_STORAGE missing",
    )
    require(
        "com.dsdkwe.aggregation/storage" in target.read_text(encoding="utf-8"),
        "MainActivity self-check failed: storage channel missing",
    )
    require(
        "applyImmersiveNav" in target.read_text(encoding="utf-8"),
        "MainActivity self-check failed",
    )
    log("overlay applied successfully")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as exc:  # fail fast, with a readable reason
        print(f"[overlay] FAILED: {exc}", file=sys.stderr)
        sys.exit(1)