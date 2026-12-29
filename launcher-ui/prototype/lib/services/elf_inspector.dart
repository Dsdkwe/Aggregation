import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Minimal ELF header reader (ROUND3 stage 4).
///
/// Only the fields this launcher actually reasons about are parsed:
/// `EI_CLASS`, `EI_DATA`, `e_type` and `e_machine`. The same class is reused by
/// the Java runtime scanner (`libjvm.so`) and (later) by the driver manager's
/// static pre-check documented in `docs/drivers/DRIVER_MANAGER_DESIGN.md`.
@immutable
class ElfHeader {
  const ElfHeader({
    required this.elfClass,
    required this.littleEndian,
    required this.type,
    required this.machine,
    required this.byteLength,
  });

  /// `EI_CLASS`: 1 = 32-bit, 2 = 64-bit.
  final int elfClass;

  /// `EI_DATA`: true when `EI_DATA == 1` (little endian).
  final bool littleEndian;

  /// `e_type` (3 = ET_DYN, 2 = ET_EXEC).
  final int type;

  /// `e_machine` (0xB7 = AArch64, 0x28 = ARM, 0x3E = x86-64, 0x03 = x86).
  final int machine;

  /// Size of the buffer the header was read from.
  final int byteLength;

  bool get is64Bit => elfClass == 2;
  bool get isSharedObject => type == 3;

  /// `e_machine` formatted the way the design docs write it (`0xB7`).
  String get machineLabel =>
      '0x${machine.toRadixString(16).toUpperCase().padLeft(2, '0')}';

  /// Parses [bytes] as an ELF header. Returns `null` when the magic, the class
  /// or the data encoding is not ELF — the caller must treat that as
  /// "not an ELF file", never as a guessed architecture.
  static ElfHeader? parse(List<int> bytes) {
    if (bytes.length < 20) {
      return null;
    }
    if (bytes[0] != 0x7F ||
        bytes[1] != 0x45 || // 'E'
        bytes[2] != 0x4C || // 'L'
        bytes[3] != 0x46) {
      // 'F'
      return null;
    }
    final int elfClass = bytes[4];
    final int data = bytes[5];
    if (elfClass != 1 && elfClass != 2) {
      return null;
    }
    if (data != 1 && data != 2) {
      return null;
    }
    final bool little = data == 1;
    final ByteData view = ByteData.sublistView(Uint8List.fromList(bytes));
    final int type = view.getUint16(16, little ? Endian.little : Endian.big);
    final int machine = view.getUint16(18, little ? Endian.little : Endian.big);
    return ElfHeader(
      elfClass: elfClass,
      littleEndian: little,
      type: type,
      machine: machine,
      byteLength: bytes.length,
    );
  }

  /// Reads only the first 64 bytes of [path] — enough for any ELF header, even
  /// for a 20 MB `libjvm.so`. Returns `null` when the file is missing,
  /// unreadable or not an ELF.
  static ElfHeader? readFromFile(String path) {
    RandomAccessFile? handle;
    try {
      handle = File(path).openSync();
      final Uint8List head = handle.readSync(64);
      return parse(head);
    } on FileSystemException {
      return null;
    } finally {
      try {
        handle?.closeSync();
      } on FileSystemException {
        // Ignore: the handle is already gone.
      }
    }
  }

  @override
  String toString() =>
      'ElfHeader(class=$elfClass, machine=$machineLabel, type=$type)';
}
