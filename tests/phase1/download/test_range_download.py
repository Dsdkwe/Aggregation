import hashlib
import http.server
import json
import tempfile
import threading
import unittest
import zipfile
from pathlib import Path

import range_download as rd


BODY_A = bytes((i * 7 + 3) % 251 for i in range(4096))
BODY_B = bytes((i * 13 + 11) % 251 for i in range(4096))
SHA_A = hashlib.sha256(BODY_A).hexdigest()
SHA_B = hashlib.sha256(BODY_B).hexdigest()


class Scenario:
    def __init__(self):
        self.lock = threading.Lock()
        self.requests = []
        self.aborted_chunks = 0
        self.etag_switch_after = None  # switch ETag to v2 after N GET requests
        self.get_count = 0

    def handler(self, mode):
        outer = self

        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                with outer.lock:
                    outer.requests.append((mode, self.path, self.headers.get("Range")))
                    outer.get_count += 1
                    n = outer.get_count

                if mode == "no-range":
                    # Ignores Range entirely, replies 200 full stream.
                    body = BODY_A
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.send_header("ETag", '"v1"')
                    self.end_headers()
                    try:
                        self.wfile.write(body)
                    except BrokenPipeError:
                        pass
                    return

                if mode == "wrong-status":
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(BODY_A)))
                    self.end_headers()
                    self.wfile.write(BODY_A)
                    return

                rng = self.headers.get("Range")
                if not rng:
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(BODY_A)))
                    self.end_headers()
                    self.wfile.write(BODY_A)
                    return

                # Parse bytes=a-b
                spec = rng.replace("bytes=", "", 1)
                a_s, b_s = spec.split("-", 1)
                a = int(a_s)
                b = int(b_s) if b_s else len(BODY_A) - 1
                if mode == "corrupt":
                    use_body = BODY_B
                    etag = '"bad"'.encode().decode()
                else:
                    use_body = BODY_B if (mode == "etag-change" and outer.etag_switch_after and n > outer.etag_switch_after) else BODY_A
                    etag = '"v2"' if use_body is BODY_B else '"v1"'
                total = len(use_body)
                b_eff = min(b, total - 1)

                cr_start, cr_end, cr_total = a, b_eff, total
                if mode == "wrong-offset":
                    cr_start = a + 1
                if mode == "wrong-total":
                    cr_total = total + 500

                chunk = use_body[a:b_eff + 1]
                self.send_response(206)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Range", f"bytes {cr_start}-{cr_end}/{cr_total}")
                self.send_header("Content-Length", str(len(chunk)))
                self.send_header("ETag", etag)
                self.end_headers()

                # Simulate mid-transfer connection drop after 2 successful chunks.
                if mode == "disconnect" and a >= 256 and outer.aborted_chunks < 3:
                    outer.aborted_chunks += 1
                    self.wfile.write(chunk[:40])
                    self.wfile.flush()
                    self.close_connection = True
                    return
                self.wfile.write(chunk)
                self.wfile.flush()

        return H


class RangeDownloadTests(unittest.TestCase):
    def setUp(self):
        self.scenario = Scenario()
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.dl = rd.RangeDownloader(chunk_size=256, backoff_base=0.002, max_chunk_retries=5)

    def tearDown(self):
        if hasattr(self, "server"):
            self.server.shutdown()
            self.server.server_close()
            self.thread.join(timeout=3)
        self.tmp.cleanup()

    def start_server(self):
        scenario = self.scenario
        mode_classes = {
            name: scenario.handler(name)
            for name in ("normal", "no-range", "wrong-status", "wrong-offset", "wrong-total", "etag-change", "disconnect", "corrupt")
        }

        class UnifiedHandler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                mode = self.path.split("/")[1]
                # Temporarily bind this socket handler to the mode-specific do_GET implementation.
                original_class = self.__class__
                self.__class__ = mode_classes.get(mode, mode_classes["normal"])
                try:
                    self.__class__.do_GET(self)
                finally:
                    self.__class__ = original_class

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), UnifiedHandler)
        self.thread = threading.Thread(target=lambda: self.server.serve_forever(poll_interval=0.02), daemon=True)
        self.thread.start()
        return f"http://127.0.0.1:{self.server.server_address[1]}"

    def url(self, base, mode):
        return f"{base}/{mode}/file.bin"

    def test_1byte_probe_does_not_download_full_when_200(self):
        base = self.start_server()
        target = self.root / "out.bin"
        # Server ignoring Range returns 200 for probe too; single-stream fallback downloads once and succeeds.
        res = self.dl.download(self.url(base, "no-range"), target, len(BODY_A), sha256=SHA_A)
        self.assertTrue(target.is_file())
        self.assertEqual(res["status"], "DOWNLOADED")
        self.assertFalse(res["usedRange"])
        self.assertEqual(hashlib.sha256(target.read_bytes()).hexdigest(), SHA_A)

    def test_range_download_and_resume_after_disconnect(self):
        base = self.start_server()
        target = self.root / "resumed.bin"
        res = self.dl.download(self.url(base, "disconnect"), target, len(BODY_A), sha256=SHA_A)
        self.assertEqual(res["status"], "DOWNLOADED")
        self.assertGreater(self.scenario.aborted_chunks, 0, "fault injection really aborted connections")
        self.assertGreaterEqual(res["resumedFromBytes"], 0)
        self.assertEqual(sha256_file_helper(target), SHA_A)

    def test_preexisting_part_resumed_from_offset(self):
        base = self.start_server()
        target = self.root / "pre.bin"
        part = target.with_name(target.name + ".part")
        part.write_bytes(BODY_A[:1024])
        meta = target.with_name(target.name + ".part.json")
        meta.write_text(json.dumps({"totalSize": len(BODY_A), "etag": '"v1"', "lastModified": None, "written": 1024}))
        res = self.dl.download(self.url(base, "normal"), target, len(BODY_A), sha256=SHA_A)
        self.assertEqual(res["resumedFromBytes"], 1024, self.scenario.requests)
        self.assertEqual(sha256_file_helper(target), SHA_A)
        # Verify a Range request started at 1024 rather than re-downloading 0..1024.
        self.assertTrue(any(r[2] == "bytes=1024-1279" for r in self.scenario.requests))

    def test_wrong_content_range_offset_rejected_and_target_untouched(self):
        base = self.start_server()
        target = self.root / "existing.bin"
        target.write_bytes(b"SENTINEL_OLD_GOOD_FILE")
        with self.assertRaises(rd.DownloadError):
            self.dl.download(self.url(base, "wrong-offset"), target, len(BODY_A), sha256=SHA_A)
        self.assertEqual(target.read_bytes(), b"SENTINEL_OLD_GOOD_FILE")

    def test_wrong_total_size_rejected(self):
        base = self.start_server()
        target = self.root / "t.bin"
        with self.assertRaises(rd.DownloadError):
            self.dl.download(self.url(base, "wrong-total"), target, len(BODY_A), sha256=SHA_A)
        self.assertFalse(target.exists())

    def test_etag_change_discards_partial_and_never_mixes_versions(self):
        # Serve BODY_A for first chunks, then BODY_B with ETag v2. Expected hash is BODY_B -> final file pure B.
        base = self.start_server()
        self.scenario.etag_switch_after = 3  # probe + 2 chunks served A, then switch to B
        target = self.root / "mix.bin"
        with self.assertRaises(rd.DownloadError):
            # Expected BODY_A: when source switches to B, ETag change restarts; B bytes never equal SHA_A -> fail cleanly.
            self.dl.download(self.url(base, "etag-change"), target, len(BODY_A), sha256=SHA_A)
        self.assertFalse(target.exists(), "mixed-version bytes never published to target")
        self.assertFalse(target.with_name(target.name + ".part").exists())

        # Now expected BODY_B: restart with ETag v2 must succeed cleanly.
        res = self.dl.download(self.url(base, "etag-change"), target, len(BODY_A), sha256=SHA_B)
        self.assertEqual(res["sha256"], SHA_B)
        self.assertEqual(sha256_file_helper(target), SHA_B)

    def test_corrupt_source_mirror_fails_over_and_bad_hash_rejected(self):
        base = self.start_server()
        target = self.root / "failover.bin"
        # Primary mirror serves corrupted BODY_B -> SHA-256 mismatch rejected; secondary official-like source serves correct BODY_A.
        res = self.dl.download(
            [self.url(base, "corrupt"), self.url(base, "normal")],
            target, len(BODY_A), sha256=SHA_A,
        )
        self.assertEqual(res["sourceUsed"], self.url(base, "normal"))
        self.assertEqual(sha256_file_helper(target), SHA_A)
        self.assertTrue((target.with_name(target.name + ".sha256.lock")).exists())

        # All mirrors serving wrong bytes -> never publish file.
        with self.assertRaises(rd.DownloadError):
            self.dl.download(
                [self.url(base, "corrupt"), self.url(base, "corrupt")],
                self.root / "allbad.bin", len(BODY_A), sha256=SHA_A,
            )
        self.assertFalse((self.root / "allbad.bin").exists())

    def test_hash_mismatch_does_not_overwrite_existing_file(self):
        base = self.start_server()
        target = self.root / "keep.bin"
        target.write_bytes(b"ORIGINAL")
        wrong_sha = hashlib.sha256(b"wrong expectation").hexdigest()
        with self.assertRaises(rd.DownloadError):
            self.dl.download(self.url(base, "normal"), target, len(BODY_A), sha256=wrong_sha)
        self.assertEqual(target.read_bytes(), b"ORIGINAL")

    def test_modpack_pending_repair_vs_blocked_states(self):
        inst = self.root / "instance"
        inst.mkdir()
        crit_data = b"client-jar-bytes"
        opt_data = b"shader-pack-bytes"
        (inst / "client.jar").write_bytes(crit_data)
        files = [
            rd.FileRequirement("client.jar", len(crit_data), hashlib.sha256(crit_data).hexdigest(), critical=True),
            rd.FileRequirement("shaderpacks/optional.zip", len(opt_data), hashlib.sha256(opt_data).hexdigest(), critical=False),
        ]
        r1 = rd.audit_installation(files, inst)
        self.assertEqual(r1["status"], "READY_WITH_PENDING_REPAIRS")
        self.assertTrue(r1["readyToLaunch"])
        self.assertEqual(r1["pendingCount"], 1)
        reg = json.loads((inst / "pending-repair.json").read_text())
        self.assertEqual(reg["items"][0]["status"], "PENDING_REPAIR")

        # Missing critical loader/library -> BLOCKED and not readyToLaunch.
        files2 = files + [rd.FileRequirement("libraries/forge-core.jar", 10, "0" * 64, critical=True)]
        r2 = rd.audit_installation(files2, inst)
        self.assertEqual(r2["status"], "BLOCKED")
        self.assertFalse(r2["readyToLaunch"])

        # Repair non-critical -> READY and registry empty.
        (inst / "shaderpacks").mkdir(exist_ok=True)
        (inst / "shaderpacks/optional.zip").write_bytes(opt_data)
        r3 = rd.audit_installation(files, inst)
        self.assertEqual(r3["status"], "READY")
        self.assertEqual(r3["pendingCount"], 0)

    def test_zip_slip_and_absolute_path_and_symlink_rejected(self):
        for bad_name in ("../evil.txt", "/tmp/evil.txt", "sub/../../evil.txt", "C:\\evil.txt", "a\\..\\..\\evil"):
            with self.assertRaises(rd.UnsafeArchiveError, msg=bad_name):
                rd.validate_inside(self.root / "inst", bad_name)
            self.assertEqual(rd.audit_installation(
                [rd.FileRequirement(bad_name, 1, "0" * 64, True)], self.root / "inst2"
            )["status"], "BLOCKED")

        # Craft malicious zip with ../ outside entry -> nothing extracted outside.
        zpath = self.root / "evil.zip"
        with zipfile.ZipFile(zpath, "w") as zf:
            zf.writestr("../escape.txt", "owned")
        dest = self.root / "extract"
        with self.assertRaises(rd.UnsafeArchiveError):
            rd.safe_extract_zip(zpath, dest)
        self.assertFalse((self.root / "escape.txt").exists())

        # Symlink entry in zip rejected.
        zsym = self.root / "sym.zip"
        with zipfile.ZipFile(zsym, "w") as zf:
            info = zipfile.ZipInfo("link.sh")
            info.external_attr = (0o120777 << 16)
            zf.writestr(info, "/etc/passwd")
        with self.assertRaises(rd.UnsafeArchiveError):
            rd.safe_extract_zip(zsym, self.root / "extract2")


def sha256_file_helper(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


if __name__ == "__main__":
    unittest.main(verbosity=2)
