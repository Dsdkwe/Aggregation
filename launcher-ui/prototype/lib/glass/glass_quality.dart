import 'dart:io';

/// Visual quality tiers for the glass effect.
///
/// Pure presentation: nothing here knows about launcher features.
enum GlassQuality {
  /// No glass at all: flat translucent surface. Lowest cost.
  off,

  /// Blur only, small radius. For low-end devices.
  lite,

  /// Blur + rim highlight, no shader.
  balanced,

  /// Blur + fragment-shader refraction (+ chromatic dispersion).
  /// Requires Impeller; falls back to [balanced] automatically.
  full,
}

extension GlassQualityX on GlassQuality {
  /// Public label (decision D3): Full / High / Medium / Low.
  ///
  /// The enum names stay as they are (`off/lite/balanced/full`) to avoid a
  /// wide rename with no behavioural value.
  String get label => switch (this) {
        GlassQuality.off => 'Low',
        GlassQuality.lite => 'Medium',
        GlassQuality.balanced => 'High',
        GlassQuality.full => 'Full',
      };
}

/// Minimal device facts, read with `dart:io` only (no plugins).
class DeviceProfile {
  const DeviceProfile({
    required this.cores,
    required this.ramMb,
    required this.source,
  });

  final int cores;
  final int ramMb;

  /// Where the numbers came from, e.g. `/proc/meminfo` or `fallback`.
  final String source;
}

class DeviceProbe {
  DeviceProbe._();

  /// Reads core count and total RAM. Never throws; falls back conservatively.
  static Future<DeviceProfile> probe() async {
    int cores = 1;
    try {
      cores = Platform.numberOfProcessors;
    } catch (_) {
      cores = 1;
    }

    int ramMb = 0;
    String source = 'fallback';
    try {
      final file = File('/proc/meminfo');
      if (await file.exists()) {
        final text = await file.readAsString();
        final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(text);
        if (match != null) {
          ramMb = (int.parse(match.group(1)!) / 1024).round();
          source = '/proc/meminfo';
        }
      }
    } catch (_) {
      ramMb = 0;
    }

    return DeviceProfile(cores: cores, ramMb: ramMb, source: source);
  }
}

/// Maps a device profile to a starting quality tier.
///
/// The thresholds are deliberately simple and reviewable; they are meant to be
/// re-tuned after real-device measurement (see README "未验证项").
GlassQuality pickGlassQuality(DeviceProfile profile) {
  if (profile.cores >= 8 && profile.ramMb >= 6000) {
    return GlassQuality.full;
  }
  if (profile.cores >= 6 && profile.ramMb >= 4000) {
    return GlassQuality.balanced;
  }
  if (profile.cores >= 4 && profile.ramMb >= 2000) {
    return GlassQuality.lite;
  }
  return GlassQuality.off;
}