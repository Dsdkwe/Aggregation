import hashlib
import json
import os
import shutil
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

TEST_DIR = Path(__file__).resolve().parent
REPO_ROOT = TEST_DIR.parents[2]
sys.path.insert(0, str(REPO_ROOT / "tools" / "native-compat"))
sys.path.insert(0, str(REPO_ROOT / "tests" / "phase1" / "elf_check"))

import prepare_preinstalled_bundle as ppb  # noqa: E402
from test_elf_inspector import build_elf64  # noqa: E402

REAL_AAR = Path(
    os.environ.get(
        "DH_COMPAT_AAR",
        "/root/.codebuddy/artifact/2f8a7d30-9c21-4f0b-1da7-30f3e0779000/nlp-dh/app/libs/zstd-jni-release.aar",
    )
)
LOCK_PATH = REPO_ROOT / "plugin-manager" / "builtin-plugins" / "dh-zstd-dhcompat.lock.json"


def make_fixture(lock_overrides=None):
    so = build_elf64(machine=0xB7, align=0x4000, needed=("libm.so", "libdl.so", "libc.so"))
    lic = b"BSD 2-Clause fixture license text\n"
    aar_sha = None
    tmpdir = Path(tempfile.mkdtemp())
    aar = tmpdir / "fixture.aar"
    with zipfile.ZipFile(aar, "w") as zf:
        zf.writestr("jni/arm64-v8a/test.so", so)
        zf.writestr("assets/licenses/zstd-jni-bsd2-license.txt", lic)
    aar_sha = hashlib.sha256(aar.read_bytes()).hexdigest()

    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    lock["source"]["aarSha256"] = aar_sha
    lock["source"]["aarSizeBytes"] = aar.stat().st_size
    lock["payload"]["soSha256"] = hashlib.sha256(so).hexdigest()
    lock["payload"]["soSizeBytes"] = len(so)
    lock["payload"]["aarEntry"] = "jni/arm64-v8a/test.so"
    lock["payload"]["targetRelativePath"] = "lib/arm64-v8a/test.so"
    if lock_overrides:
        lock.update(lock_overrides)
    lock_file = tmpdir / "lock.json"
    lock_file.write_text(json.dumps(lock), encoding="utf-8")
    return tmpdir, aar, lock_file, lock


class PreinstallBundleTests(unittest.TestCase):
    def test_fixture_bundle_prepares_active_and_vm_arg(self):
        tmp, aar, lock_file, lock = make_fixture()
        try:
            out = tmp / "store"
            res = ppb.prepare_bundle(lock_file, out, from_aar=aar, offline=True)
            self.assertTrue(Path(res["soAbsolutePath"]).is_file())
            active = json.loads((out / "active.json").read_text(encoding="utf-8"))
            self.assertEqual(active["soSha256"], lock["payload"]["soSha256"])
            self.assertEqual(res["jvmArgs"], [f"-DZstdNativePath={res['soAbsolutePath']}"])
            self.assertTrue(Path(res["soAbsolutePath"]).parents[2].joinpath("licenses/zstd-jni-bsd2-license.txt").is_file())
            self.assertFalse(res["requireRoot"])
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_bad_aar_hash_rejected_without_touching_previous_good_active(self):
        tmp, aar, lock_file, _ = make_fixture()
        try:
            out = tmp / "store"
            good = ppb.prepare_bundle(lock_file, out, from_aar=aar, offline=True)
            bad_aar = tmp / "bad.aar"
            bad_aar.write_bytes(aar.read_bytes() + b"corrupted")
            lock = json.loads(lock_file.read_text(encoding="utf-8"))
            # Point lock at corrupted sha of a different payload -> rejected on AAR hash before any swap.
            lock["source"]["aarSha256"] = "0" * 64
            bad_lock = tmp / "bad-lock.json"
            bad_lock.write_text(json.dumps(lock), encoding="utf-8")
            with self.assertRaises(ppb.PreinstallError):
                ppb.prepare_bundle(bad_lock, out, from_aar=bad_aar, offline=True)
            active_after = json.loads((out / "active.json").read_text(encoding="utf-8"))
            self.assertEqual(active_after["soSha256"], good["soSha256"])
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_zip_slip_entry_rejected_even_if_unrelated(self):
        tmp, aar, lock_file, lock = make_fixture()
        try:
            evil_aar = tmp / "evil.aar"
            with zipfile.ZipFile(aar) as zin, zipfile.ZipFile(evil_aar, "w") as zout:
                for item in zin.infolist():
                    zout.writestr(item, zin.read(item))
                zout.writestr("../escape.so", b"evil")
            lock["source"]["aarSha256"] = hashlib.sha256(evil_aar.read_bytes()).hexdigest()
            lock_file.write_text(json.dumps(lock), encoding="utf-8")
            with self.assertRaises(ppb.PreinstallError):
                ppb.prepare_bundle(lock_file, tmp / "out", from_aar=evil_aar, offline=True)
            self.assertFalse((tmp / "escape.so").exists())
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_forbidden_libpthread_dependency_rejected(self):
        tmp = Path(tempfile.mkdtemp())
        try:
            bad_so = build_elf64(machine=0xB7, align=0x4000, needed=("libc.so", "libpthread.so.0"))
            aar = tmp / "glibc.aar"
            with zipfile.ZipFile(aar, "w") as zf:
                zf.writestr("jni/arm64-v8a/test.so", bad_so)
                zf.writestr("assets/licenses/zstd-jni-bsd2-license.txt", b"license")
            lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
            lock["source"]["aarSha256"] = hashlib.sha256(aar.read_bytes()).hexdigest()
            lock["payload"]["soSha256"] = hashlib.sha256(bad_so).hexdigest()
            lock["payload"]["soSizeBytes"] = len(bad_so)
            lock["payload"]["aarEntry"] = "jni/arm64-v8a/test.so"
            lock["payload"]["targetRelativePath"] = "lib/arm64-v8a/test.so"
            lock_file = tmp / "lock.json"
            lock_file.write_text(json.dumps(lock), encoding="utf-8")
            with self.assertRaises(ppb.PreinstallError):
                ppb.prepare_bundle(lock_file, tmp / "out", from_aar=aar, offline=True)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_4kb_only_elf_rejected_for_16kb_alignment_policy(self):
        tmp = Path(tempfile.mkdtemp())
        try:
            so = build_elf64(machine=0xB7, align=0x1000, congruence_delta=0x1000, needed=("libc.so",))
            aar = tmp / "4k.aar"
            with zipfile.ZipFile(aar, "w") as zf:
                zf.writestr("jni/arm64-v8a/test.so", so)
                zf.writestr("assets/licenses/zstd-jni-bsd2-license.txt", b"license")
            lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
            lock["source"]["aarSha256"] = hashlib.sha256(aar.read_bytes()).hexdigest()
            lock["payload"]["soSha256"] = hashlib.sha256(so).hexdigest()
            lock["payload"]["soSizeBytes"] = len(so)
            lock["payload"]["aarEntry"] = "jni/arm64-v8a/test.so"
            lock["payload"]["targetRelativePath"] = "lib/arm64-v8a/test.so"
            lock_file = tmp / "lock.json"
            lock_file.write_text(json.dumps(lock), encoding="utf-8")
            with self.assertRaises(ppb.PreinstallError):
                ppb.prepare_bundle(lock_file, tmp / "out", from_aar=aar, offline=True)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_offline_without_cache_fails_cleanly(self):
        tmp, aar, lock_file, _ = make_fixture()
        try:
            with self.assertRaises(ppb.PreinstallError):
                ppb.prepare_bundle(lock_file, tmp / "empty-store", offline=True)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_real_community_aar_and_immutable_url_prepare(self):
        if not REAL_AAR.is_file():
            self.skipTest(f"optional real community AAR not present at {REAL_AAR}")
        with tempfile.TemporaryDirectory() as td:
            res = ppb.prepare_bundle(LOCK_PATH, Path(td) / "store", from_aar=REAL_AAR, offline=True)
            self.assertEqual(res["soSha256"], "142005e9b26e0797eb7d3ab64503803522939726d5c964cc1f77fc7665e3c79f")
            self.assertEqual(res["pageAlignment"], "16KB_COMPATIBLE")
            self.assertEqual(res["aarSha256"], "b08dab9ddfc522bad765bf99266ccd2e1b4c9492599af78c795c316a11b7051d")


if __name__ == "__main__":
    unittest.main()
