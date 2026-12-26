# MinecraftLauncher

下一代 Android Minecraft Java 版启动器：以 **Java 模组兼容性 > JVM 运行效率 > GPU/图形效率 > 长时稳定性 > 内存与功耗 > 下载体验 > 插件扩展 > UI 体验** 为核心优先级。

> 当前阶段：**第一阶段（项目调查、技术验证、架构设计）**。本仓库尚未包含可直接安装的 Android APK；游戏运行时、驱动注入与 Vulkan 能力均**未在本项目真机上验证**。未安装的功能不会宣称已实现。

## 第一阶段必读（总纲要求的六项输出）

1. [完整项目需求规格说明书](docs/architecture/01_REQUIREMENTS_SPECIFICATION.md)
2. [开源项目调查清单](docs/architecture/02_OPEN_SOURCE_SURVEY.md)
3. [技术架构草案](docs/architecture/03_TECHNICAL_ARCHITECTURE_DRAFT.md)
4. [核心技术风险清单](docs/architecture/04_CORE_TECHNICAL_RISKS.md)
5. [第一阶段可执行任务列表](docs/architecture/05_PHASE1_TASK_PLAN.md)
6. [需要项目发起人决定的关键事项](docs/architecture/06_KEY_DECISIONS_FOR_OWNER.md)

附：[十阶段路线图与验收门禁](docs/architecture/PHASED_ROADMAP.md) · [第一阶段本机验证报告](docs/architecture/PHASE1_VERIFICATION_REPORT.md) · [无电脑 iQOO/KernelSU/Operit 快速指南](OPERIT_QUICKSTART.md)

> 发起人设备与测试约束更新（2026-12-26）：无电脑；主力测试机在 iQOO `V2507A`（KernelSU Root + Operit）本机执行，联想小新 Pad Pro 13 无 Root；DH 修复采用**内置预装社区验证插件负载**（见 `plugin-manager/builtin-plugins/` 与 `tools/native-compat/`），不要求用户手动补库。

## 项目上下文与规则

AI 协作者开始任何工作前，依次阅读：

- `AI_CONTEXT/PROJECT_MASTER_PROMPT.md`：发起人提供的原始总纲（逐字保存）。
- `AI_CONTEXT/DEVELOPMENT_RULES.md`：证据标签、模块边界、许可证、测试与提交规则。
- `AI_CONTEXT/PROJECT_KNOWLEDGE_BASE.md`：已核实事实、上游提交基线、术语与常见误区。
- `AI_CONTEXT/CURRENT_PROGRESS.md`：当前进度、已验证/未验证清单、阻塞项。
- `AI_CONTEXT/DECISIONS.md`：架构决策记录（ADR）与待确认决策。

## 目录与模块职责

| 目录 | 职责摘要 | 第一阶段状态 |
| --- | --- | --- |
| `launcher-ui` | Flutter UI、主题 token、实例/下载/插件/监控页面；通过控制面桥接原生层 | 模块边界定义；本机 Flutter 3.0.0 待升级 |
| `runtime-manager` | 游戏会话、独立 `:game` 进程、Foreground Service、IPC、崩溃恢复、悬浮窗与输入扩展宿主 | 架构草案 |
| `jvm-engine` | JVM Runtime Manager 的 9 个子管理器、JRE 8/17/21/25、GC 能力探针、CDS/类加载与内存预算 | 架构草案 + GC 探针 PoC 已实测 |
| `graphics-engine` | 四轴图形模型（游戏图形 API / 渲染器 / OpenGL 后端 / GPU 驱动）、每实例图形配置与回退 | 架构草案 |
| `driver-manager` | 驱动导入、SHA256、ELF/16KB/依赖检查、实例绑定、快照与失败回滚、加载后验证 | 架构草案 + ELF 检查 PoC 已实测真实 Turnip 二进制 |
| `enhancement-engine` | 超分与帧生成分开建模；管线级 A 模式与捕获级 B 模式；先做分辨率缩放/空间超分 | 架构草案 |
| `system-access` | 普通/ADB/Root 独立授权、sysfs 发现、调频快照/恢复/回滚、禁止绕过温控 | 架构草案 |
| `download-manager` | Range 续传、多源镜像、SHA 校验、增量修复、非关键缺失“待修复”状态 | 架构草案 + Range/修复判定 PoC 已实测 |
| `plugin-manager` | GitHub 插件市场、Manifest、Ed25519 签名/哈希/权限门控、更新卸载与回滚；内置社区 DH 原生兼容包预装 | 架构草案 + Manifest/签名 PoC 已实测 + 社区 dhcompat 预装准备器已实测 |
| `agent-api` | 本地 HTTP/WebSocket API，仅 localhost、随机 Token、分 Agent 授权与危险确认 | 接口与安全契约定义 |
| `tests` | 单元、集成、兼容性、性能基线测试与第一阶段验证原型 | 6 组验证原型（含社区 DH 预装器与 Operit 脚本）可运行 |
| `tools` | 免电脑辅助工具：社区预装原生包准备器（`native-compat/`）、Operit/安卓原生 Shell 探针（`operit/`） | 本机测试通过；固定 commit URL 实测可下载 |

## 运行第一阶段本机验证

环境：Python 3.11+、JDK（本机用 JDK 20 验证）、OpenSSL 3 CLI（用于 Ed25519 测试签名）。

```bash
cd /storage/emulated/0/MinecraftLauncher
bash tests/run_phase1_tests.sh
```

该命令在临时目录编译 Java 测试、启动仅绑定 `127.0.0.1` 的临时 HTTP 测试服务器，执行全部 PoC 测试，并输出 `tests/phase1/reports/phase1_test_report.json`。

## 法律与商标声明

本项目与 Mojang Studios、Microsoft 无任何从属或官方合作关系。“Minecraft”及相关商标归其权利人所有。项目整体许可证已由发起人确认为 **GPL-3.0-only**（全文见根目录 `LICENSE`），并保留全部第三方版权与许可证文本（见 `docs/security/THIRD_PARTY_LICENSE_POLICY.md`；预装社区 dhcompat 二进制选用 BSD-2-Clause 许可选项并随包附带 `zstd-jni-bsd2-license.txt`）。
