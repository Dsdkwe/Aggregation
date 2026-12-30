import 'package:flutter/foundation.dart';

/// 当前激活的是哪一类账号（ROUND3 阶段 5）。
enum AccountActiveKind { none, microsoft, offline }

extension AccountActiveKindX on AccountActiveKind {
  String get label => switch (this) {
        AccountActiveKind.none => '未登录',
        AccountActiveKind.microsoft => '微软账号',
        AccountActiveKind.offline => '离线账号',
      };

  String get wireName => name;
}

/// 账号事实快照 —— 只读输入。
///
/// 三件事被刻意分开：
///   * 账号存在（[hasMicrosoftAccount] / [hasOfflineAccount]）
///   * 当前激活账号（[activeKind]）
///   * 微软认证状态（[microsoftAuthenticated]，只能来自真实 OAuth 结果）
///
/// [regionCode] 只能来自**真实网络检测**；null = 尚未检测，绝不假设。
@immutable
class AccountSnapshot {
  const AccountSnapshot({
    this.hasMicrosoftAccount = false,
    this.hasOfflineAccount = false,
    this.activeKind = AccountActiveKind.none,
    this.microsoftAuthenticated = false,
    this.regionCode,
  });

  final bool hasMicrosoftAccount;
  final bool hasOfflineAccount;
  final AccountActiveKind activeKind;
  final bool microsoftAuthenticated;
  final String? regionCode;

  AccountSnapshot copyWith({
    bool? hasMicrosoftAccount,
    bool? hasOfflineAccount,
    AccountActiveKind? activeKind,
    bool? microsoftAuthenticated,
    String? regionCode,
    bool clearRegion = false,
  }) {
    return AccountSnapshot(
      hasMicrosoftAccount: hasMicrosoftAccount ?? this.hasMicrosoftAccount,
      hasOfflineAccount: hasOfflineAccount ?? this.hasOfflineAccount,
      activeKind: activeKind ?? this.activeKind,
      microsoftAuthenticated:
          microsoftAuthenticated ?? this.microsoftAuthenticated,
      regionCode: clearRegion ? null : (regionCode ?? this.regionCode),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccountSnapshot &&
          other.hasMicrosoftAccount == hasMicrosoftAccount &&
          other.hasOfflineAccount == hasOfflineAccount &&
          other.activeKind == activeKind &&
          other.microsoftAuthenticated == microsoftAuthenticated &&
          other.regionCode == regionCode;

  @override
  int get hashCode => Object.hash(
        hasMicrosoftAccount,
        hasOfflineAccount,
        activeKind,
        microsoftAuthenticated,
        regionCode,
      );

  @override
  String toString() => 'AccountSnapshot(ms: $hasMicrosoftAccount, '
      'offline: $hasOfflineAccount, active: $activeKind, '
      'auth: $microsoftAuthenticated, region: $regionCode)';
}

/// 下载权限判定的原因码 —— 每一种都对应一条明确的说明文案。
enum DownloadAccessReason {
  microsoftAccountActive,
  inheritedFromMicrosoftAccount,
  offlineRegionAllowed,
  noActiveAccount,
  activeAccountMissing,
  microsoftNotAuthenticated,
  regionNotDetected,
  regionNotAllowed,
}

extension DownloadAccessReasonX on DownloadAccessReason {
  String get wireName => name;
}

/// 一次下载权限判定的结果：状态 + 原因说明。
@immutable
class DownloadAccessDecision {
  const DownloadAccessDecision({
    required this.allowed,
    required this.reason,
    required this.message,
  });

  final bool allowed;
  final DownloadAccessReason reason;
  final String message;

  String get stateLabel => allowed ? '允许下载' : '禁止下载';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadAccessDecision &&
          other.allowed == allowed &&
          other.reason == reason &&
          other.message == message;

  @override
  int get hashCode => Object.hash(allowed, reason, message);

  @override
  String toString() => 'DownloadAccessDecision(${stateLabel}: $message)';
}

/// 下载权限策略（ROUND3 阶段 5）—— 独立策略模块。
///
/// 规则（来自用户确认的产品规则）：
///   1. 当前使用微软账号 → 该账号已通过 OAuth 认证即可下载；
///   2. 当前使用离线账号 → 若 IP 位于允许的国外区域（真实检测，非编造）可下载；
///   3. 同时登录微软与离线账号、当前激活的是离线账号 →
///      **继承已登录微软账号提供的下载能力**（优先于 IP 判断）；
///   4. 没有任何激活账号 → 禁止。
///
/// 边界：
///   * 本模块**不发起 OAuth**，只把 [AccountSnapshot.microsoftAuthenticated]
///     当作输入事实 —— 「微软认证」与「文件下载权限」不混为一谈。
///   * 本模块**不检测 IP，也不缓存任何猜测的地区**：regionCode 为 null 时
///     一律拒绝并说明「地区尚未检测」。
class DownloadAccessPolicy {
  const DownloadAccessPolicy();

  /// 「允许的国外区域」判定：有地区码且不是中国大陆（CN）。
  static bool isOutsideMainlandChina(String? regionCode) {
    final String code = (regionCode ?? '').trim().toUpperCase();
    return code.isNotEmpty && code != 'CN';
  }

  DownloadAccessDecision evaluate(AccountSnapshot snapshot) {
    switch (snapshot.activeKind) {
      case AccountActiveKind.none:
        return const DownloadAccessDecision(
          allowed: false,
          reason: DownloadAccessReason.noActiveAccount,
          message: '当前没有激活账号：请先登录微软账号或创建离线账号',
        );

      case AccountActiveKind.microsoft:
        if (!snapshot.hasMicrosoftAccount) {
          return const DownloadAccessDecision(
            allowed: false,
            reason: DownloadAccessReason.activeAccountMissing,
            message: '当前激活的是微软账号，但本地没有已登录的微软账号',
          );
        }
        if (!snapshot.microsoftAuthenticated) {
          return const DownloadAccessDecision(
            allowed: false,
            reason: DownloadAccessReason.microsoftNotAuthenticated,
            message: '微软账号尚未完成 OAuth 认证，不能下载',
          );
        }
        return const DownloadAccessDecision(
          allowed: true,
          reason: DownloadAccessReason.microsoftAccountActive,
          message: '当前使用已认证的微软账号，可以使用下载',
        );

      case AccountActiveKind.offline:
        if (!snapshot.hasOfflineAccount) {
          return const DownloadAccessDecision(
            allowed: false,
            reason: DownloadAccessReason.activeAccountMissing,
            message: '当前激活的是离线账号，但本地没有已创建的离线账号',
          );
        }
        // 规则 3：当前用离线账号，但本地已有且已认证的微软账号 → 继承能力。
        if (snapshot.hasMicrosoftAccount && snapshot.microsoftAuthenticated) {
          return const DownloadAccessDecision(
            allowed: true,
            reason: DownloadAccessReason.inheritedFromMicrosoftAccount,
            message: '当前使用离线账号，继承已登录且已认证的微软账号的下载能力',
          );
        }
        final String? region = snapshot.regionCode;
        if (region == null || region.trim().isEmpty) {
          return const DownloadAccessDecision(
            allowed: false,
            reason: DownloadAccessReason.regionNotDetected,
            message: '当前使用离线账号，网络地区尚未检测：无法判断是否处于允许的国外区域',
          );
        }
        final String code = region.trim().toUpperCase();
        if (isOutsideMainlandChina(code)) {
          return DownloadAccessDecision(
            allowed: true,
            reason: DownloadAccessReason.offlineRegionAllowed,
            message: '当前使用离线账号，检测到的地区为 $code（属于允许的国外区域）',
          );
        }
        return DownloadAccessDecision(
          allowed: false,
          reason: DownloadAccessReason.regionNotAllowed,
          message: '当前使用离线账号，检测到的地区为 $code（不在允许的国外区域）',
        );
    }
  }
}
