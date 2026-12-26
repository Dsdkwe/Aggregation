#!/usr/bin/env python3
"""Phase-1 plugin Manifest / SHA-256 / Ed25519 / permission gate / rollback prototype.

Uses OpenSSL 3 (`openssl pkeyutl ... -rawin`) for real Ed25519 signatures.
No private keys are persisted outside the caller's temporary directory.
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path, PurePosixPath
from typing import Iterable, Optional

REQUIRED_FIELDS = (
    "id", "type", "version", "author", "license", "minecraftVersions", "loaders",
    "dependencies", "gpuCompatibility", "abi", "sha256", "signature", "permissions", "entry",
)

LOW_PERMISSIONS = {"read:basic_status", "read:telemetry", "overlay:render_in_game"}
MEDIUM_PERMISSIONS = {"read:input_events", "net:download", "overlay:modify_pointer"}
HIGH_PERMISSIONS = {
    "instance:write_config", "native:load_library", "jvm:javaagent_inject", "system:modify_perf",
}

SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$")
HEX64_RE = re.compile(r"^[0-9a-fA-F]{64}$")


class PluginSecurityError(RuntimeError):
    pass


def permission_level(perm: str) -> str:
    if perm in HIGH_PERMISSIONS:
        return "HIGH"
    if perm in MEDIUM_PERMISSIONS:
        return "MEDIUM"
    if perm in LOW_PERMISSIONS:
        return "LOW"
    return "HIGH"  # fail-closed: unknown permission treated as high risk


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical_manifest_bytes(manifest: dict) -> bytes:
    """Signed bytes cover every manifest field (except detachedSignatureBase64) plus payload sha256."""
    doc = json.loads(json.dumps(manifest, ensure_ascii=False))
    sig = doc.get("signature") or {}
    sig.pop("detachedSignatureBase64", None)
    doc["signature"] = sig
    raw = json.dumps(doc, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    return raw + b"\nPAYLOAD_SHA256=" + str(doc.get("sha256", "")).lower().encode("ascii")


def _run_openssl(args: list[str]) -> subprocess.CompletedProcess:
    exe = shutil.which("openssl") or "openssl"
    return subprocess.run([exe, *args], capture_output=True, timeout=15, check=False)


def generate_ed25519_keypair(workdir: Path) -> tuple[Path, Path, bytes]:
    """Returns (private_pem_path, public_pem_path, public_spki_der_bytes)."""
    workdir.mkdir(parents=True, exist_ok=True)
    priv = workdir / "ed25519_private.pem"
    pub = workdir / "ed25519_public.pem"
    pub_der = workdir / "ed25519_public.der"
    cp = _run_openssl(["genpkey", "-algorithm", "Ed25519", "-out", str(priv)])
    if cp.returncode != 0:
        raise PluginSecurityError(f"openssl genpkey failed: {cp.stderr.decode(errors='replace')}")
    cp2 = _run_openssl(["pkey", "-in", str(priv), "-pubout", "-out", str(pub)])
    cp3 = _run_openssl(["pkey", "-in", str(priv), "-pubout", "-outform", "DER", "-out", str(pub_der)])
    if cp2.returncode != 0 or cp3.returncode != 0:
        raise PluginSecurityError("openssl public key derivation failed")
    return priv, pub, pub_der.read_bytes()


def public_key_fingerprint(pub_der: bytes) -> str:
    return sha256_hex(pub_der)


def sign_raw_message(data: bytes, private_pem: Path) -> bytes:
    """OpenSSL 3 Ed25519 `-rawin` requires a seekable `-in` file (stdin pipe fails file-size check)."""
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        msg_path = Path(td) / "message.bin"
        msg_path.write_bytes(data)
        proc = subprocess.run(
            [shutil.which("openssl") or "openssl", "pkeyutl", "-sign", "-inkey", str(private_pem),
             "-rawin", "-in", str(msg_path)],
            capture_output=True, timeout=15, check=False,
        )
    if proc.returncode != 0:
        raise PluginSecurityError(f"Ed25519 sign failed: {proc.stderr.decode(errors='replace')}")
    return proc.stdout


def _verify_raw_message(data: bytes, sig_bytes: bytes, pub_der: bytes) -> bool:
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        pk_path = Path(td) / "pub.der"
        sg_path = Path(td) / "sig.bin"
        msg_path = Path(td) / "msg.bin"
        pk_path.write_bytes(pub_der)
        sg_path.write_bytes(sig_bytes)
        msg_path.write_bytes(data)
        proc = subprocess.run(
            [shutil.which("openssl") or "openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER",
             "-inkey", str(pk_path), "-rawin", "-sigfile", str(sg_path), "-in", str(msg_path)],
            capture_output=True, timeout=15, check=False,
        )
        return proc.returncode == 0


def sign_manifest(manifest: dict, private_pem: Path, payload_bytes: bytes) -> dict:
    m = json.loads(json.dumps(manifest, ensure_ascii=False))
    m["sha256"] = sha256_hex(payload_bytes)
    if "publicKeySha256" not in m.get("signature", {}):
        cp_pub = _run_openssl(["pkey", "-in", str(private_pem), "-pubout", "-outform", "DER"])
        if cp_pub.returncode != 0:
            raise PluginSecurityError("cannot derive public key for signing")
        m.setdefault("signature", {})["publicKeySha256"] = public_key_fingerprint(cp_pub.stdout)
    m.setdefault("signature", {})["algorithm"] = "Ed25519"
    m["signature"]["publicKeySha256"] = m["signature"]["publicKeySha256"].lower()
    data = canonical_manifest_bytes(m)
    sig = sign_raw_message(data, private_pem)
    m["signature"]["detachedSignatureBase64"] = base64.b64encode(sig).decode("ascii")
    return m


def verify_manifest_signature(manifest: dict, pub_der: bytes) -> tuple[bool, str]:
    try:
        actual_fp = public_key_fingerprint(pub_der)
        sig_info = manifest.get("signature") or {}
        if sig_info.get("algorithm") != "Ed25519":
            return False, "signature algorithm must be Ed25519"
        if sig_info.get("publicKeySha256", "").lower() != actual_fp.lower():
            return False, "embedded public key fingerprint does not match verification public key"
        b64 = sig_info.get("detachedSignatureBase64")
        if not b64:
            return False, "missing detachedSignatureBase64"
        sig_bytes = base64.b64decode(b64, validate=True)
        ok = _verify_raw_message(canonical_manifest_bytes(manifest), sig_bytes, pub_der)
        return (True, "OK") if ok else (False, "Ed25519 verification failed")
    except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
        return False, f"signature verification error: {exc}"


def validate_manifest_schema(manifest: dict) -> list[str]:
    errors = []
    if not isinstance(manifest, dict):
        return ["manifest must be a JSON object"]
    for f in REQUIRED_FIELDS:
        if f not in manifest or manifest[f] is None:
            errors.append(f"missing required field: {f}")
    if errors:
        return errors
    if not isinstance(manifest["version"], str) or not SEMVER_RE.match(manifest["version"]):
        errors.append("version must be semantic version X.Y.Z")
    if not isinstance(manifest["sha256"], str) or not HEX64_RE.match(manifest["sha256"]):
        errors.append("sha256 must be 64 hex chars")
    if not isinstance(manifest["license"], str) or not manifest["license"].strip():
        errors.append("license (SPDX) must be non-empty")
    if not isinstance(manifest["permissions"], list) or not all(isinstance(p, str) for p in manifest["permissions"]):
        errors.append("permissions must be list of strings")
    if not isinstance(manifest["abi"], list) or not manifest["abi"]:
        errors.append("abi must be non-empty list")
    if not isinstance(manifest["minecraftVersions"], list) or not manifest["minecraftVersions"]:
        errors.append("minecraftVersions must be non-empty list")
    if not isinstance(manifest["loaders"], list) or not manifest["loaders"]:
        errors.append("loaders must be non-empty list")
    if not isinstance(manifest["gpuCompatibility"], dict):
        errors.append("gpuCompatibility must be object")
    sig = manifest.get("signature") or {}
    if not isinstance(sig, dict) or not HEX64_RE.match(str(sig.get("publicKeySha256", ""))):
        errors.append("signature.publicKeySha256 invalid")
    if not isinstance(manifest["author"], (dict, str)):
        errors.append("author must be string or object")
    return errors


def _safe_rel_file(name: str) -> Path:
    norm = name.replace("\\", "/")
    p = PurePosixPath(norm)
    if norm.startswith("/") or ".." in p.parts or not p.parts:
        raise PluginSecurityError(f"unsafe plugin file path: {name!r}")
    return Path(*p.parts)


def _atomic_json(path: Path, obj: dict) -> None:
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(obj, indent=2), encoding="utf-8")
    os.replace(tmp, path)


class TrustStore:
    def __init__(self, builtin_keys: Iterable[str] = ()):
        self.builtin_keys = {k.lower() for k in builtin_keys}
        self.user_keys: set[str] = set()
        self.banned_keys: set[str] = set()
        self.banned_plugins: set[str] = set()
        self.sequence = 0

    def is_banned(self, manifest: dict, pub_fp: str) -> bool:
        return pub_fp.lower() in self.banned_keys or manifest.get("id") in self.banned_plugins

    def apply_signed_trust_list(
        self, payload: dict, pub_der: bytes, signature_b64: str, trusted_list_signer: set[str]
    ) -> bool:
        signer_fp = public_key_fingerprint(pub_der)
        if signer_fp not in {k.lower() for k in trusted_list_signer}:
            return False
        seq = payload.get("sequence")
        if not isinstance(seq, int) or seq < self.sequence:
            return False  # anti-rollback
        msg = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
        try:
            sig_bytes = base64.b64decode(signature_b64, validate=True)
        except ValueError:
            return False
        if not _verify_raw_message(msg, sig_bytes, pub_der):
            return False
        self.sequence = seq
        self.banned_keys |= {k.lower() for k in payload.get("bannedKeys", [])}
        self.banned_plugins |= set(payload.get("bannedPlugins", []))
        return True


def evaluate_install(
    manifest: dict,
    payload_bytes: bytes,
    pub_der: bytes,
    trust_store: TrustStore,
    *,
    source_origin: str = "unknown",
    device_abi: str = "arm64-v8a",
    granted_permissions: Iterable[str] = (),
    previous_granted_permissions: Optional[Iterable[str]] = None,
    user_confirmed_unknown_publisher: bool = False,
    user_confirmed_high_risk: bool = False,
) -> dict:
    """Evaluate candidate. `source_origin` NEVER bypasses signature or trust (GitHub is untrusted by default)."""
    schema_errs = validate_manifest_schema(manifest)
    if schema_errs:
        return {"allowed": False, "status": "DENIED_SCHEMA", "reasons": schema_errs}
    ok_sig, why = verify_manifest_signature(manifest, pub_der)
    if not ok_sig:
        return {"allowed": False, "status": "DENIED_SIGNATURE", "reasons": [why], "sourceOrigin": source_origin}
    if sha256_hex(payload_bytes) != manifest["sha256"].lower():
        return {"allowed": False, "status": "DENIED_HASH", "reasons": ["payload sha256 mismatch"]}
    fp = public_key_fingerprint(pub_der).lower()
    if trust_store.is_banned(manifest, fp):
        return {"allowed": False, "status": "DENIED_BANNED", "reasons": ["key or plugin is BANNED (cannot be overridden by user confirmation)"]}
    if "any" not in manifest["abi"] and device_abi not in manifest["abi"]:
        return {"allowed": False, "status": "DENIED_ABI", "reasons": [f"device ABI {device_abi} not in {manifest['abi']}"]}

    perms = manifest["permissions"]
    high_perms = sorted({p for p in perms if permission_level(p) == "HIGH"})
    # Permission expansion on update: any HIGH permission not previously granted needs explicit confirmation.
    prev_set = set(previous_granted_permissions) if previous_granted_permissions is not None else set(granted_permissions)
    already_ok_high = set(granted_permissions) & prev_set
    ungranted_high = [p for p in high_perms if p not in already_ok_high]
    unknown_pub = fp not in (trust_store.builtin_keys | {k.lower() for k in trust_store.user_keys})

    if unknown_pub and not user_confirmed_unknown_publisher:
        return {
            "allowed": False, "status": "NEEDS_PUBLISHER_CONFIRMATION", "publicKeySha256": fp,
            "reasons": ["publisher public key fingerprint not yet trusted (GitHub origin is not a trust signal)"],
        }
    if ungranted_high and not user_confirmed_high_risk:
        return {
            "allowed": False, "status": "NEEDS_PERMISSION_CONFIRMATION", "requiredPermissions": ungranted_high,
            "reasons": [f"high-risk permissions need explicit confirmation: {ungranted_high}"],
        }
    return {"allowed": True, "status": "APPROVED", "publicKeySha256": fp, "grantedPermissions": sorted(set(perms) | set(granted_permissions))}


def authorize_load(
    active_dir: Path, manifest: dict, pub_der: bytes, trust_store: TrustStore, locked_file_hashes: dict[str, str]
) -> dict:
    """Run immediately before loading native/javaagent code (TOCTOU re-check + BANNED re-check)."""
    fp = public_key_fingerprint(pub_der).lower()
    if trust_store.is_banned(manifest, fp):
        return {"allowed": False, "reason": "BANNED"}
    ok_sig, why = verify_manifest_signature(manifest, pub_der)
    if not ok_sig:
        return {"allowed": False, "reason": f"SIGNATURE_INVALID:{why}"}
    for rel, expected in locked_file_hashes.items():
        try:
            path = active_dir / _safe_rel_file(rel)
            if not path.is_file() or sha256_hex(path.read_bytes()) != expected.lower():
                return {"allowed": False, "reason": f"TOCTOU_FILE_MODIFIED:{rel}"}
        except (OSError, PluginSecurityError):
            return {"allowed": False, "reason": f"FILE_CHECK_FAILED:{rel}"}
    return {"allowed": True}


class PluginRegistryModel:
    """Filesystem-backed staging -> version dir -> atomic active pointer with previous-version rollback."""

    def __init__(self, root: Path):
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)
        self.state = {"active": None, "previous": None, "crashes": {}, "disabled": {}}
        self._persist_state()

    def _persist_state(self) -> None:
        _atomic_json(self.root / "state.json", self.state)

    def active_version(self) -> Optional[str]:
        return self.state["active"]

    def install_and_activate(self, version: str, files: dict[str, bytes], manifest: dict, payload_bytes: bytes, pub_der: bytes) -> None:
        ok_sig, why = verify_manifest_signature(manifest, pub_der)
        if not ok_sig or sha256_hex(payload_bytes) != manifest["sha256"].lower():
            raise PluginSecurityError("refusing install: signature or payload hash invalid")
        if manifest["version"] != version:
            raise PluginSecurityError("manifest version mismatch")
        staging = self.root / "staging" / version
        if staging.exists():
            shutil.rmtree(staging)
        staging.mkdir(parents=True)
        file_hashes = {}
        for rel, content in files.items():
            rp = _safe_rel_file(rel)
            out = staging / rp
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(content)
            file_hashes[str(rp)] = sha256_hex(content)
        (staging / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        _atomic_json(staging / ".verified.json", {"manifestSha256": sha256_hex((staging / 'manifest.json').read_bytes()), "fileHashes": file_hashes})

        dest = self.root / "versions" / version
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.exists():
            shutil.rmtree(dest)
        os.replace(staging, dest)  # atomic within same filesystem

        if self.state["active"] and self.state["active"] != version:
            self.state["previous"] = self.state["active"]
        self.state["active"] = version
        self.state["crashes"][version] = 0
        self.state["disabled"][version] = False
        self._persist_state()

    def report_crash_and_maybe_rollback(self, threshold: int = 2) -> Optional[str]:
        cur = self.state["active"]
        if cur is None:
            return None
        self.state["crashes"][cur] = self.state["crashes"].get(cur, 0) + 1
        rolled_to = None
        if self.state["crashes"][cur] >= threshold:
            prev = self.state["previous"]
            if prev and (self.root / "versions" / prev).is_dir():
                self.state["active"] = prev
                self.state["previous"] = cur  # keep failed version reference for diagnostics, not auto-retry
                rolled_to = prev
            else:
                self.state["active"] = None
                self.state["disabled"][cur] = True
        self._persist_state()
        return rolled_to
