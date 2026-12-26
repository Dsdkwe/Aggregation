# `docs/requirements` 目录说明

正式《项目需求规格说明书（SRS）》位于 [`../architecture/01_REQUIREMENTS_SPECIFICATION.md`](../architecture/01_REQUIREMENTS_SPECIFICATION.md)（对应发起人要求的六项核心交付物第 1 项，集中放在 `docs/architecture` 便于评审）。

本目录仅存放后续迭代的需求追溯与变更材料（当前第一阶段基线见下表），避免同一需求维护两份正文导致漂移。

## 需求 → 模块 / 专题设计 / 验证载体追溯（摘要）

| 需求域 | SRS 主 ID | 负责根模块 | 详细专题设计 | 第一阶段验证载体 / 状态 |
| --- | --- | --- | --- | --- |
| 基础与账号版本 | `REQ-BASE-*` | 实例/版本域（第二阶段建立 `game-catalog` 领域契约，初期由 `runtime-manager` 应用层承载） | `03_TECHNICAL_ARCHITECTURE_DRAFT.md`、JRE 运行时设计 | 未编码（Phase 2） |
| UI 与主题/液态玻璃 | `REQ-UI-01..04` | `launcher-ui` | `03` 文档 UI 节、ADR-0002 | 未编码（T-18 定 Token） |
| 安全区域与 F3 | `REQ-SAFE-01..05` | `graphics-engine`（计算）、`runtime-manager`（原生容器） | `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md` | `tests/phase1/safe_area` 本机 PoC；真机 T-15 待验证 |
| 生命周期 A/B | `REQ-LC-01..06` | `runtime-manager` | `docs/runtime/PROCESS_AND_LIFECYCLE.md` | 真机 T-12 待验证 |
| JVM 9 子管理器 | `REQ-JVM-01..11` | `jvm-engine` | `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md` | `tests/phase1/jvm_probe` 本机 JDK 20 PoC；Android JRE 真机 T-13 待验证 |
| 图形四轴与 Vulkan | `REQ-GFX-01..07` | `graphics-engine` | `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`、`docs/vulkan/VULKAN_CAPABILITY_MODEL.md` | 真机 Vulkan 探针 T-14 待验证 |
| 驱动管理 | `REQ-DRV-01..06` | `driver-manager` | `docs/drivers/DRIVER_MANAGER_DESIGN.md` | `tests/phase1/elf_check` 本机 PoC（含真实 Turnip 4KB 检出）；真机加载 T-14 |
| 超分与帧生成 | `REQ-ENH-01..06` | `enhancement-engine` | `docs/graphics/UPSCALE_AND_FRAMEGEN_DESIGN.md` | 仅设计契约（Phase 7） |
| ADB/Root 系统访问 | `REQ-SYS-01..04` | `system-access` | `docs/security/SYSTEM_ACCESS_AND_SECURITY_MODEL.md` | 仅设计契约（Phase 6） |
| 下载与待修复 | `REQ-DL-01..06` | `download-manager` | `03` 文档 §3.7、`tests/phase1/download` | `tests/phase1/download` 本机 PoC；真实源基准 T-16 |
| 插件市场与安全 | `REQ-PLG-01..06` | `plugin-manager` | `docs/plugins/PLUGIN_SYSTEM_AND_MARKET_DESIGN.md` | `tests/phase1/plugin` OpenSSL 真签验 PoC |
| 悬浮窗与输入扩展 | `REQ-OVR-01..04` | `runtime-manager`（宿主）+ 插件 | `docs/runtime/OVERLAY_AND_INPUT_EXTENSIONS.md` | 仅设计契约（Phase 8） |
| AI Agent API | `REQ-API-01/02` | `agent-api` | `docs/security/AGENT_API_SECURITY_SPEC.md` | 仅安全契约（Phase 9） |
| 性能与兼容矩阵 | `REQ-TST-01/02` | 全引擎 + 测试 | `docs/performance/PERFORMANCE_METRICS_SPEC.md` | 规范已定义，真机矩阵待设备 |
