import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';

/// UI-only preferences (theme + glass quality).
///
/// This is the *only* mutable state in the prototype and it deliberately holds
/// nothing but presentation choices, so the glass layer never depends on
/// launcher/business state.
class UiSettings extends ChangeNotifier {
  UiSettings({required GlassQuality quality}) : _quality = quality;

  GlassQuality _quality;
  ThemeMode _themeMode = ThemeMode.system;
  Color _accent = const Color(0xFF3D7BFF);
  bool _qualityOverridden = false;

  GlassQuality get quality => _quality;
  ThemeMode get themeMode => _themeMode;
  Color get accent => _accent;

  /// True once the user picked a tier manually (device default no longer used).
  bool get qualityOverridden => _qualityOverridden;

  void setQuality(GlassQuality value, {bool userInitiated = true}) {
    if (_quality == value && (!userInitiated || _qualityOverridden)) {
      return;
    }
    _quality = value;
    if (userInitiated) {
      _qualityOverridden = true;
    }
    notifyListeners();
  }

  void setThemeMode(ThemeMode value) {
    if (_themeMode == value) {
      return;
    }
    _themeMode = value;
    notifyListeners();
  }

  void setAccent(Color value) {
    if (_accent == value) {
      return;
    }
    _accent = value;
    notifyListeners();
  }
}