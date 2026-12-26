import os
import shutil
import subprocess
import unittest

import jvm_gc_probe as probe


class FakeCompleted:
    def __init__(self, returncode=0, stdout="", stderr=""):
        self.returncode = returncode
        self.stdout = stdout
        self.stderr = stderr


class JvmGcProbeMockTests(unittest.TestCase):
    def test_false_positive_wrong_gc_log_rejected(self):
        def fake_run(cmd, **kw):
            # Claims exit 0, but prints G1 marker when ZGC requested.
            return FakeCompleted(0, "Using G1\n", "")

        res = probe.probe_collector("/fake/java", "ZGC", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])

    def test_exit_nonzero_even_with_marker_rejected(self):
        def fake_run(cmd, **kw):
            return FakeCompleted(1, "Using The Z Garbage Collector", "fatal after init")

        res = probe.probe_collector("/fake/java", "ZGC", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])

    def test_fatal_marker_with_zero_exit_rejected(self):
        def fake_run(cmd, **kw):
            return FakeCompleted(0, "Unrecognized VM option 'UseZGC'\nUsing The Z Garbage Collector", "")

        res = probe.probe_collector("/fake/java", "ZGC", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])

    def test_timeout_rejected(self):
        def fake_run(cmd, **kw):
            if "-version" in cmd and "-Xlog:gc:stdout" in cmd:
                raise subprocess.TimeoutExpired(cmd, kw.get("timeout", 15))
            return FakeCompleted(0, 'openjdk version "21.0.1"', "")

        res = probe.probe_collector("/fake/java", "ZGC", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])
        self.assertEqual(res["reason"], "TIMEOUT")

    def test_missing_binary_rejected(self):
        def fake_run(cmd, **kw):
            raise FileNotFoundError("no such binary")

        res = probe.probe_collector("/nonexistent/java", "G1", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])
        self.assertEqual(res["reason"], "EXEC_ERROR")

    def test_flags_passed_as_separate_arguments(self):
        seen = []

        def fake_run(cmd, **kw):
            seen.append(list(cmd))
            self.assertIsInstance(cmd, list)
            # No single arg may contain two -XX flags merged (zsh non-splitting regression guard).
            for a in cmd:
                self.assertNotRegex(a, r"-XX:\+UseZGC\s+-XX:")
            if "-Xlog:gc:stdout" in cmd:
                return FakeCompleted(0, "Using The Z Garbage Collector", "")
            return FakeCompleted(0, "bool ZGenerational = true", "")

        res = probe.probe_collector("/fake/java", "ZGC_GENERATIONAL", run_fn=fake_run, java_major=21)
        self.assertTrue(res["supported"])
        self.assertIn(["-XX:+UseZGC", "-XX:+ZGenerational"], [s[1:3] for s in seen])

    def test_generational_flag_false_rejected(self):
        def fake_run(cmd, **kw):
            if "-XX:+PrintFlagsFinal" in cmd:
                return FakeCompleted(0, "bool ZGenerational = false", "")
            return FakeCompleted(0, "Using The Z Garbage Collector", "")

        res = probe.probe_collector("/fake/java", "ZGC_GENERATIONAL", run_fn=fake_run, java_major=21)
        self.assertFalse(res["supported"])
        self.assertEqual(res["reason"], "NOT_GENERATIONAL")

    def test_jdk25_style_zgenerational_option_removed_generational_default_pass(self):
        def fake_run(cmd, **kw):
            if "-XX:+ZGenerational" in cmd or "-XX:-ZGenerational" in cmd:
                return FakeCompleted(1, "", "Unrecognized VM option 'ZGenerational'")
            if "-XX:+PrintFlagsFinal" in cmd:
                return FakeCompleted(0, "bool UseZGC = true", "")
            return FakeCompleted(0, "Using The Z Garbage Collector", "")

        res = probe.probe_collector("/fake/java25", "ZGC_GENERATIONAL", run_fn=fake_run, java_major=25)
        self.assertTrue(res["supported"])
        self.assertEqual(res["flags"], ["-XX:+UseZGC"])


class RealJvmOnSandboxTests(unittest.TestCase):
    """Real JDK binary tests on this sandbox machine (no mocks)."""

    @classmethod
    def setUpClass(cls):
        cls.java = os.environ.get("PROBE_JAVA_BIN") or shutil.which("java")
        if not cls.java:
            raise unittest.SkipTest("no java binary on PATH")
        cls.major = probe.detect_java_major(cls.java)
        cls.assertIsNotNone(cls, cls.major)

    def test_g1_supported(self):
        res = probe.probe_collector(self.java, "G1")
        self.assertTrue(res["supported"], res)

    def test_parallel_supported(self):
        res = probe.probe_collector(self.java, "PARALLEL")
        self.assertTrue(res["supported"], res)

    def test_zgc_supported_on_jdk20(self):
        if self.major is None or self.major < 15:
            self.skipTest("ZGC needs JDK 15+")
        res = probe.probe_collector(self.java, "ZGC")
        self.assertTrue(res["supported"], res)

    def test_generational_zgc_rejected_on_jdk20(self):
        if self.major != 20:
            self.skipTest(f"sandbox JDK is {self.major}, expected 20 for negative regression")
        res = probe.probe_collector(self.java, "ZGC_GENERATIONAL")
        self.assertFalse(res["supported"])
        # Verify the sandbox really rejected -XX:+ZGenerational, not our harness mistake.
        raw = subprocess.run(
            [self.java, "-XX:+UseZGC", "-XX:+ZGenerational", "-version"],
            capture_output=True, text=True, check=False,
        )
        self.assertNotEqual(raw.returncode, 0)
        self.assertIn("ZGenerational", raw.stderr + raw.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
