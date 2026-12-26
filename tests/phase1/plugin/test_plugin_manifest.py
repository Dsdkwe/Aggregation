import base64
import hashlib
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import plugin_manifest as pm


class Ed25519PluginTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.check_openssl = subprocess.run(["openssl", "version"], capture_output=True, text=True)
        if cls.check_openssl.returncode != 0 or not cls.check_openssl.stdout.startswith("OpenSSL 3"):
            raise unittest.SkipTest("OpenSSL 3 required for Ed25519 pkeyutl")

    def setUp(self):
        self.td = tempfile.TemporaryDirectory()
        self.root = Path(self.td.name)
        self.priv, self.pub, self.pub_der = pm.generate_ed25519_keypair(self.root / "authorA")
        self.priv_b, self.pub_b, self.pub_der_b = pm.generate_ed25519_keypair(self.root / "attackerB")
        self.payload = b"FAKE_NATIVE_SO_BYTES_V1"
        self.base_manifest = {
            "schemaVersion": 1,
            "id": "dev.example.native-driver",
            "type": "DRIVER",
            "version": "1.0.0",
            "author": {"name": "Author A"},
            "license": "MIT",
            "minecraftVersions": ["1.20.1"],
            "loaders": ["fabric"],
            "dependencies": {"launcher": ">=0.1.0"},
            "gpuCompatibility": {"gpuFamilies": ["adreno"], "drivers": ["any"]},
            "abi": ["arm64-v8a"],
            "sha256": hashlib.sha256(self.payload).hexdigest(),
            "signature": {"algorithm": "Ed25519", "publicKeySha256": pm.public_key_fingerprint(self.pub_der)},
            "permissions": ["read:basic_status"],
            "entry": {"kind": "native_library", "path": "lib/libtest.so"},
        }
        self.signed = pm.sign_manifest(self.base_manifest, self.priv, self.payload)

    def tearDown(self):
        self.td.cleanup()

    def test_real_openssl_sign_and_verify(self):
        ok, why = pm.verify_manifest_signature(self.signed, self.pub_der)
        self.assertTrue(ok, why)
        self.assertEqual(pm.validate_manifest_schema(self.signed), [])

    def test_payload_tamper_detected(self):
        res = pm.evaluate_install(self.signed, self.payload + b"X", self.pub_der, pm.TrustStore(), device_abi="arm64-v8a")
        self.assertFalse(res["allowed"])
        self.assertEqual(res["status"], "DENIED_HASH")

    def test_manifest_permission_tamper_breaks_signature(self):
        forged = json.loads(json.dumps(self.signed))
        forged["permissions"] = ["native:load_library"]
        ok, _ = pm.verify_manifest_signature(forged, self.pub_der)
        self.assertFalse(ok)

    def test_other_key_signature_rejected(self):
        evil_signed = pm.sign_manifest({**self.base_manifest, "version": "1.0.1"}, self.priv_b, self.payload)
        # evil_signed carries fingerprint B; verifying with key A fails; even replacing fingerprint B with A fails signature.
        forged = json.loads(json.dumps(evil_signed))
        forged["signature"]["publicKeySha256"] = pm.public_key_fingerprint(self.pub_der)
        ok, _ = pm.verify_manifest_signature(forged, self.pub_der)
        self.assertFalse(ok)
        res = pm.evaluate_install(evil_signed, self.payload, self.pub_der, pm.TrustStore())
        self.assertEqual(res["status"], "DENIED_SIGNATURE")

    def test_github_origin_does_not_auto_trust_unknown_publisher(self):
        res = pm.evaluate_install(
            self.signed, self.payload, self.pub_der, pm.TrustStore(),
            source_origin="https://github.com/someone/releases/download/v1/plugin.zip",
        )
        self.assertFalse(res["allowed"])
        self.assertEqual(res["status"], "NEEDS_PUBLISHER_CONFIRMATION")

    def test_high_risk_permission_requires_confirmation_and_expansion_rechecked(self):
        high_manifest = {**self.base_manifest, "permissions": ["native:load_library"]}
        signed_high = pm.sign_manifest(high_manifest, self.priv, self.payload)
        ts = pm.TrustStore(builtin_keys=[pm.public_key_fingerprint(self.pub_der)])

        r1 = pm.evaluate_install(signed_high, self.payload, self.pub_der, ts)
        self.assertFalse(r1["allowed"])
        self.assertEqual(r1["status"], "NEEDS_PERMISSION_CONFIRMATION")
        self.assertIn("native:load_library", r1["requiredPermissions"])

        # User confirms once; later update ADDS another high permission javaagent_inject -> must re-confirm.
        v2_high = {**high_manifest, "version": "1.1.0", "permissions": ["native:load_library", "jvm:javaagent_inject"]}
        signed_v2 = pm.sign_manifest(v2_high, self.priv, self.payload)
        r_update = pm.evaluate_install(
            signed_v2, self.payload, self.pub_der, ts,
            granted_permissions=["native:load_library"],
            previous_granted_permissions=["native:load_library"],
        )
        self.assertEqual(r_update["status"], "NEEDS_PERMISSION_CONFIRMATION")
        self.assertEqual(r_update["requiredPermissions"], ["jvm:javaagent_inject"])

        r_ok = pm.evaluate_install(
            signed_high, self.payload, self.pub_der, ts, user_confirmed_high_risk=True
        )
        self.assertTrue(r_ok["allowed"])

    def test_banned_key_cannot_be_overridden_by_any_confirmation(self):
        ts = pm.TrustStore()
        ts.banned_keys.add(pm.public_key_fingerprint(self.pub_der).lower())
        res = pm.evaluate_install(
            self.signed, self.payload, self.pub_der, ts,
            source_origin="https://github.com/official-looking/repo",
            user_confirmed_unknown_publisher=True, user_confirmed_high_risk=True,
        )
        self.assertFalse(res["allowed"])
        self.assertEqual(res["status"], "DENIED_BANNED")

    def test_trust_list_rollback_rejected(self):
        # Trusted list signer key L signs sequence 5 banning key A.
        priv_l, pub_l, pub_der_l = pm.generate_ed25519_keypair(self.root / "listSigner")
        signer_set = {pm.public_key_fingerprint(pub_der_l)}
        ts = pm.TrustStore()

        def make_list(seq, banned):
            payload = {"sequence": seq, "bannedKeys": banned, "bannedPlugins": []}
            msg = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
            sig = pm.sign_raw_message(msg, priv_l)
            return payload, base64.b64encode(sig).decode()

        p5, s5 = make_list(5, [pm.public_key_fingerprint(self.pub_der).lower()])
        self.assertTrue(ts.apply_signed_trust_list(p5, pub_der_l, s5, signer_set))
        self.assertIn(pm.public_key_fingerprint(self.pub_der).lower(), ts.banned_keys)

        # Rollback to sequence 4 with empty banned list is rejected.
        p4, s4 = make_list(4, [])
        self.assertFalse(ts.apply_signed_trust_list(p4, pub_der_l, s4, signer_set))
        # Still rejected for BANNED after rollback attempt.
        res = pm.evaluate_install(self.signed, self.payload, self.pub_der, ts, user_confirmed_unknown_publisher=True)
        self.assertEqual(res["status"], "DENIED_BANNED")

    def test_toctou_preload_recheck_catches_replaced_so(self):
        so_bytes = b"GOOD_SO_BYTES"
        files = {"lib/arm64-v8a/libhook.so": so_bytes}
        reg = pm.PluginRegistryModel(self.root / "plugins")
        reg.install_and_activate("1.0.0", files, self.signed, self.payload, self.pub_der)
        active = reg.root / "versions" / "1.0.0"
        expected_hashes = {"lib/arm64-v8a/libhook.so": pm.sha256_hex(so_bytes)}
        ts = pm.TrustStore()

        self.assertTrue(pm.authorize_load(active, self.signed, self.pub_der, ts, expected_hashes)["allowed"])
        # Attacker swaps .so after install validation but before dlopen.
        (active / "lib/arm64-v8a/libhook.so").write_bytes(b"MALICIOUS_REPLACED_SO")
        chk = pm.authorize_load(active, self.signed, self.pub_der, ts, expected_hashes)
        self.assertFalse(chk["allowed"])
        self.assertIn("TOCTOU_FILE_MODIFIED", chk["reason"])

        # Post-install ban also blocks load immediately.
        (active / "lib/arm64-v8a/libhook.so").write_bytes(so_bytes)
        ts.banned_keys.add(pm.public_key_fingerprint(self.pub_der).lower())
        self.assertFalse(pm.authorize_load(active, self.signed, self.pub_der, ts, expected_hashes)["allowed"])

    def test_staging_install_and_crash_auto_rollback(self):
        reg = pm.PluginRegistryModel(self.root / "reg")
        v1 = pm.sign_manifest({**self.base_manifest, "version": "1.0.0"}, self.priv, self.payload)
        reg.install_and_activate("1.0.0", {"plugin.txt": b"v1"}, v1, self.payload, self.pub_der)
        self.assertEqual(reg.active_version(), "1.0.0")

        v2 = pm.sign_manifest({**self.base_manifest, "version": "2.0.0"}, self.priv, self.payload)
        reg.install_and_activate("2.0.0", {"plugin.txt": b"v2"}, v2, self.payload, self.pub_der)
        self.assertEqual(reg.active_version(), "2.0.0")
        self.assertIsNone(reg.report_crash_and_maybe_rollback(threshold=2))
        self.assertEqual(reg.active_version(), "2.0.0")
        # Second crash exceeds threshold -> rollback to previous version.
        self.assertEqual(reg.report_crash_and_maybe_rollback(threshold=2), "1.0.0")
        self.assertEqual(reg.active_version(), "1.0.0")

    def test_path_traversal_in_payload_files_rejected(self):
        reg = pm.PluginRegistryModel(self.root / "reg2")
        with self.assertRaises(pm.PluginSecurityError):
            reg.install_and_activate("1.0.0", {"../outside.txt": b"x"}, self.signed, self.payload, self.pub_der)


if __name__ == "__main__":
    unittest.main(verbosity=2)
