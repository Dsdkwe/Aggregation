#!/usr/bin/env python3
"""Pure-Python ELF ABI / PT_LOAD page alignment / DT_NEEDED inspector prototype.

Parses ELF32 and ELF64 (little & big endian headers) using bounded struct offsets,
maps DT_STRTAB virtual addresses through PT_LOAD segments, and classifies shared
library dependencies for Android linker namespace preflight checks.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path
from typing import Optional

PT_LOAD = 1
PT_DYNAMIC = 2
DT_NULL = 0
DT_NEEDED = 1
DT_STRTAB = 5
DT_STRSZ = 10
ET_DYN = 3

MACHINE_ABI = {
    0x28: ("ARM", "armeabi-v7a"),
    0xB7: ("AArch64", "arm64-v8a"),
    0x03: ("Intel 80386", "x86"),
    0x3E: ("x86-64", "x86_64"),
}

PUBLIC_NDK_LIBS = {
    "libc.so", "libm.so", "libdl.so", "liblog.so", "libnativewindow.so",
    "libandroid.so", "libsync.so", "libz.so", "libEGL.so", "libGLESv2.so",
    "libGLESv3.so", "libvulkan.so", "libaaudio.so", "libOpenSLES.so",
}

VENDOR_SHARED_LIBS = {
    "libcutils.so", "libhardware.so", "libutils.so", "libhidlbase.so",
    "libbinder.so", "libui.so", "libvndksupport.so", "libgralloctypes.so",
}


class ElfFormatError(ValueError):
    pass


def _require_range(offset: int, size: int, total: int, label: str) -> None:
    if offset < 0 or size < 0 or offset > total or offset + size > total:
        raise ElfFormatError(f"{label} out of bounds: offset={offset}, size={size}, file={total}")


def _read_cstr(buf: bytes, start: int, max_len: int) -> str:
    end = buf.find(b"\x00", start, start + max_len)
    if end < 0:
        raise ElfFormatError(f"unterminated string at {start} within strsz bound {max_len}")
    try:
        return buf[start:end].decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ElfFormatError(f"invalid UTF-8 in DT_NEEDED string: {exc}") from exc


def inspect_bytes(
    data: bytes,
    expected_abi: Optional[str] = None,
    required_page_size: int = 16384,
    package_libs: Optional[set[str]] = None,
) -> dict:
    pkg_libs = package_libs or set()
    sha = hashlib.sha256(data).hexdigest()
    base = {
        "sha256": sha,
        "fileSize": len(data),
        "valid": False,
        "abi": None,
        "machineName": None,
        "elfClass": None,
        "endianness": None,
        "pageAlignment": None,
        "compatiblePageSizes": [],
        "compatibleWithRequiredPageSize": False,
        "abiMatch": True,
        "dtNeeded": [],
        "dependencyClasses": {"publicNdk": [], "vendorSystem": [], "packagePrivate": [], "unknown": []},
        "loadSegments": [],
        "error": None,
    }

    try:
        if len(data) < 52 or data[:4] != b"\x7fELF":
            raise ElfFormatError("missing ELF magic or file shorter than 52 bytes")
        ei_class = data[4]
        ei_data = data[5]
        if ei_class not in (1, 2):
            raise ElfFormatError(f"unsupported EI_CLASS={ei_class}")
        if ei_data not in (1, 2):
            raise ElfFormatError(f"unsupported EI_DATA={ei_data}")
        endian = "<" if ei_data == 1 else ">"
        base["elfClass"] = "ELF64" if ei_class == 2 else "ELF32"
        base["endianness"] = "little" if ei_data == 1 else "big"

        if ei_class == 2:
            fmt = struct.Struct(endian + "16sHHIQQQIHHHHHH")
            if len(data) < fmt.size:
                raise ElfFormatError("truncated ELF64 header")
            fields = fmt.unpack_from(data, 0)
            e_type, e_machine = fields[1], fields[2]
            e_phoff, e_phentsize, e_phnum = fields[5], fields[9], fields[10]
            ph_fmt = struct.Struct(endian + "IIQQQQQQ")
        else:
            fmt = struct.Struct(endian + "16sHHIIIIIHHHHHH")
            if len(data) < fmt.size:
                raise ElfFormatError("truncated ELF32 header")
            fields = fmt.unpack_from(data, 0)
            e_type, e_machine = fields[1], fields[2]
            e_phoff, e_phentsize, e_phnum = fields[5], fields[9], fields[10]
            ph_fmt = struct.Struct(endian + "IIIIIIII")

        if e_phnum > 4096:
            raise ElfFormatError(f"unreasonable e_phnum={e_phnum}")
        if e_phentsize < ph_fmt.size and e_phnum > 0:
            raise ElfFormatError(f"e_phentsize={e_phentsize} smaller than {ph_fmt.size}")
        _require_range(e_phoff, e_phentsize * e_phnum, len(data), "program header table")

        machine_name, abi = MACHINE_ABI.get(e_machine, (f"MACHINE_{e_machine:#x}", "unknown"))
        base["machineName"] = machine_name
        base["abi"] = abi
        base["eType"] = e_type
        base["abiMatch"] = (expected_abi is None or abi == expected_abi)
        if e_type != ET_DYN:
            raise ElfFormatError(f"expected ET_DYN shared library (3), got e_type={e_type}")

        loads = []
        dynamic_seg = None
        for i in range(e_phnum):
            off = e_phoff + i * e_phentsize
            p = ph_fmt.unpack_from(data, off)
            if ei_class == 2:
                p_type, _flags, p_offset, p_vaddr, _paddr, p_filesz, _memsz, p_align = p
            else:
                p_type, p_offset, p_vaddr, _paddr, p_filesz, _memsz, _flags, p_align = p
            _require_range(p_offset, p_filesz, len(data), f"segment {i} file range")
            if p_type == PT_LOAD:
                seg = {"offset": p_offset, "vaddr": p_vaddr, "filesz": p_filesz, "align": p_align}
                loads.append(seg)
                base["loadSegments"].append(seg)
            elif p_type == PT_DYNAMIC:
                dynamic_seg = (p_offset, p_filesz)

        def vaddr_to_offset(vaddr: int) -> Optional[int]:
            for s in loads:
                if s["vaddr"] <= vaddr < s["vaddr"] + s["filesz"]:
                    return s["offset"] + (vaddr - s["vaddr"])
            return None

        def compat(ps: int) -> bool:
            if not loads:
                return False
            for s in loads:
                if (s["vaddr"] - s["offset"]) % ps != 0:
                    return False
                if s["align"] > 1 and s["align"] % ps != 0:
                    return False
            return True

        compat_4k = compat(4096)
        compat_16k = compat(16384)
        if compat_16k:
            base["pageAlignment"] = "16KB_COMPATIBLE"
        elif compat_4k:
            base["pageAlignment"] = "4KB_ONLY"
        else:
            base["pageAlignment"] = "UNALIGNED"
        base["compatiblePageSizes"] = [ps for ps, ok in ((4096, compat_4k), (16384, compat_16k)) if ok]
        req_ps = required_page_size
        base["compatibleWithRequiredPageSize"] = compat(req_ps) if req_ps in (4096, 16384) else False

        needed_offsets = []
        strtab_vaddr = None
        strsz = None
        if dynamic_seg is not None:
            dyn_off, dyn_size = dynamic_seg
            ent_fmt = struct.Struct(endian + ("qQ" if ei_class == 2 else "iI"))
            if dyn_size % ent_fmt.size != 0:
                raise ElfFormatError(f"PT_DYNAMIC size {dyn_size} not multiple of entry size")
            count = dyn_size // ent_fmt.size
            for i in range(count):
                tag, val = ent_fmt.unpack_from(data, dyn_off + i * ent_fmt.size)
                if tag == DT_NULL:
                    break
                if tag == DT_NEEDED:
                    needed_offsets.append(val)
                elif tag == DT_STRTAB:
                    strtab_vaddr = val
                elif tag == DT_STRSZ:
                    strsz = val
            else:
                raise ElfFormatError("PT_DYNAMIC has no DT_NULL terminator within segment size")

            if needed_offsets:
                if strtab_vaddr is None or strsz is None:
                    raise ElfFormatError("DT_NEEDED present without DT_STRTAB/DT_STRSZ")
                str_off = vaddr_to_offset(strtab_vaddr)
                if str_off is None:
                    raise ElfFormatError(f"DT_STRTAB vaddr {strtab_vaddr} not mapped by any PT_LOAD")
                _require_range(str_off, strsz, len(data), "DT_STRTAB range")
                for n_off in needed_offsets:
                    if n_off < 0 or n_off >= strsz:
                        raise ElfFormatError(f"DT_NEEDED string offset {n_off} outside DT_STRSZ {strsz}")
                    base["dtNeeded"].append(_read_cstr(data, str_off + n_off, strsz - n_off))

        deps = base["dependencyClasses"]
        for lib in base["dtNeeded"]:
            if lib in PUBLIC_NDK_LIBS:
                deps["publicNdk"].append(lib)
            elif lib in pkg_libs:
                deps["packagePrivate"].append(lib)
            elif lib in VENDOR_SHARED_LIBS or lib.startswith("libandroid_runtime"):
                deps["vendorSystem"].append(lib)
            else:
                deps["unknown"].append(lib)

        base["valid"] = True
    except ElfFormatError as exc:
        base["valid"] = False
        base["error"] = str(exc)
    return base


def inspect_file(path: str, expected_abi: Optional[str] = None, required_page_size: int = 16384) -> dict:
    p = Path(path)
    try:
        data = p.read_bytes()
    except OSError as exc:
        return {"valid": False, "error": f"cannot read file: {exc}", "path": str(p)}
    result = inspect_bytes(data, expected_abi=expected_abi, required_page_size=required_page_size)
    result["path"] = str(p)
    return result


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("so_path")
    ap.add_argument("--abi", default=None)
    ap.add_argument("--page-size", type=int, default=16384)
    args = ap.parse_args()
    print(json.dumps(inspect_file(args.so_path, args.abi, args.page_size), indent=2))
