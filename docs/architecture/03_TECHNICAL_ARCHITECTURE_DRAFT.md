# 3. 技术架构草案（Architecture Draft）

版本：v0.1（第一阶段草案，非已完成实现）　对应需求：见 `01_REQUIREMENTS_SPECIFICATION.md`

---

## 3.1 设计主线：把“稳定的会话与策略”放在 JVM 之上，把“游戏原生运行时”隔离在独立进程

现有开源方案的两个共性痛点：

1. **全局静态状态 + UI/进程耦合**：FCL `JVMActivity.setFCLBridge(static)`、ZL2 把 `:jvm` 与 `:game` 当互斥进程并在安装器前强杀其它非主进程、Pojav/Amethyst 全局 `LauncherPreferences`。一旦 UI 释放、旋转、重连或进程被回收，容易出现状态错乱与跨进程静态引用丢失。
2. **运行参数与底层加载链耦合在字符串和系统环境变量里**：JVM 参数、渲染器环境变量、`LD_LIBRARY_PATH`、`DRIVER_PATH`、`options.txt`、FML 配置分别在不同模块拼装，出了黑屏/崩溃很难追溯“到底哪个环节生效了”。

我们的解法是：

- 所有启动输入收敛为一个**不可变、版本化、带 SHA-256 的 `LaunchPlan` 文档**（JSON 文件落盘 + 文件路径/哈希通过 IPC 传递，避免 Binder `TransactionTooLargeException`），记录每一步实际生效的参数与配置来源。
- 所有危险的、会 crash 或死锁 native 进程的操作（JVM 运行、自定义驱动/Vulkan 探针、ModLoader 安装器）放到**独立进程**执行。
- 领域管理器都是纯逻辑可测类（输入不可变配置与探针快照 → 输出计划/判定），Android 适配层只负责调系统 API 与落盘。

---

## 3.2 进程拓扑与物理部署

```text
┌──────────────────────────── Android 应用包（单一 applicationId，默认 GPL-3.0-only） ───────────────────────────┐
│                                                                                                             │
│  ┌─ :launcher（默认主进程，普通 App UID） ──────────────────┐                                               │
│  │ FlutterActivity（Flutter UI / 主题 Token）              │                                               │
│  │ UiSessionClient（重连协调器，只持轻量 IPC 句柄）         │                                               │
│  │ LauncherAgentService（可选 FGS：仅当用户开启 Agent API） │                                               │
│  │ DownloadOrchestrator（下载队列、镜像选择、SHA 校验）    │                                               │
│  └───────────────────────┬─────────────────────────────────┘                                               │
│                          │ Binder AIDL（oneway 命令 + 回调）/ LocalSocket 备选                             │
│  ┌─ :game（游戏会话进程，同 App UID，非 isolatedProcess） ──▼──────────────────────────────────────────────┐  │
│  │ GameHostActivity（原生游戏容器：TextureView / SurfaceView，安全视口 letterbox，原生输入分发）           │  │
│  │ GameSessionService（FGS，START_NOT_STICKY，specialUse；权威会话状态机 SessionRuntimeManager）           │  │
│  │ OverlayHost（游戏内性能菜单、Bongo Cat、软件指针层）                                                  │  │
│  │ JvmBridge（JNI dlopen libjli.so → JLI_Launch；退出码/信号监控；进程随游戏结束而销毁）                  │  │
│  │ NativeGraphicsBridge（GL/渲染器参数注入、驱动 linkerhook 状态读取、可选增强帧钩子）                    │  │
│  │ IPC 服务端：校验调用方 UID == 本应用 UID + 会话 launchId/nonce                                        │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                             │
│  ┌─ :probe（短寿命探针进程，同 App UID、exported=false）──┐  ┌─ :tooljvm（安装器 JVM 工具进程）────────────┐  │
│  │ Driver/Vulkan 能力探针（崩溃不波及 UI 与游戏）        │  │ ModLoader 安装器、无界面 Java 工具          │  │
│  │ 完成后写结果文件并结束进程；超时直接 am force/ kill    │  │ 目标实例目录加 FileChannel.lock            │  │
│  └──────────────────────────────────────────────────────┘  └─────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 3.2.1 关键决策理由

1. **`GameSessionService` 放在 `:game` 进程，而不是另开 `:runtime` 进程**：
   - JVM 活在 `:game`；若 Runtime Manager 放在第三个独立进程，它只是通过 socket 观察 JVM 进程死活，多一份跨进程状态同步和“孤儿管理器”问题，并不会让 JVM 更难被杀。
   - 放在 `:game` 后，模式 A 释放主 UI 时 `:game` 自带前台服务、会话状态机与悬浮窗，**管理逻辑仍在工作**，满足总纲“Runtime Manager 继续工作”；`:game` 若被系统杀死，会话状态随之终结，重启 UI 后从持久化会话记录看到明确终结原因，绝不会误以为“游戏还活着”。
2. **`:probe` 必须用普通 App UID，不开 `android:isolatedProcess="true"`**：
   - `isolatedProcess` 使用特殊 isolated UID，默认**读不到 `/data/user/0/<pkg>/files` 下的自定义驱动 `.so`**，也受更严格 SELinux 限制，会导致“探针测不出来/加载失败，但游戏里同 UID 能加载”的误判。
   - 普通 App UID 的私有 `:probe` 进程与游戏进程拥有相同文件和 SELinux 域权限，同时进程地址空间独立——坏驱动导致的 SIGSEGV、linker namespace 崩溃、死锁超时都只会杀掉 `:probe`。
3. **一个进程只运行一个游戏 JVM**：
   - `JLI_Launch` 在当前进程内初始化 HotSpot 和大量 native 库；`DestroyJavaVM` 不会把 Android linker namespace、GLFW/SDL、驱动 hook 还原到刚出生的干净状态。退出游戏后 `:game` 整体退出，下次启动由系统新建干净进程（记录 PID 递增验证）。
4. **安装器 `:tooljvm` 与 `:game` 不强杀互斥**：
   - 不沿用 ZL2 安装器前强杀 `:game` 的策略。安装器修改某实例文件时，持有**该实例目录的排他文件锁**；若该实例游戏正在运行，则拒绝原地写关键库并提示“请先退出正在使用该实例的游戏”，但**允许其它实例正常游戏**。
5. **Agent API 常驻与模式 A 的关系**：
   - 默认 Agent API 关闭。用户手动开启“允许本地 AI 控制”时，启动 `LauncherAgentService` 前台服务，用户明白此时主进程保留轻量服务用于响应本机请求；游戏本体仍在 `:game`。关闭 Agent API 时立即停止服务并关闭端口，不影响模式 A 释放主 UI 的内存收益。

---

## 3.3 IPC、状态同步与 `LaunchPlan`

### 3.3.1 接口边界（领域接口与 Android 传输解耦）

在 Kotlin 纯逻辑层定义 `SessionTransport` 接口（宿主 JVM 单测用 `InMemorySessionTransport` 测试状态机，真机用 Binder AIDL 实现）：

- **客户端 → `:game` 会话服务**：
  - `startSession(launchPlanFile: String, expectedSha256: String, launchId: String): StartSessionAck`（幂等：同 `launchId` 返回已有会话状态）
  - `stopSession(sessionId: String, graceful: Boolean, reason: String)`
  - `updateOverlayConfig(sessionId: String, config: OverlayConfig)` / `updateSafeAreaPreview(...)`（仅在不中断渲染的安全参数时热更新）
  - `selectDriverAndRelaunch(...)` 不允许热替换正在运行 JVM 的驱动（驱动 namespace 在加载后固定）→ 必须走停止并新开会话流程。
- **`:game` → 主 UI / Agent**：
  - 状态流（`Flow` / AIDL callback / 轮询降级）：`SessionSnapshot`（状态枚举、阶段、PID、启动耗时节点、实际生效图形后端、实际驱动描述与 UUID、JVM 堆/GC 摘要、真实渲染 FPS 与显示输出 FPS、内存/温度可读指标、错误码）。
  - 心跳：客户端断开仅移除订阅者，**绝不在 Binder linkToDeath 或主 UI 死亡时自动杀掉 `:game`**；只有显式 `stopSession` 或用户设置“退出启动器时同时结束游戏”才终止游戏。

### 3.3.2 会话状态机

```text
CREATED ─► PREPARING_FILES ─► VERIFYING_ENV ─► PROBING_GRAPHICS (可跳过缓存命中)
   ▲             │                    │                 │
   │             ▼                    ▼                 ▼
   │         FAILED (带阶段错误)    BLOCKED (关键文件缺/配置不兼容)   FALLING_BACK (非强制模式按链回退)
   │
   └─ STARTING_JVM ─► CREATING_SURFACE ─► RENDERING_FIRST_FRAME ─► RUNNING_IN_GAME / RUNNING_MENU
                                                │                         │
                                                ▼                         ├─ USER_QUIT ─► STOPPING ─► EXITED
                                           CRASHED (信号/退出码/tombstone) ├─ UI_RELEASED (模式 A 的子状态标记，非游戏退出)
                                                                        └─ OOM_OR_LMK_KILLED (系统回收推断)
```

- `UI_RELEASED` 在模型中是**主 UI 附着状态**（`uiAttachment: ATTACHED / RELEASED / BACKGROUND_ATTACHED`），与游戏会话生命周期状态**正交**，避免模式 A 切模式 B 时污染游戏状态机。

### 3.3.3 `LaunchPlan` 最小结构（契约草案）

```json
{
  "schemaVersion": 1,
  "launchId": "01J...ULID",
  "instanceId": "inst-...",
  "createdAtEpochMs": 1798272000000,
  "java": {
    "runtimeId": "jre25-aarch64-...",
    "javaHome": "<abs path>",
    "vmArgs": ["-Xms1024M", "-Xmx4096M", "-XX:+UseG1GC"],
    "moduleOpens": ["--add-opens=..."],
    "classpathSha256": "..."
  },
  "graphics": {
    "gameGraphicsApi": "OpenGL",
    "rendererImplementation": "vanilla-or-loader-specified",
    "openGlBackend": "mobileglues",
    "preferencesMode": "AUTO",
    "optionsTxtOverrides": {"preferredGraphicsBackend": "opengl"},
    "env": {"...": "..."}
  },
  "driver": {"bindingId": "...", "kind": "system|turnip|panvk|plugin", "librarySha256": "..."},
  "safeArea": {"viewportRectPx": [24, 28, 2340, 1080], "inputTransformVersion": 1},
  "rollbackSnapshotId": "snap-..."
}
```

`optionsTxtOverrides` 是**写入实例 `options.txt` 的建议值**，同时通过 `NativeGraphicsBridge`/启动后 F3 `backend_name`（可用日志、渲染器桥事件或可选的 F3 文本抓取辅助）核对**游戏实际使用的后端**。当 Mojang 官方因崩溃自动回退 `preferredGraphicsBackend` 时，UI 显示回退事件。

---

## 3.4 根目录模块与内部子结构规划

下列目录本阶段只建立 `README.md` 职责边界（用户明确要求第一阶段不要生成整套代码）；第二阶段开始按下表落地 Gradle/CMake 子模块。

| 根目录 | 规划构建形态（进入编码阶段时） | 内部组件映射 | 对外主接口（概念） |
| --- | --- | --- | --- |
| `launcher-ui` | Flutter 项目（`pubspec.yaml`）+ Android host 薄壳 | `app/`、`design_tokens/`、`theme/`（`basic` 与未来 `liquid_glass`）、`features/{instances,drivers,downloads,plugins,monitor,settings}`、`bridge/control_api.dart` | 仅调用 Kotlin `ControlApi`，渲染 `ViewState` |
| `runtime-manager` | Kotlin Android library + native C/C++ CMake 子模块 | `SessionRuntimeManager`、`ProcessLifecycleController`、`SessionIpc`（AIDL）、`CrashBundleCollector`、`OverlayHost`、`InputEventRouter`（含 Bongo Cat/指针事件分流）、`StateJournal` | `startSession/stopSession/observeSession` |
| `jvm-engine` | Kotlin JVM/Android library（核心纯 JVM 可测） | `RuntimeManager`、`MemoryManager`、`GCManager`、`JITManager`、`ThreadScheduler`、`ClassLoaderManager`（领域类加载与 CDS 规划，非 Java `ClassLoader` 重造轮子）、`JvmLifecycleManager`、`RuntimeMonitor`、`JvmCompatibilityChecker` | `inspectRuntime()`、`buildJavaSpec(profile)`、`probeCapabilities(javaBin)` |
| `graphics-engine` | Kotlin library + C++ Vulkan/GLES 探针与呈现桥 | `GraphicsRuntimeManager`（四轴策略与回退器）、Vulkan 各子管理器（Instance/PhysicalDevice/Feature/Extension/Surface/Memory/Pipeline/Shader/DriverBackend/Fallback）、`SafeAreaCalculator`（由本阶段 Java PoC 演进） | `resolveGraphicsPlan(...)`、`probeCapabilities(binding)`、`computeSafeViewport(...)` |
| `driver-manager` | Kotlin library + C++ ELF/namespace 校验辅助 | `DriverPackageInspector`、`DriverRepository`、`InstanceDriverBinder`、`DriverLoadVerifier`、`DriverSnapshotStore`（导入/绑定/回滚）、`DriverPluginBackend`（后阶段 SPI） | `importPackage`、`preflight`、`bindToInstance`、`verifyAndCommit`、`rollback` |
| `enhancement-engine` | Kotlin + C++ Shader/Vulkan/GLES pass 模块 | `UpscaleEngine`（spatial/temporal/shader/AI-capability-gated）、`FrameGenEngine`（motion/screen-space，独立开关）、`PipelineModeAAdapter`、`SurfaceCaptureModeBAdapter`、`EnhancementTelemetry` | `configureUpscale(...)`、`configureFrameGen(...)` 分离调用 |
| `system-access` | Kotlin library（无 Root 也可单测解析器） | `AccessChannel`（`NormalChannel`、`AdbChannel`、`RootChannel` 独立授权状态）、`SysfsDiscovery`、`SoCBackend`（Qualcomm/MTK/Samsung/Tensor/Generic）、`TelemetryCollector`、`FrequencyController`（七步门禁+回滚日志） | `capabilities()`、`applyProfile()`（返回事务句柄）、`restoreAll()` |
| `download-manager` | Kotlin library（优先合规复用 FCLCore 下载基础 + 自有外层） | `RangeProber`、`ChunkDownloader`、`DynamicConcurrencyController`、`MirrorRouter`、`HashVerifier`、`InstanceRepairPlanner`、`PendingRepairRegistry` | `enqueueDownload`、`planRepair`、`executeRepair` |
| `plugin-manager` | Kotlin library + 可选 VPL 集成（APK native 插件） | `ManifestValidator`、`SignatureVerifier`（Ed25519）、`TrustStore`、`PermissionGate`、`DependencyResolver`、`PluginLifecycleManager`（staging/原子激活/回滚）、`MarketIndexClient` | `verifyCandidate`、`install`、`update`、`uninstall`、`rollbackPlugin` |
| `agent-api` | Kotlin library（内嵌轻量 HTTP/WebSocket 服务器，选型后固定版本） | `LoopbackServer`（只绑 `127.0.0.1`/`::1`）、`TokenVault`（Keystore）、`AgentGrantStore`、`ScopeAuthorizer`、`ConfirmationBroker`（UI 确认票据）、`ApiAuditLog`、路由到应用层 UseCase | 7 个 REST 端点 + 事件 WebSocket；无任意文件接口 |

---

## 3.5 JVM 引擎架构要点

详细设计与公式见 `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md`。核心原则摘要：

- **能力模型（Capability）与配置预设（Profile）分离**：`GCManager` 先问 `probeCapabilities(javaBinary)` 得到 `{g1: true, parallel: true, zgc: false, generationalZgc: false}`，再让配置层决定可用下拉项。UI 只显示探针支持的结果。
- **内存预算**：根据 `MemAvailable`、cgroup `memory.max` 和已知 native/图形开销计算 `heapMaxRecommended`，默认给 native code、线程栈、LWJGL 缓冲、音频、驱动和增强器留出固定+动态余量；高级用户手动调大 `-Xmx` 时显示预估超配风险而非简单禁止。
- **兼容护栏**：`JvmCompatibilityChecker` 合并冲突参数（`-Xmx` 取唯一值、移除重复 GC 开关、防止 `-client`/`-server` 误用、检查 `--add-opens` 合法性），对 Forge/Fabric/NeoForge/Quilt 已知必需参数做显式标记（区分“loader 强依赖，不可删”与“用户可选优化”）。

---

## 3.6 图形与驱动架构要点

详细方案见 `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`、`docs/vulkan/VULKAN_CAPABILITY_MODEL.md`、`docs/drivers/DRIVER_MANAGER_DESIGN.md`。

- **四轴正交配置**：`GameGraphicsApi` × `RendererImplementation` × `OpenGlBackend` × `GpuDriverBinding`，`AUTO` 与 `NATIVE_VULKAN_FIRST` 等策略只是输入，最终产出一条显式候选链与每次回退原因。
- **官方原生 Vulkan Passthrough 边界**：游戏自己调用 Vulkan loader 创建 `VkInstance`、选物理设备、建 swapchain。启动器驱动注入只需保证**游戏进程内的 Vulkan loader 在解析底层厂商 ICD 时加载目标驱动**，并提供正确的 `VK_KHR_android_surface`/`vkCreateAndroidSurfaceKHR` 环境（LWJGL GLFW 桥/Surface 支持）。启动器自己的 `VulkanEngine` 负责预检探针与增强后处理，不伪造游戏渲染器。
- **驱动静态预检 + 动态验证闭环**：ELF/16KB/`DT_NEEDED`/SHA-256 只是静态门槛；最终生效证据来自隔离 `:probe` 或 `:game` 早期 native 回调：`driverLoadState == 1` + `VkPhysicalDeviceProperties` 的 `vendorID`/`deviceName`/`driverUUID` 匹配预期驱动类型。
- **配置快照事务**：`lastKnownGood` 不可变；修改驱动/图形组合时先生成 `candidate` 快照与 `pendingVerification=true`，启动游戏成功达到“首帧渲染且稳定运行 N 秒（默认 30 秒，可配置）”后才提升为 `lastKnownGood`；启动崩溃/超时/黑屏自动回滚。

---

## 3.7 下载系统架构要点

- **分层**：`HttpTransport`（支持代理、超时、连接复用、自定义 Header）→ `RangeCapabilityProbe`（1 字节 Range + `Content-Range` 校验）→ `SegmentPlanner`（大文件分块、小文件整流）→ `SegmentExecutor`（动态并发与退避）→ `IntegrityVerifier`（流式 SHA-1/SHA-256）→ `AtomicFilePublisher`（同文件系统内 rename）。
- **状态落盘**：每个在途任务维护 `<filename>.part` + `<filename>.part.json`（记录 `totalSize`、`etag`/`lastModified`、已完成块区间列表、源 URL 模板标识、`lastVerified`）。崩溃恢复时只信任已完成块位图 + 文件长度，并在合并后做整文件哈希兜底。
- **镜像与哈希**：元数据（version JSON、资产索引）优先从 Mojang 官方源或可信镜像获取并固定哈希；库/资产内容可并发从多镜像分块下载（同一哈希锁定下混合镜像安全，因为坏镜像的分块会在最终或分块哈希校验中暴露——为加速失败隔离，按块独立哈希需有上游支持，否则最终哈希失败时只保留已单独验证过的文件并剔除问题镜像）。GitHub 文件镜像只改变 URL 传输层，校验值绝不来自该镜像自报的未签名响应头。
- **整合包状态机**：
  - 先扫描全部文件目标路径与 SHA/大小：已存在且正确的跳过（增量修复）；
  - 下载缺失/损坏项并分类重试；
  - 最终审计：`blocking`（关键缺失/损坏）非空 → `BLOCKED`（不发布安装成功状态）；仅 `nonCritical` 缺失非空 → `READY_WITH_PENDING_REPAIRS`（持久 `PENDING_REPAIR` 队列，支持一键修复和定期提醒）。

---

## 3.8 超分与帧生成架构要点

- 两个独立 Kotlin/C++ 服务接口，共享不可变 `FrameResourceHandle`（描述颜色/深度/运动矢量有效位、宽高、格式、色彩空间、当前同步原语）。
- 渲染管线 A 模式接入点优先级：
  1. 对官方 OpenGL 渲染：研究在最终 framebuffer 交换前通过 `eglSwapBuffers` 拦截/native hook 读取默认 backbuffer（OpenGL→Shader pass→上屏）——这是 A 模式中较通用、无需侵入 MC Java 渲染内部类的切点，但**拿不到自动给出的运动矢量/深度纹理**（深度需在交换前显式 resolve/读取默认深度附件，部分驱动上 depth buffer 不可读，须实测）。因此第一刀只做**分辨率缩放 + 空间超分**，符合总纲顺序。
  2. 对官方原生 Vulkan（26.2+）：研究 swapchain `vkQueuePresentKHR` 钩子与 `VK_LAYER` 或进程内函数 hook（注意 Android 非 root 应用加载自定义 Vulkan layer 的路径限制，通常要配合显式 layer 路径与游戏 loader 搜索方式）——风险高，放在后续 Spike，不默认承诺。
  3. 模组渲染器（Sodium/Iris/特定光影）：提供 Java/Mixin 适配插件接口，由插件显式暴露帧缓冲与运动矢量 uniform。
- B 模式捕获：在 `:game` 内优先用离屏 `SurfaceTexture` + OpenGL/Vulkan 外部纹理采样（`samplerExternalOES` 或 Gralloc/AHardwareBuffer 导入 Vulkan 外部内存，需按后端能力选）把低分辨率游戏画面放大到显示窗口 Surface，再在其上叠加原生 UI/悬浮层。这比 MediaProjection 屏幕编码少一次系统级权限弹窗；但 Vulkan 游戏直接渲染到 `ANativeWindow` 时插入离屏 buffer 需要改 Surface 来源或拦截 swapchain，兼容性按驱动与游戏后端实测。

---

## 3.9 系统访问、安全与 Agent 架构要点

- **System Access Layer**：所有外部命令（`sh -c`、`su`、`adb` 协议调用）都收敛到 `CommandExecutor` 接口（无 Root 普通模式用 Java File API 读公开 sysfs/系统属性；ADB/Root 用受控命令模板，参数只允许白名单枚举值如 `performance`/`ondemand` governor 和已验证整数频率，**禁止把 UI 传入字符串直接拼接 shell**）。
- **授权与审计**：Agent API 每次请求生成 `AuditEntry(agentId, endpoint, scopes, decision, confirmationId?, timestamp)`；Token 只以哈希或加密形式保存，服务端验证后日志中绝不打印明文 Token；防 prompt injection 的关键机制是**确认弹窗展示给用户的是固定模板拼出的具体操作和文件哈希，不直接渲染不可信的 Agent 自然语言描述作为用户确认依据**。
