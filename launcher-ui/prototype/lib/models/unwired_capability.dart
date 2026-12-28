import 'package:flutter/foundation.dart';

/// Raised by every capability the launcher has **not** wired yet (ROUND3
/// stage 2: version manifest fetch, download engine, loader metadata).
///
/// The rule for this project: when a capability is missing, the UI must show an
/// explicit 未接入 state. Nothing is allowed to fake a download, a progress
/// percentage, a speed or a successful task — so the unwired layers throw this
/// instead of returning invented data.
@immutable
class UnwiredCapabilityException implements Exception {
  const UnwiredCapabilityException(this.capability, {this.detail});

  /// Short capability name, e.g. `下载引擎` / `版本清单`.
  final String capability;

  /// Optional extra explanation shown to the user.
  final String? detail;

  /// Human readable message, always prefixed with `未接入`.
  String get message {
    final String? extra = detail;
    if (extra == null || extra.isEmpty) {
      return '未接入$capability';
    }
    return '未接入$capability：$extra';
  }

  @override
  String toString() => 'UnwiredCapabilityException($message)';
}
