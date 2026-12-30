import 'package:flutter/foundation.dart';
import '../models/download_access.dart';

/// 网络地区检测器。
///
/// 真实实现必须真的去查网络（例如访问真实的 IP 归属接口）。本轮**没有接入**
/// —— 默认实现恒返回 null，UI 于是显示「地区尚未检测」而不是编一个地区。
abstract class RegionProbe {
  String get name;

  /// 返回 ISO 3166-1 alpha-2 地区码（如 `CN` / `US`）；未知返回 null。
  Future<String?> detectRegionCode();
}

/// 未接入的地区检测器：不编造结果。
class UnwiredRegionProbe implements RegionProbe {
  const UnwiredRegionProbe();

  @override
  String get name => '地区检测未接入';

  @override
  Future<String?> detectRegionCode() async => null;
}

/// 账号与登录状态（ROUND3 阶段 5）—— 只建模「事实」，不实现 OAuth。
///
/// * 账号存在：[hasMicrosoftAccount] / [hasOfflineAccount]
/// * 当前激活账号：[activeKind]
/// * 微软认证状态：[microsoftAuthenticated] —— **只能由真实 OAuth 结果写入**，
///   本类不提供任何伪造登录成功的入口（[applyMicrosoftAuthResult] 只是记录
///   调用方给的认证结果）。
/// * 地区：[regionCode] 只能来自 [detectRegion] 的真实探测结果。
class AccountStore extends ChangeNotifier {
  AccountStore({
    RegionProbe probe = const UnwiredRegionProbe(),
    bool hasMicrosoftAccount = false,
    bool hasOfflineAccount = false,
    AccountActiveKind activeKind = AccountActiveKind.none,
    bool microsoftAuthenticated = false,
    String? regionCode,
  })  : _probe = probe,
        _hasMicrosoftAccount = hasMicrosoftAccount,
        _hasOfflineAccount = hasOfflineAccount,
        _activeKind = activeKind,
        _microsoftAuthenticated = microsoftAuthenticated,
        _regionCode = regionCode;

  final RegionProbe _probe;

  bool _hasMicrosoftAccount;
  bool _hasOfflineAccount;
  AccountActiveKind _activeKind;
  bool _microsoftAuthenticated;
  String? _regionCode;

  String? _regionError;
  bool _detectingRegion = false;

  RegionProbe get probe => _probe;
  bool get hasMicrosoftAccount => _hasMicrosoftAccount;
  bool get hasOfflineAccount => _hasOfflineAccount;
  AccountActiveKind get activeKind => _activeKind;
  bool get microsoftAuthenticated => _microsoftAuthenticated;
  String? get regionCode => _regionCode;

  /// 最近一次地区检测的错误（检测失败时非空）。
  String? get regionError => _regionError;

  /// 正在检测中（UI 可以显示进度，但不会显示伪造地区）。
  bool get detectingRegion => _detectingRegion;

  AccountSnapshot get snapshot => AccountSnapshot(
        hasMicrosoftAccount: _hasMicrosoftAccount,
        hasOfflineAccount: _hasOfflineAccount,
        activeKind: _activeKind,
        microsoftAuthenticated: _microsoftAuthenticated,
        regionCode: _regionCode,
      );

  /// 切换当前激活账号。
  ///
  /// 只允许切到「本地确实存在」的账号类型，切到不存在的账号会被拒绝并留下
  /// 错误信息 —— 从不靠「切一下就有了」伪造账号。
  bool setActive(AccountActiveKind kind) {
    switch (kind) {
      case AccountActiveKind.none:
        break;
      case AccountActiveKind.microsoft:
        if (!_hasMicrosoftAccount) {
          _regionError = null;
          return _reject('本地没有已登录的微软账号，无法切换');
        }
        break;
      case AccountActiveKind.offline:
        if (!_hasOfflineAccount) {
          return _reject('本地没有离线账号，无法切换');
        }
        break;
    }
    _activeKind = kind;
    notifyListeners();
    return true;
  }

  String? _lastError;

  /// 最近一次被拒绝的账号操作原因。
  String? get lastError => _lastError;

  bool _reject(String reason) {
    _lastError = reason;
    notifyListeners();
    return false;
  }

  /// 记录一次**真实 OAuth** 的结果，并据此建立 / 撤销微软账号。
  ///
  /// 这只是结果记录入口：本类不会自己把 authenticated 置为 true。
  void applyMicrosoftAuthResult({required bool authenticated}) {
    _microsoftAuthenticated = authenticated;
    _hasMicrosoftAccount = authenticated;
    if (!authenticated && _activeKind == AccountActiveKind.microsoft) {
      _activeKind = AccountActiveKind.none;
    }
    notifyListeners();
  }

  /// 创建 / 删除离线账号（本地事实，不需要任何认证）。
  void setOfflineAccount({required bool exists}) {
    _hasOfflineAccount = exists;
    if (!exists && _activeKind == AccountActiveKind.offline) {
      _activeKind = AccountActiveKind.none;
    }
    notifyListeners();
  }

  /// 真实地区检测：调用 [RegionProbe]，失败就保持「未检测」，不猜。
  Future<String?> detectRegion() async {
    _detectingRegion = true;
    _regionError = null;
    notifyListeners();
    try {
      final String? code = await _probe.detectRegionCode();
      _regionCode = (code == null || code.trim().isEmpty)
          ? null
          : code.trim().toUpperCase();
      if (_regionCode == null) {
        _regionError = '地区检测未返回结果（${_probe.name}）';
      }
      return _regionCode;
    } catch (error) {
      _regionCode = null;
      _regionError = '地区检测失败：$error';
      return null;
    } finally {
      _detectingRegion = false;
      notifyListeners();
    }
  }
}