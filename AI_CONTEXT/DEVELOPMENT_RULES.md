# 开发规则（DEVELOPMENT_RULES）

本文件约束所有人类与 AI 协作者。任何后续会话开始编码前必须先阅读本文件与 `CURRENT_PROGRESS.md`、`DECISIONS.md`。

## 1. 证据标签（禁止把设想写成事实）

所有进度、功能清单、性能结论、文档声明必须使用以下标签之一：

| 标签 | 含义 | 允许的依据 |
| --- | --- | --- |
| `[已验证-本机]` | 在当前构建/测试环境实际执行并通过 | 测试日志、命令退出码、测试报告 JSON |
| `[已验证-上游源码]` | 阅读指定 commit 的上游源码确认 | 仓库 URL + commit SHA + 文件路径/符号 |
| `[已验证-官方文档]` | 由官方文档、官方版本元数据确认 | Mojang、Android Developers、OpenJDK、Mesa 官方链接 |
| `[待验证-真机]` | 必须在 Android 真机（或指定模拟器）验证 | 明确的验证步骤与验收标准 |
| `[待验证-分析]` | 基于架构推断，尚未实验 | 写出假设与证伪方法 |
| `[已否决]` | 经验证或官方事实否定 | 失败日志或来源 |

禁止出现“ZGC 已支持”“PanVK 通用可用”“B 模式兼容所有游戏”“Service 永久保活”等未经标签限定或未经实测的表述。

## 2. 工作节奏与代码边界

1. 严格按总纲十阶段推进；当前为第一阶段，**不提前生成整套项目业务代码**。
2. 第一阶段只允许：目录/治理文档、领域契约草案、架构与风险文档、以及 `tests/phase1/` 下可独立测试的小型技术验证原型（PoC）。
3. 进入编码阶段后，每个 PR/提交必须：
   - 聚焦一个模块、一个可验证目标；
   - 同时提交或更新对应自动化测试；
   - 本机可运行的测试必须通过；本机缺环境（Android SDK、真机、特定 GPU）时必须显式写明“本机未验证”并给出验证步骤；
   - 不得一次性生成数百/上千行未运行过的代码。
4. 未经验证不得把上游文档中的宣传能力直接标记为本项目能力（例如 FCL 支持某渲染器，不等于我们集成后未改一行就能稳定运行）。

## 3. 模块依赖方向（禁止循环依赖、禁止 UI 反向渗透底层）

```text
launcher-ui (Flutter)
   │  仅通过版本化 Control API（MethodChannel/EventChannel 或本地 IPC 协议）
   ▼
runtime-manager ──► jvm-engine / graphics-engine / driver-manager
   │                    │                    │             │
   ▼                    ▼                    ▼             ▼
enhancement-engine ◄───┘             system-access ◄────────┘
download-manager ◄── 独立存储/校验契约（不依赖 UI）
plugin-manager   ──► 插件注册表（被各 engine 消费接口，不反向依赖具体 UI）
agent-api        ──► 调用应用层用例接口（AuthZ + 用户确认），不得直接拼 shell/改文件
```

- `launcher-ui` 不包含 JVM 参数拼接、ELF 解析、sysfs 写入、Vulkan 实例创建、SHA 校验等业务逻辑。
- UI 组件只消费不可变 `ViewState` 与领域 ViewModel/UseCase 接口，视觉主题通过 Design Tokens（间距、圆角、颜色、字体、动画时长、材质模糊开关）切换。
- 游戏画面与输入路径**不经过 Flutter MethodChannel**：MethodChannel 仅用于低频控制命令与状态事件（启动、停止、切配置、读监控快照），触控/鼠标/手柄事件必须走原生游戏进程内输入管线。
- 领域契约跨进程传递时必须版本化（`protocolVersion`）并做未知字段忽略/兼容测试。

## 4. 许可证与第三方合规红线

- 项目整体开源许可证推荐 **GPL-3.0-only**（待发起人最终确认）。若复制/修改 FCL、ZL2、HMCL 代码，衍生文件必须保留原版权头并按 GPL-3.0 开源对应组合。
- **ZL2 特别条款**：凡包含 ZL2 衍生代码的修改版发行，不得包含 `ZalithLauncher` 或 `ZL` 字样名称，启动页/主界面须醒目标注“非官方修改版”，不得移除版权声明；**严禁复制或捆绑 ZL2 专有的《用户协议》《隐私政策》**。
- **Amethyst / Pojav（LGPL-3.0）**：优先作为独立动态链接/独立进程运行时组件集成，保持其可替换性并提供对应源码与许可证；若静态合并修改代码则按 LGPL-3.0 要求履行义务。注意 Pojav 历史分支许可证不同，引入旧 commit 代码前必须核对该 commit 的 LICENSE。
- **MobileGlues（LGPL-2.1）**：作为独立 `.so`/AAR 动态链接，不静态并入自有闭源核心（若项目整体 GPL 则同样遵循组合条款），保留可替换驱动实现机制。
- **OpenJDK（GPL-2.0 with Classpath Exception）**：保留 `LICENSE`/`ASSEMBLY_EXCEPTION`；运行时 tar 包内不得混入来源不明的二进制补丁。
- **libadrenotools（BSD-2-Clause）**：保留版权头；注意其 `linkernsbypass` 子模块独立许可证文件也必须一并收集。
- **模组不二次分发**：Axiom（All Rights Reserved/EULA）等闭源/限制性许可模组，插件市场与启动器**不得提供安装包直链盗链或重打包下载**；只允许用户从官方来源获取后由本地兼容性元数据识别和配置。ZSTD 网络压缩类模组若含 AGPL（如 ZSTD Compresser）须单独提示许可证。
- 每个引入的第三方组件在 `docs/security/THIRD_PARTY_LICENSE_POLICY.md` 登记：名称、版本/commit、来源 URL、SPDX 许可证、使用方式（静态/动态/独立进程/仅参考思想）、声明文件位置。

## 5. 安全与系统底线

- **热保护**：任何调频、超频、驱动 turbo 配置不得关闭/修改 thermal daemon、热区阈值、厂商温控策略或绕过温控；sysfs 修改必须先保存原值、范围校验、原子日志、退出/崩溃恢复。`adrenotools_set_turbo` 官方注释也明确说明 thermal constraints 仍然生效，不得将其宣传为“解除温控”。
- **16KB 页面**：所有自有 C/C++ 库以 NDK r28+（或显式 `-Wl,-z,max-page-size=16384`）构建，CI 检查 `PT_LOAD` 对齐与 `getpagesize()`/`sysconf(_SC_PAGESIZE)` 动态页大小，禁止硬编码 `4096`。
- **驱动与插件**：文件必须放在应用内部私有目录（不可放 `/sdcard`）；导入前 SHA256、ELF ABI/依赖/页对齐检查；native 插件与含原生代码 APK 必须有签名与信任策略（参考 VPL 的 fail-closed + 加载前复查模式）。
- **Agent API**：仅绑定 `127.0.0.1` / `::1`（禁止 `0.0.0.0`）；随机 Token、按 Agent 独立作用域授权、危险操作一次性用户确认、可随时撤销；禁止开放任意文件系统路径接口。
- **下载**：任何镜像源（含 GitHub 镜像站）都不自动可信；哈希优先取官方元数据，落盘后生成并锁定 SHA-256 清单；ZIP/整合包解压必须防路径穿越（`../`）与符号链接逃逸。

## 6. 测试与性能结论规范

- 单测：纯逻辑（内存预算、GC 参数候选与证据解析、安全区域几何、ELF 解析、Range 状态机、Manifest/权限）必须覆盖正常与反例。
- 集成测试：下载用本地可控 Range 故障服务器测试断流、不支持 Range、错误 Content-Range、哈希损坏；驱动回滚测试模拟崩溃与超时。
- 真机测试矩阵：至少覆盖 Adreno（高通）与 Mali（联发科/三星等）两类 GPU、4KB 与 16KB 页大小、Android 10~16 代表机型（具体机型由测试条件决定并记录 SoC、内核页大小、系统版本、ROM、驱动版本）。
- 性能报告必须写明：版本 JSON commit、模组列表及哈希、JVM 参数、渲染器/驱动配置、分辨率/缩放比例、冷却/环境温度、测试时长（建议 ≥20 分钟长稳测试单独跑）、冷启动/热启动区分。
- FPS 指标定义：平均 FPS = 总渲染帧数 / 总渲染时长；1% Low FPS = 最慢 1% 帧时间的平均帧时长换算出的 FPS（同时保留帧时间 P50/P95/P99）；**超分不改变模拟 tick，帧生成产生的是显示帧，不得写成游戏模拟 FPS**。区分“真实渲染 FPS”和“插帧输出 FPS”两列。

## 7. 文档与 Git 约定

- 提交信息使用 Conventional Commits：`docs(scope): ...`、`test(jvm): ...`、`feat(runtime): ...`。
- 修改架构决策时同步更新 `DECISIONS.md`（新增 ADR 或标记 Superseded，不悄悄删历史）。
- 每次结束开发会话前更新 `CURRENT_PROGRESS.md`：完成了什么、跑了哪些测试（精确命令与结果）、哪些未验证、下一步最小任务。
