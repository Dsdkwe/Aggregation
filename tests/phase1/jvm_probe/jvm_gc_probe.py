#!/usr/bin/env python3
"""Phase-1 JVM GC capability binary probe prototype.

Never claims ZGC / generational ZGC support from argument strings alone:
runs the real JVM binary with candidate flags (argument list, no shell splitting),
checks exit code == 0 and unified GC log marker (`-Xlog:gc:stdout`), and for
generational ZGC additionally verifies ZGenerational state via PrintFlagsFinal
(or JEP 490 negative-flag evidence on JDK 24+).
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import time
from pathlib import Path
from typing import Callable, Optional

FATAL_MARKERS = (
    "Unrecognized VM option",
    "Error occurred during initialization of VM",
    "Improperly specified VM option",
    "Could not create the Java Virtual Machine",
    "VM option '",
)

GC_MARKERS = {
    "G1": "Using G1",
    "PARALLEL": "Using Parallel",
    "ZGC": "Using The Z Garbage Collector",
    "ZGC_GENERATIONAL": "Using The Z Garbage Collector",
}

RunFn = Callable[..., subprocess.CompletedProcess]


def _run(run_fn: RunFn, args: list[str], timeout: float) -> subprocess.CompletedProcess:
    return run_fn(args, capture_output=True, text=True, timeout=timeout, check=False)


def parse_java_major(version_output: str) -> Optional[int]:
    m = re.search(r'version\s+"([^"]+)"', version_output)
    if not m:
        return None
    v = m.group(1)
    if v.startswith("1."):
        return int(v.split(".")[1])
    digits = re.match(r"(\d+)", v)
    return int(digits.group(1)) if digits else None


def detect_java_major(java_bin: str, run_fn: RunFn = subprocess.run, timeout: float = 15.0) -> Optional[int]:
    try:
        cp = _run(run_fn, [java_bin, "-version"], timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return parse_java_major((cp.stdout or "") + "\n" + (cp.stderr or ""))


def candidates_for(collector: str, java_major: Optional[int]) -> list[list[str]]:
    if collector == "G1":
        return [["-XX:+UseG1GC"]]
    if collector == "PARALLEL":
        return [["-XX:+UseParallelGC"]]
    if collector == "ZGC":
        return [["-XX:+UseZGC"]]
    if collector == "ZGC_GENERATIONAL":
        if java_major is not None and java_major < 21:
            return [["-XX:+UseZGC", "-XX:+ZGenerational"], ["-XX:+UseZGC"]]
        if java_major is not None and java_major >= 23:
            # JDK 23 generational by default (JEP 474); JDK 24+ removes ZGenerational option (JEP 490).
            return [["-XX:+UseZGC"], ["-XX:+UseZGC", "-XX:+ZGenerational"]]
        return [["-XX:+UseZGC", "-XX:+ZGenerational"]]
    raise ValueError(f"unknown collector: {collector}")


def _sha256_file(path: str) -> Optional[str]:
    try:
        p = Path(path).resolve()
        if not p.is_file():
            return None
        h = hashlib.sha256()
        with p.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None


def _confirm_generational(
    java_bin: str, flags: list[str], java_major: Optional[int],
    timeout: float, run_fn: RunFn
) -> tuple[bool, str]:
    """Return (is_generational_confirmed, evidence_detail)."""
    try:
        cp = _run(run_fn, [java_bin, *flags, "-XX:+PrintFlagsFinal", "-version"], timeout)
        out = (cp.stdout or "") + "\n" + (cp.stderr or "")
        if cp.returncode == 0:
            m = re.search(r"\bbool\s+ZGenerational\s*=\s*(true|false)", out)
            if m:
                return (m.group(1) == "true", f"PrintFlagsFinal ZGenerational={m.group(1)}")
            # Flag absent from PrintFlagsFinal on JDK 24+: non-generational ZGC removed (JEP 490).
            if java_major is not None and java_major >= 24:
                neg = _run(run_fn, [java_bin, "-XX:-ZGenerational", "-version"], timeout)
                neg_out = (neg.stdout or "") + "\n" + (neg.stderr or "")
                if neg.returncode != 0 and "Unrecognized VM option" in neg_out:
                    return True, "JEP 490: ZGenerational flag removed and non-generational rejected"
                return False, "ZGenerational absent from PrintFlagsFinal without JEP 490 confirmation"
            return False, "PrintFlagsFinal has no ZGenerational=true flag"
        return False, f"PrintFlagsFinal exited {cp.returncode}"
    except subprocess.TimeoutExpired:
        return False, "PrintFlagsFinal timed out"
    except OSError as exc:
        return False, f"PrintFlagsFinal OSError: {exc}"


def probe_collector(
    java_bin: str,
    collector: str,
    timeout: float = 15.0,
    run_fn: RunFn = subprocess.run,
    java_major: Optional[int] = None,
) -> dict:
    started = time.monotonic()
    marker = GC_MARKERS[collector]
    major = java_major if java_major is not None else detect_java_major(java_bin, run_fn, timeout)
    cands = candidates_for(collector, major)
    attempts = []

    if not cands:
        return {
            "collector": collector, "supported": False, "reason": "NO_CANDIDATES",
            "javaMajor": major, "attempts": [], "durationMs": 0,
        }

    for flags in cands:
        cmd = [java_bin, *flags, "-Xms32m", "-Xmx128m", "-Xlog:gc:stdout", "-version"]
        try:
            cp = _run(run_fn, cmd, timeout)
            out = (cp.stdout or "") + "\n" + (cp.stderr or "")
            timed_out = False
            exit_code = cp.returncode
        except subprocess.TimeoutExpired as exc:
            out = (exc.stdout or "") if isinstance(exc.stdout, str) else ""
            exit_code = None
            timed_out = True
            attempts.append({"flags": flags, "result": "TIMEOUT"})
            continue
        except OSError as exc:
            attempts.append({"flags": flags, "result": "EXEC_ERROR", "detail": str(exc)})
            return {
                "collector": collector, "supported": False, "reason": "EXEC_ERROR",
                "detail": str(exc), "javaMajor": major, "attempts": attempts,
                "durationMs": round((time.monotonic() - started) * 1000, 2),
            }

        fatal = next((m for m in FATAL_MARKERS if m in out), None)
        has_marker = marker in out
        passed = (not timed_out and exit_code == 0 and has_marker and fatal is None)
        attempt_info = {
            "flags": flags, "exitCode": exit_code, "hasExpectedMarker": has_marker,
            "fatalMarker": fatal, "passedInitProbe": passed,
        }
        if passed and collector == "ZGC_GENERATIONAL":
            gen_ok, gen_detail = _confirm_generational(java_bin, flags, major, timeout, run_fn)
            attempt_info["generationalConfirmed"] = gen_ok
            attempt_info["generationalEvidence"] = gen_detail
            if not gen_ok:
                attempt_info["passedInitProbe"] = False
        attempts.append(attempt_info)
        if attempt_info["passedInitProbe"]:
            return {
                "collector": collector, "supported": True,
                "flags": flags, "marker": marker, "javaMajor": major, "attempts": attempts,
                "durationMs": round((time.monotonic() - started) * 1000, 2),
            }

    last = attempts[-1] if attempts else {}
    reason = "ALL_CANDIDATES_FAILED"
    if all("result" in a and a["result"] == "TIMEOUT" for a in attempts):
        reason = "TIMEOUT"
    elif last.get("generationalConfirmed") is False:
        reason = "NOT_GENERATIONAL"
    elif any(a.get("fatalMarker") for a in attempts):
        reason = "UNSUPPORTED_VM_OPTION"
    elif last.get("exitCode") not in (None, 0) and not last.get("hasExpectedMarker", False):
        reason = "JVM_INIT_OR_LOG_MARKER_MISSING"

    return {
        "collector": collector, "supported": False, "reason": reason,
        "javaMajor": major, "attempts": attempts,
        "durationMs": round((time.monotonic() - started) * 1000, 2),
    }


def probe_all(java_bin: str, timeout: float = 15.0) -> dict:
    major = detect_java_major(java_bin, timeout=timeout)
    return {
        "schemaVersion": 1,
        "javaBin": java_bin,
        "javaSha256": _sha256_file(java_bin),
        "javaMajor": major,
        "results": {
            name: probe_collector(java_bin, name, timeout=timeout, java_major=major)
            for name in ("G1", "PARALLEL", "ZGC", "ZGC_GENERATIONAL")
        },
    }


if __name__ == "__main__":
    import sys
    target = sys.argv[1] if len(sys.argv) > 1 else "java"
    print(json.dumps(probe_all(target), indent=2))
