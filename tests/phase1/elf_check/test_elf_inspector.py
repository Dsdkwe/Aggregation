import hashlib
import os
import struct
import unittest
from pathlib import Path

import elf_inspector as elf

DEFAULT_REAL_SO = (
    "/root/.codebuddy/artifact/2f8a7d30-9c21-4f0b-1da7-30f3e0779000/"
    "upstream-src/fcl/FCL/src/main/jniLibs/arm64-v8a/libvulkan_freedreno.so"
)


def build_elf64(
    machine=0xB7,
    align=0x4000,
    congruence_delta=0,
    needed=("libc.so", "libcutils.so"),
    dynamic_override=None,
) -> bytes:
    size = 0x8000
    buf = bytearray(size)
    phoff = 64
    # Two PT_LOAD segments (second offset chosen for congruence test), one PT_DYNAMIC.
    phnum = 3
    e_ident = b"\x7fELF" + bytes([2, 1, 1, 0]) + b"\x00" * 8
    hdr = struct.pack(
        "<16sHHIQQQIHHHHHH", e_ident, 3, machine, 1, 0, phoff, 0, 0, 64, 56, phnum, 64, 0, 0
    )
    buf[0:64] = hdr

    # LOAD 0: offset 0, vaddr 0, covers whole file.
    ph0 = struct.pack("<IIQQQQQQ", 1, 4, 0, 0, 0, size, size, align)
    # LOAD 1: second load segment starting at 0x2000 (or perturbed by congruence_delta).
    off2 = 0x2000
    vaddr2 = 0x2000 + congruence_delta
    ph1 = struct.pack("<IIQQQQQQ", 1, 6, off2, vaddr2, 0, 0x1000, 0x1000, align)

    dyn_off = 0x4000
    dyn_vaddr = dyn_off
    ph2 = struct.pack("<IIQQQQQQ", 2, 6, dyn_off, dyn_vaddr, 0, 0x200, 0x200, 8)
    buf[phoff:phoff + 56] = ph0
    buf[phoff + 56:phoff + 112] = ph1
    buf[phoff + 112:phoff + 168] = ph2

    dynstr = bytearray(b"\x00")
    offsets = {}
    for lib in needed:
        offsets[lib] = len(dynstr)
        dynstr.extend(lib.encode() + b"\x00")
    str_off = 0x4400
    buf[str_off:str_off + len(dynstr)] = dynstr

    if dynamic_override is not None:
        entries = dynamic_override(str_off, offsets, len(dynstr))
    else:
        entries = [
            (5, str_off),
            (10, len(dynstr)),
            *[(1, offsets[n]) for n in needed],
            (0, 0),
        ]
    pos = dyn_off
    for tag, val in entries:
        struct.pack_into("<qQ", buf, pos, tag, val)
        pos += 16
    return bytes(buf)


def build_elf32(machine=0x28) -> bytes:
    size = 0x4000
    buf = bytearray(size)
    e_ident = b"\x7fELF" + bytes([1, 1, 1, 0]) + b"\x00" * 8
    hdr = struct.pack("<16sHHIIIIIHHHHHH", e_ident, 3, machine, 1, 0, 52, 0, 0, 52, 32, 1, 32, 0, 0)
    buf[0:52] = hdr
    buf[52:84] = struct.pack("<IIIIIIII", 1, 0, 0, 0, size, size, 4, 0x1000)
    return bytes(buf)


class ElfSyntheticTests(unittest.TestCase):
    def test_16kb_aarch64_pass(self):
        data = build_elf64(needed=("libc.so", "libcutils.so", "libprivate.so"))
        r = elf.inspect_bytes(data, expected_abi="arm64-v8a", package_libs={"libprivate.so"})
        self.assertTrue(r["valid"], r["error"])
        self.assertEqual(r["abi"], "arm64-v8a")
        self.assertEqual(r["pageAlignment"], "16KB_COMPATIBLE")
        self.assertTrue(r["compatibleWithRequiredPageSize"])
        self.assertEqual(r["sha256"], hashlib.sha256(data).hexdigest())
        self.assertIn("libc.so", r["dependencyClasses"]["publicNdk"])
        self.assertIn("libcutils.so", r["dependencyClasses"]["vendorSystem"])
        self.assertIn("libprivate.so", r["dependencyClasses"]["packagePrivate"])
        self.assertEqual(r["dependencyClasses"]["unknown"], [])

    def test_4kb_only_detected(self):
        data = build_elf64(align=0x1000, congruence_delta=0x1000)
        r = elf.inspect_bytes(data)
        self.assertTrue(r["valid"])
        self.assertEqual(r["pageAlignment"], "4KB_ONLY")
        self.assertFalse(r["compatibleWithRequiredPageSize"])
        self.assertTrue(elf.inspect_bytes(data, required_page_size=4096)["compatibleWithRequiredPageSize"])

    def test_congruence_mismatch_even_with_16k_align_flag(self):
        data = build_elf64(align=0x4000, congruence_delta=0x2000)
        r = elf.inspect_bytes(data)
        self.assertTrue(r["valid"])
        self.assertNotEqual(r["pageAlignment"], "16KB_COMPATIBLE")

    def test_wrong_abi_flagged(self):
        r = elf.inspect_bytes(build_elf64(machine=0x3E), expected_abi="arm64-v8a")
        self.assertTrue(r["valid"])
        self.assertEqual(r["abi"], "x86_64")
        self.assertFalse(r["abiMatch"])

    def test_elf32_arm_parsed(self):
        r = elf.inspect_bytes(build_elf32(), expected_abi="armeabi-v7a")
        self.assertTrue(r["valid"])
        self.assertEqual(r["elfClass"], "ELF32")
        self.assertEqual(r["abi"], "armeabi-v7a")

    def test_big_endian_header_supported(self):
        # Build minimal big-endian ELF64 header with 1 PT_LOAD, no dynamic.
        size = 0x1000
        buf = bytearray(size)
        e_ident = b"\x7fELF" + bytes([2, 2, 1, 0]) + b"\x00" * 8
        buf[0:64] = struct.pack(">16sHHIQQQIHHHHHH", e_ident, 3, 0xB7, 1, 0, 64, 0, 0, 64, 56, 1, 64, 0, 0)
        buf[64:120] = struct.pack(">IIQQQQQQ", 1, 4, 0, 0, 0, size, size, 0x1000)
        r = elf.inspect_bytes(bytes(buf))
        self.assertTrue(r["valid"], r["error"])
        self.assertEqual(r["endianness"], "big")

    def test_bad_magic_rejected(self):
        r = elf.inspect_bytes(b"not an elf file at all" + b"\x00" * 100)
        self.assertFalse(r["valid"])
        self.assertIn("magic", r["error"])

    def test_truncated_program_header_table_rejected(self):
        data = bytearray(build_elf64())
        struct.pack_into("<Q", data, 32, 0xFFFF0)  # e_phoff far outside file
        r = elf.inspect_bytes(bytes(data))
        self.assertFalse(r["valid"])

    def test_strtab_outside_file_rejected(self):
        data = build_elf64(dynamic_override=lambda so, offs, sz: [(5, 0x7FFFF0), (10, 100), (1, 1), (0, 0)])
        r = elf.inspect_bytes(data)
        self.assertFalse(r["valid"])

    def test_unterminated_needed_string_rejected(self):
        # String offset points to last byte of strsz where there is no NUL.
        data = build_elf64(dynamic_override=lambda so, offs, sz: [(5, 0x4400), (10, 4), (1, 4), (0, 0)])
        r = elf.inspect_bytes(data)
        self.assertFalse(r["valid"])

    def test_non_dyn_object_rejected(self):
        data = bytearray(build_elf64())
        struct.pack_into("<H", data, 16, 2)  # ET_EXEC
        r = elf.inspect_bytes(bytes(data))
        self.assertFalse(r["valid"])


class RealTurnipSampleTests(unittest.TestCase):
    def test_real_fcl_turnip_binary(self):
        path = os.environ.get("TURNIP_SO", DEFAULT_REAL_SO)
        if not Path(path).is_file():
            self.skipTest(f"external Turnip sample not available at {path}")
        r = elf.inspect_file(path, expected_abi="arm64-v8a", required_page_size=16384)
        self.assertTrue(r["valid"], r["error"])
        self.assertEqual(r["abi"], "arm64-v8a")
        self.assertEqual(r["machineName"], "AArch64")
        # Known finding on this FCL prebuilt sample: PT_LOAD align is 0x1000 and offsets/vaddrs 4KB congruent only.
        self.assertEqual(r["pageAlignment"], "4KB_ONLY")
        self.assertFalse(r["compatibleWithRequiredPageSize"])
        self.assertIn("libcutils.so", r["dtNeeded"])
        self.assertIn("libhardware.so", r["dtNeeded"])
        self.assertIn("libcutils.so", r["dependencyClasses"]["vendorSystem"])
        self.assertIn("libhardware.so", r["dependencyClasses"]["vendorSystem"])
        self.assertIn("libc.so", r["dependencyClasses"]["publicNdk"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
