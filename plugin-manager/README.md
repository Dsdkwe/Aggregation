# `plugin-manager` — 插件生命周期、信任链与 GitHub 市场

当前状态：Manifest、SHA-256、Ed25519 签名（OpenSSL 真签验）、权限分级门控、BANNED 优先与加载前复检/回滚核心规则已在 `tests/phase1/plugin` 完成 PoC。市场网络客户端与 APK 插件加载未实现（计划第八阶段）。

## 职责
- 7 类插件注册与管理：`DRIVER`、`RENDERER`、`UPSCALE`、`FRAMEGEN`、`LWJGL_PATCH`、`MOD_COMPAT`、`OVERLAY_OR_OTHER`（含 Bongo Cat 与鼠标指针插件包规范）。
- Manifest 校验：必含版本、作者、许可证（SPDX）、支持 MC 版本、Loader、依赖、GPU/驱动兼容性、ABI、SHA-256、数字签名（Ed25519）与所需权限（加 `id`/`type`/`entry` 等基础字段）。
- 信任与签名链：Ed25519 签名覆盖规范化 Manifest（含 payload `sha256`）防“只签文件不签权限”；签名市场索引 `sequence` 防回滚；**封禁列表 `BANNED` 优先于一切用户确认**；未知作者公钥须用户核对指纹确认；**GitHub 来源不自动可信**。
- 权限分级与门控：低/中/高危权限分级，新增高危权限必须重新用户确认；加载 native 库或 javaagent 前立即重算哈希与复检信任快照（防 TOCTOU）。
- 安装、更新、卸载、依赖解析与回滚：staging 目录校验 → 不可变版本目录 → 原子切换 active 指针并保留 `previous`；DFS 检测循环依赖与版本区间交集；运行期异常自动回滚上一版本或熔断禁用。卸载绝不删除用户存档。
- 模组兼容专项：Create/Flywheel、Valkyrien Skies 前置与物理约束、Axiom 原生库 glibc/bionic 兼容提示（**不重分发 Axiom 包**）、**DH（Distant Horizons）内置预装社区 `zstd-jni-dhcompat` 原生负载**（锁定清单见 `builtin-plugins/dh-zstd-dhcompat.lock.json`，不安装共享密码外部 APK，不需要 Root）与 SQLite `dh_sqlite` 版本分流。

## 边界
- 对 APK native 插件第二阶段评估 VPL（LGPL-3.0）动态集成或证书链模型借鉴；资源/文件型插件用自有 Ed25519 模型。
- 向 UI 提供不可变插件详情/风险 `ViewState`，不直接弹 Flutter 对话框。
- 详细设计：[`docs/plugins/PLUGIN_SYSTEM_AND_MARKET_DESIGN.md`](../docs/plugins/PLUGIN_SYSTEM_AND_MARKET_DESIGN.md)、`REQ-PLG-01..06`。
