import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
SCRIPT = REPO_ROOT / "tools" / "operit" / "android_device_probe.sh"


class OperitProbeScriptTests(unittest.TestCase):
    def test_default_never_invokes_su_and_json_is_valid(self):
        with tempfile.TemporaryDirectory() as td:
            bindir = Path(td) / "bin"
            bindir.mkdir()
            marker = Path(td) / "su_called"
            fake_su = bindir / "su"
            fake_su.write_text(f"#!/bin/sh\ntouch {marker}\necho 'uid=0(root)'\n")
            fake_su.chmod(0o755)
            fake_getprop = bindir / "getprop"
            fake_getprop.write_text(
                "#!/bin/sh\n"
                "case \"$1\" in\n"
                "ro.build.version.sdk) echo 36 ;;\n"
                "ro.build.version.release) echo 16 ;;\n"
                "ro.product.model) echo 'V2507A \"Pro\"' ;;\n"
                "esac\n"
            )
            fake_getprop.chmod(0o755)
            out_json = Path(td) / "deep" / "report.json"
            env = dict(os.environ, PATH=f"{bindir}:{os.environ['PATH']}")
            cp = subprocess.run(["sh", "-n", str(SCRIPT)], capture_output=True, text=True)
            self.assertEqual(cp.returncode, 0, cp.stderr)
            cp = subprocess.run(["sh", str(SCRIPT), "--out", str(out_json)], capture_output=True, text=True, env=env)
            self.assertEqual(cp.returncode, 0, cp.stderr)
            self.assertFalse(marker.exists(), "su must NOT be invoked unless --probe-root is explicitly passed")
            data = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertEqual(data["androidSdk"], "36")
            self.assertEqual(data["model"], 'V2507A "Pro"')
            self.assertFalse(data["rootAvailable"])
            self.assertFalse(data["rootProbeRequested"])

    def test_explicit_probe_root_uses_su(self):
        with tempfile.TemporaryDirectory() as td:
            bindir = Path(td) / "bin"
            bindir.mkdir()
            fake_su = bindir / "su"
            fake_su.write_text("#!/bin/sh\necho 'uid=0(root) gid=0(root) groups=0(root)'\n")
            fake_su.chmod(0o755)
            out_json = Path(td) / "report.json"
            env = dict(os.environ, PATH=f"{bindir}:{os.environ['PATH']}")
            cp = subprocess.run(["sh", str(SCRIPT), "--probe-root", "--out", str(out_json)], capture_output=True, text=True, env=env)
            self.assertEqual(cp.returncode, 0, cp.stderr)
            data = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertTrue(data["rootProbeRequested"])
            self.assertTrue(data["rootAvailable"])


if __name__ == "__main__":
    unittest.main()
