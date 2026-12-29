import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Pure-Dart SHA-256 (no third-party dependency — `pubspec.yaml` stays clean).
///
/// ROUND3 stage 4: the JVM runtime manager records the `libjvm.so` digest in
/// its runtime metadata (see `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md`), and the
/// project refuses to add a crypto package just for that. The implementation
/// is the plain FIPS 180-4 algorithm and is covered by the standard test
/// vectors in `test/java_runtime_test.dart`.
class Sha256 {
  const Sha256._();

  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int value, int bits) =>
      ((value >> bits) | (value << (32 - bits))) & 0xFFFFFFFF;

  /// Lower-case hex digest of [data].
  static String hex(List<int> data) {
    final int padLength = ((data.length + 9 + 63) ~/ 64) * 64;
    final Uint8List padded = Uint8List(padLength);
    padded.setRange(0, data.length, data);
    padded[data.length] = 0x80;
    final ByteData view = ByteData.sublistView(padded);
    final int bitLength = data.length * 8;
    view.setUint32(padLength - 8, (bitLength ~/ 0x100000000) & 0xFFFFFFFF);
    view.setUint32(padLength - 4, bitLength & 0xFFFFFFFF);

    final Uint32List hash = Uint32List.fromList(<int>[
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]);
    final Uint32List w = Uint32List(64);

    for (int chunk = 0; chunk < padded.length; chunk += 64) {
      for (int i = 0; i < 16; i++) {
        final int offset = chunk + i * 4;
        w[i] = (padded[offset] << 24) |
            (padded[offset + 1] << 16) |
            (padded[offset + 2] << 8) |
            padded[offset + 3];
      }
      for (int i = 16; i < 64; i++) {
        final int s0 =
            _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final int s1 =
            _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      int a = hash[0];
      int b = hash[1];
      int c = hash[2];
      int d = hash[3];
      int e = hash[4];
      int f = hash[5];
      int g = hash[6];
      int h = hash[7];

      for (int i = 0; i < 64; i++) {
        final int s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final int ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final int temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
        final int s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final int maj = (a & b) ^ (a & c) ^ (b & c);
        final int temp2 = (s0 + maj) & 0xFFFFFFFF;
        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      hash[0] = (hash[0] + a) & 0xFFFFFFFF;
      hash[1] = (hash[1] + b) & 0xFFFFFFFF;
      hash[2] = (hash[2] + c) & 0xFFFFFFFF;
      hash[3] = (hash[3] + d) & 0xFFFFFFFF;
      hash[4] = (hash[4] + e) & 0xFFFFFFFF;
      hash[5] = (hash[5] + f) & 0xFFFFFFFF;
      hash[6] = (hash[6] + g) & 0xFFFFFFFF;
      hash[7] = (hash[7] + h) & 0xFFFFFFFF;
    }

    final StringBuffer buffer = StringBuffer();
    for (final int word in hash) {
      buffer.write(word.toRadixString(16).padLeft(8, '0'));
    }
    return buffer.toString();
  }

  /// Hex digest of UTF-8 text.
  static String hexOfString(String value) => hex(utf8.encode(value));

  /// Hex digest of a file, or `null` when the file cannot be read.
  static String? hexOfFile(String path) {
    try {
      return hex(File(path).readAsBytesSync());
    } on FileSystemException {
      return null;
    }
  }
}
