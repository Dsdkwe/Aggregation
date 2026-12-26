# 1. 完整项目需求规格说明书（SRS）

版本：v0.1（第一阶段基线草案）　日期：2026-12-26　状态：待发起人确认关键产品决策

本文将《项目总指令》的 16 节要求转换为可追踪、可测试、分阶段验收的工程需求。每项需求均有唯一 ID；后续代码提交、测试用例和 `CURRENT_PROGRESS.md` 引用这些 ID。

---

## 1.1 产品定位与边界

### 1.1.1 产品目标

面向 Android 手机的第三方 Minecraft: Java Edition 启动器。在成熟开源生态（FCL/HMCL 启动器功能与下载逻辑、Amethyst/Pojav 运行时与 LWJGL 适配、Mesa Turnip/Zink、MobileGlues 等）的基础上，**重构运行架构与管理层**，而不是简单换皮。

### 1.1.2 不可妥协优先级

当指标冲突时按以下顺序取舍，低序号优先级高于高序号：

1. Java 模组兼容性（Forge / Fabric / NeoForge / Quilt 及 Mod 原生库、反射、Mixin、类加载机制）
2. JVM 运行效率
3. GPU 与图形渲染效率
4. 长时间运行稳定性
5. 内存与功耗管理
6. 下载和安装体验
7. 插件扩展能力
8. UI 体验

> 判定示例：某激进 JIT/堆参数让纯净版 FPS 高 15%，但导致 Forge + Create 崩溃，则该参数**不得作为默认配置**。

### 1.1.3 非目标（第一阶段到中期明确不做）

- 不做基岩版（Bedrock）内核或仿制 Java 版游戏。
- 不提供盗版绕过或破解正版验证；正版联机走 Microsoft 官方 OAuth 与 Mojang 认证，离线模式明确标注仅限本地/允许离线的场景。
- 不承诺 Service 永久保活、不绕过厂商温控、不把帧生成 FPS 当成游戏模拟 FPS、不把 GitHub 来源当安全背书。
- 不直接 fork FCL 或 ZL2 改 UI 交付。

---

## 1.2 基础平台约束

| 项目 | 规格要求 | 依据 / 备注 |
| --- | --- | --- |
| 最低 Android 版本 | **`minSdk = 30`（Android 11，发起人 2026-12-26 确认）**；低版本编译兼容但不做功能承诺 | 已锁定，见 ADR-0012。Android 11+ 可简化 linker/memfd 分支；API 30 下限用官方 API 30 模拟器做冒烟门禁（现有物理机为 Android 12～17） |
| CPU 架构 | **正式目标仅 `arm64-v8a`（64 位 ARMv8-A，发起人确认）**；`x86_64` 仅作模拟器开发辅助（非对外承诺）；不支持 `armeabi-v7a` 32 位 | 已锁定，见 ADR-0012。FCL JRE 25 构建已不含 32 位 arm，与 64 位-only 一致 |
| 页大小 | 全量支持 4KB 与 16KB 页大小设备 | Android 15+ 官方要求与 Play 2027-02-01 节点；自检 `PT_LOAD` 对齐与 `getpagesize()` |
| 存储位置 | 驱动、native hook 与 `.so` 放应用内部私有存储；游戏实例目录默认应用内部存储，可选用户 SAF 目录（不用于 dlopen） | libadrenotools 官方明确禁止从 sdcard 加载 `.so` |
| 项目开源与商标 | **项目整体采用 GPL-3.0-only 开源（发起人 2026-12-26 确认）**，遵循 ADR-0001；应用名称、图标、文案不含 ZL/ZalithLauncher，附 Mojang 无关声明 | 满足 ZL2 Section 7 及商标合规 |
| 第三方许可 | 所有复用代码保留版权头、LICENSE、依赖清单；OpenJDK 保留 GPLv2+Classpath 文本 | `docs/security/THIRD_PARTY_LICENSE_POLICY.md` |

---

## 1.3 功能性需求

优先级定义：**P0** = 核心可用与安全底线；**P1** = 核心体验重要组成；**P2** = 增强与可选扩展。

### 1.3.1 账号、版本与实例基础（支撑游戏运行的必备底座）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| REQ-BASE-01 | P0 | 支持 Microsoft 正版登录（OAuth 授权码+PKCE 或设备码流程）、Token 刷新与 Android Keystore 加密存储；支持明确标注的离线账户用于单人测试 | 登录/刷新/退出后 Token 不以明文写普通 SharedPreferences；不会把密码交给第三方服务器 |
| REQ-BASE-02 | P0 | 解析官方版本清单与版本 JSON，按 `javaVersion.majorVersion`、LWJGL 版本、libraries rules（os/arch）、arguments（jvm/game 规则与 `features`）生成启动计划 | 以官方 1.12.2（Java 8）、1.20.1（Java 17）、1.21.1（Java 21）、26.4.1（Java 25）版本 JSON 做 golden 测试，选择正确 |
| REQ-BASE-03 | P0 | 每实例独立配置与隔离游戏目录（或受控共享只读资源、实例隔离 `mods/config/saves/options.txt`）；支持 Forge、Fabric、NeoForge、Quilt 加载器安装器在无界面 JVM 任务中执行 | 不同实例的 Mod 列表互不污染；安装器日志实时可见、失败保留退出码与崩溃诊断；安装任务进程与游戏 `:game` 进程互不混用 |

### 1.3.2 UI 与主题系统（总纲第四节）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| REQ-UI-01 | P1 | 使用 Flutter 实现启动器主 UI；UI 与核心运行时解耦，仅通过版本化 `ControlApi` 交互 | Flutter 侧无 JVM 参数拼接、ELF 解析或 sysfs 代码；断开底层模拟后端时 UI 组件测试仍可运行 |
| REQ-UI-02 | P1 | 第一阶段 UI 简洁、轻量、模块化；组件消费 `ViewState`，业务逻辑放应用层/BLoC/Riverpod 等状态管理层 | 首屏不为特效加载重型 Shader；列表页在百个实例下滚动无明显掉帧（基准机型 P95 帧耗时 <16.7ms） |
| REQ-UI-03 | P1 | 设计 Token 统一间距、圆角、字体、颜色、动效时长与 elevation；结构与视觉主题分离，支持整体主题切换 | 主题包替换仅改 Token/主题实现，不改页面业务逻辑；暗色/浅色对比度满足 WCAG AA 文本标准 |
| REQ-UI-04 | P2 | 未来“液态玻璃”为可选主题而非业务结构；不直接强依赖 Compose 版 `Kyant0/AndroidLiquidGlass`；在低端机或功耗超标时降级模糊/折射 | 开启/关闭玻璃主题后业务状态完全一致；性能模式下模糊与折射自动关闭且实测帧耗时回退至基础主题阈值内 |

### 1.3.3 游戏画面安全区域（硬性要求）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| REQ-SAFE-01 | P0 | 游戏渲染视口根据屏幕圆角、挖孔/刘海、显示裁切、系统安全区域做真实内缩（letterbox/pillarbox），**不能只做系统 UI 沉浸式布局** | 内缩后游戏 Surface 的 `x/y` 起点使左上角 F3 文本锚点位于圆角圆弧安全圆内及 cutout 之外 |
| REQ-SAFE-02 | P0 | 特别保护左上角 F3（FPS、内存、版本等调试文字）可见性；任何追求更大画面的设置不得越过 F3 硬底线 | 在半径 R=0/48/80/120px 与 cutout 组合的参数化测试中，F3 关键矩形四角均在安全区内；超软上限时返回警告而非压掉保护 |
| REQ-SAFE-03 | P0 | 安全边距可配置：自动模式（基于 `WindowInsets`、API 31+ `RoundedCorner`）+ 设备档案兜底 + 用户附加边距滑块与预设（保守/标准/极限微调） | 用户附加边距修改立即在运行时窗口重排并同步修正触控/鼠标坐标换算；恢复原值可一键完成 |
| REQ-SAFE-04 | P0 | 横竖屏、旋转、分屏/小窗、挖孔在左/右侧时重算安全边距；触控坐标变换与显示布局同源 | 旋转前后 F3 锚点位置与触控点击落点误差不超过 ±2 物理像素（或 ±1 逻辑像素） |
| REQ-SAFE-05 | P0 | **必须实际检查游戏运行时实时显示效果**；提供安全框参考线开关与实时截图采样辅助，不以 F2 截图/录像正常替代实时可见性 | 测试流程包含实体圆角遮挡叠加实拍/目视核对清单与 `PixelCopy` 内缩矩形检查记录；报告写明设备、ROM、游戏实时 F3 开启状态 |

### 1.3.4 游戏运行生命周期（模式 A / 模式 B）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| REQ-LC-01 | P0 | 游戏运行于独立进程（计划 `:game`），JVM 通过该进程内 JNI/`JLI_Launch` 启动；每个进程生命周期最多运行一个游戏 JVM 会话，结束后进程销毁 | 连续启动→退出游戏→再启动 20 次无“旧 JVM 未释放/GLFW 重复初始化”崩溃；记录每次进程 PID 变化 |
| REQ-LC-02 | P0 | **模式 A（UI 释放）**：进入游戏并稳定后关闭/释放启动器主 UI（销毁主 Activity、释放 Flutter 渲染资源）；游戏、Runtime Session 管理与游戏内悬浮窗继续运行 | 游戏继续渲染；`dumpsys activity` 显示游戏在 `:game` 运行；重开启动器可重连并读取该活跃会话状态 |
| REQ-LC-03 | P0 | **模式 B（后台保留）**：主 UI 退到后台保留（不强制杀主进程），用户切回时可查看运行状态、性能监控与管理功能 | 从最近任务切回 UI 显示实时状态；即使系统后来回收了主 UI 进程，`:game` 游戏仍独立存活 |
| REQ-LC-04 | P0 | 游戏进程内运行前台服务（通知栏常驻，`START_NOT_STICKY`），明确告知用户前台服务与 Activity 退出都不保证系统永不杀进程 | 文档与 UI 不承诺永久保活；模拟系统强杀后，重开启动器显示会话“已终止/异常退出”及退出码/信号与崩溃日志摘要 |
| REQ-LC-05 | P0 | 进程间通信（Binder/AIDL 或 Unix `LocalSocket`）带协议版本、身份校验（UID/签名）与超时；IPC 断开不等于游戏退出，支持重连与幂等命令（`launchId` 去重） | 杀掉并重启客户端代理后不重复启动第二个游戏实例；命令超时后查询状态而不是盲目重发非幂等命令 |
| REQ-LC-06 | P1 | 崩溃与异常恢复：捕获 JVM 退出码、native tombstone 摘要、最后日志尾部、配置与驱动快照；崩溃后不盲目自动重进同一个崩溃世界 | 崩溃报告可导出 ZIP（自动脱敏 Token/账号 access token）；提供“安全模式（恢复系统驱动/默认渲染器上次稳定配置）重试”按钮 |

### 1.3.5 JVM 与运行时底层（`jvm-engine`）

`jvm-engine` 必须包含总纲规定的 9 个子模块，其职责映射如下（详细接口见 `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md`）：

| 子管理器 | 需求 ID / 核心职责 |
| --- | --- |
| Runtime Manager | REQ-JVM-01：JRE 8/17/21/25 包导入、下载、解压校验、`release` 文件与 ELF ABI 识别；按版本 JSON `javaVersion.majorVersion` 选择默认运行时，支持实例级覆盖 |
| Memory Manager | REQ-JVM-02：读取 `MemAvailable`、Android `ActivityManager.MemoryInfo`（`lowMemory`/`threshold`）、cgroup `memory.max`/`memory.current`（若可读），计算堆上限与 native/图形保留区；提供软内存预算与 OOM 风险预警 |
| GC Manager | REQ-JVM-03：支持 `AUTO_COMPAT`（默认 G1，老版本可按基准选 Parallel）、显式 G1/Parallel/ZGC/分代 ZGC；**ZGC 必须先跑二进制探针**验证 `-XX:+UseZGC` 与对应版本的分代参数，验证退出码 + `-Xlog:gc` 收集器名称 + 最小分配冒烟，不通过则在 UI 禁用并说明原因 |
| JIT Manager | REQ-JVM-04：管理 TieredCompilation、编译线程预算（按大核数/负载保守设置，上限钳制）、代码缓存大小（仅在压测证明必要时调整）；禁止无数据的全局激进编译线程放大 |
| Thread Scheduler | REQ-JVM-05：Java 线程优先级映射与后台守护线程（GC/JIT 不计入受控 Java 业务线程语义）隔离；任何 `nice`/CPU 集亲和设置仅在权限允许且 A/B 测试收益可复现时启用，默认不改系统调度 |
| Class Loader | REQ-JVM-06：保护 Forge LaunchWrapper / Fabric Knot / NeoForge ModuleLayer 的自定义类加载与 `--add-opens`/`--add-exports` 参数；研究 classpath 索引缓存与 AppCDS（按 JDK build + classpath SHA-256 失效，标明自定义 ClassLoader 类不在 CDS 内的限制） |
| Runtime Lifecycle Manager | REQ-JVM-07：启动阶段状态机（准备环境→native 预载→JLI 启动→窗口创建→首帧渲染→进入标题界面→运行中→优雅退出/异常终止），每阶段超时与可观测事件 |
| Runtime Monitor | REQ-JVM-08：采集 JVM 堆 used/committed/max、GC pause/次数（JMX MXBean 或 GC 日志解析，优先低开销进程内 MXBean）、线程数、加载类数（诊断模式）、进程 RSS/PSS 与 native heap（Android `Debug.getNativeHeapAllocatedSize` 辅助参考） |
| JVM Compatibility Checker | REQ-JVM-09：启动前检查 JRE major 是否满足版本要求、64 位要求、ModLoader 与 Java 冲突（例如特定老 Forge 与新 Java 模块访问冲突）、用户手工 JVM 参数白名单/黑名单（剥离 `-Xmx` 冲突、禁止不兼容 GC 混用如 G1+ZGC、危险 agent 警告）并给出可读解释 |

- **REQ-JVM-10（P0）**：ZGC 若现有 JRE 探针不支持，则只能展示“当前运行时未支持”；如决定自研 HotSpot ZGC 移植，必须先建立独立 spike 分支与可行性报告（页对齐、多映射虚拟地址、信号链、内存回收/uncommit、16KB 兼容），不得在 UI 假装可用。
- **REQ-JVM-11（P0）**：任何 GC/JIT/堆优化开关必须携带**配置预设来源**与**基准对比报告链接/数据**，且默认预设优先保证模组兼容。

### 1.3.6 GPU 与 Vulkan 图形系统（`graphics-engine`）

- **REQ-GFX-01（P0）四轴模型分离**：分别配置与存储：
  1. `gameGraphicsApi`：`OpenGL` / `NativeVulkan`（官方 26.2+ 原生后端，映射 `options.txt` 的 `preferredGraphicsBackend`）；
  2. `rendererImplementation`：原版渲染器、VulkanMod（Mod 层）、光影/渲染优化模组组合标识；
  3. `openGlBackend`：当游戏走 OpenGL 时，Native/EGL 路径、GL4ES/NG-GL4ES、MobileGlues、ANGLE、Zink、VirGL 等；
  4. `gpuDriverBinding`：系统驱动、Turnip 自定义驱动、实验 PanVK、第三方驱动插件。
- **REQ-GFX-02（P0）四种基础运行模式**：支持总纲要求的 Native OpenGL（原版 GL + 原生驱动/可指定 GL 后端）、Native Vulkan Passthrough（游戏官方原生 Vulkan 直接创建 VkInstance/Swapchain，非 Zink 非 VulkanMod）、OpenGL→Vulkan 转译（Zink / Kopper-Zink 等）、可插拔 GPU Driver Backend。UI 必须清楚标注“官方原生 Vulkan（实验性）”“Zink 转译”“VulkanMod（Mod 替换渲染器）”的差别。
- **REQ-GFX-03（P0）选择策略**：每实例支持 `AUTO`（自动选择）、`NATIVE_VULKAN_FIRST`（原生 Vulkan 优先）、`NATIVE_OPENGL_FIRST`（原生 OpenGL 优先）、`FORCE_CUSTOM`（用户强制指定具体组合）四种策略。AUTO 与 Vulkan 优先必须根据**实际 Vulkan 能力检测结果、游戏版本支持区间、Mod 已知冲突表**决策。
- **REQ-GFX-04（P0）回退链与失败快照**：任何非强制自动路径都必须有可配置的 Fallback 链（例如：Native Vulkan（指定驱动）→ Native Vulkan（系统驱动）→ OpenGL + MobileGlues/Zink → OpenGL + GL4ES）。启动失败或检测到游戏启动后自动把 `preferredGraphicsBackend` 重置（参考 Mojang 官方回退机制与 FCL 早期加载屏冲突处理）时，UI 显示实际生效后端，不沿用“用户以为的后端”。26.2+ 非 OpenGL 后端下对 Forge/NeoForge 早期窗口冲突按 FCL 已验证经验自动处理 `earlyWindowControl`（可查看/还原）。
- **REQ-GFX-05（P0）VulkanEngine 组件划分**：包含 Vulkan Instance Manager、Physical Device Manager、Feature Checker、Extension Checker、Surface Manager、Memory Manager、Pipeline Manager、Shader Manager、Driver Backend、Fallback Manager。其中明确分层：
  - 探测/校验平面：自有临时 Instance/Device 检查；
  - 自有呈现/后处理平面：启动器自己的超分 shader 与 pipeline（供增强与 B 模式使用）；
  - 游戏原生 Vulkan 实例/管线归游戏渲染器所有，由游戏管理（ADR-0005）。
- **REQ-GFX-06（P0）能力检测**：禁止只查 Vulkan 版本号。必须检查：
  - `VkPhysicalDeviceProperties`（vendorID、deviceID、deviceName、`apiVersion`、`driverVersion`、`driverUUID`）；
  - 设备级扩展列表与 `VkPhysicalDeviceFeatures2`（含 Vulkan 1.1/1.2/1.3/1.4 features 链）；
  - 按 Minecraft 版本区间规则匹配扩展/features（参考 FCL `VulkanDependency` 的分版本区间思想，并随官方版本更新维护）；
  - Surface 能力：`vkGetPhysicalDeviceSurfaceSupportKHR`（目标 queue family 与目标 Surface）、支持的 present mode 与 surface format（如游戏需要）；
  - **实际初始化结果**：在隔离 `:probe` 进程真实 `vkCreateInstance`、选物理设备、`vkCreateDevice`（请求所需扩展/feature）、创建测试 Surface 并做最小 present/clear 验证（或至少在真实游戏 Surface 上等价初始化冒烟）；驱动崩溃或超时均判为失败；
  - Zink 路线额外对照 Mesa `VP_ZINK_requirements.json` 对应目标 GL 版本的能力，或启动 Zink 后用 `glGetString`/`glGetIntegerv` 验证实际 GL 版本与关键扩展。
- **REQ-GFX-07（P1）每实例配置持久化与预检缓存**：实例图形配置版本化；驱动/Vulkan 检测缓存键 = `驱动文件 SHA-256 + 库文件名 + 设备 Build.FINGERPRINT + 内核 PAGE_SIZE + 探针规则版本`。任一变化必须重测。

### 1.3.7 GPU 驱动管理（`driver-manager`）

- **REQ-DRV-01（P0）驱动类型**：支持 Android System Driver（默认兜底）、Adreno/Turnip、Mali/PanVK（明确标实验，不做通用保证）、自定义驱动后端、第三方 Driver 插件接口（第一阶段内部接口，后续阶段开放第三方市场接口）。
- **REQ-DRV-02（P0）导入与校验**：支持导入驱动包（zip，含 `meta.json` + `.so` + 依赖 `.so` + 可选许可证/说明）。导入时执行：
  1. 防 ZIP 路径穿越与大小/解压炸弹上限检查；
  2. 计算每个 `.so` 与整包 SHA-256，生成不可变内容寻址目录；
  3. ELF 解析：ELF class（32/64）、`e_machine`（AArch64/ARM/x86_64）与设备/运行时 ABI 匹配；
  4. `PT_LOAD` 页对齐检查：报告 `4KB` / `16KB` / `未对齐` 状态；在 16KB 内核上运行 4KB 对齐驱动前给出明确阻断或兼容模式警告；
  5. `DT_NEEDED` 依赖闭包与分类：公开 NDK 库 / Android 系统或 vendor 库（`libcutils`、`libhardware` 等）/ 驱动包内私有依赖库 / 未知缺失库；
  6. 包元数据声明 `minApi`、目标 GPU 家族（`adreno`/`mali`/`any`）、库名（如 `libvulkan_freedreno.so` / `libvulkan_panfrost.so`）、构建来源与许可证（**导入包不强制假设 MIT，记录其真实许可声明**）。
- **REQ-DRV-03（P0）实例绑定与自动识别**：自动识别 SoC/GPU（`Build.SOC_MODEL`/`Build.HARDWARE` + Vulkan `deviceName/vendorID` 实测结果双路交叉，避免只看 `SOC_MANUFACTURER` 导致 Android 10/11 漏判 Qualcomm），为每个实例保存 `DriverBinding`（驱动 ID、SHA-256、库路径、`DRIVER_PATH`/`DRIVER_LIB` 或后端私有参数、适用策略）。**第一阶段重点完成实例绑定、自动识别、依赖检查和回滚**。
- **REQ-DRV-04（P0）实际加载验证与快照回滚**：启动前写入配置快照（包含上次已知良好 `lastKnownGood` 配置）；在 `:probe` 或 `:game` 早期阶段记录加载器 hook 的 native `loadState`、物理设备枚举、`vendorID/driverUUID` 与目标库匹配情况。若启动崩溃/超时/无画面/驱动不匹配，下一次进入恢复流程时自动回滚到系统驱动或上一稳定配置，并将该失败组合加入该实例隔离名单（可手动解除）。
- **REQ-DRV-05（P1）安全打包与符号可见性**：自有 native hook 库使用 NDK r28+ 编译、隐藏默认符号可见性（`-fvisibility=hidden` + linker version script），严禁导出 `android_*` 同名数据符号造成符号抢占崩溃；处理 `extractNativeLibs` 与驱动加载机制的兼容组合（真机基准后定）。
- **REQ-DRV-06（P2）第三方 Driver Backend 插件**：开放稳定版本化 SPI，声明 `driverGpu` 兼容范围、必需权限与签名要求；插件声明 Mali 兼容时不自动跳过内核/设备实测门控。

### 1.3.8 超分辨率与帧生成（`enhancement-engine`）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| REQ-ENH-01 | P1 | **超分与帧生成分开设计**：独立开关、独立配置、独立指标；可只开超分、只开帧生成或组合（有依赖时提示） | 关闭帧生成时界面与指标中“输出显示 FPS”等于真实渲染 FPS；开启插帧时同时显示两列 FPS |
| REQ-ENH-02 | P2 | **A 模式（渲染管线级）**：定义 `PipelineFrameSource` 接口获取颜色纹理、深度（若有）、运动矢量（若有）、帧时间、jitter/相机信息（时间类算法必需）与同步信息（EGL sync fence / VkSemaphore）；按渲染管线族适配器接入 LWJGL/Minecraft 渲染器 | 每种适配器写明支持的游戏版本、渲染器（原版/Sodium/Iris/官方 Vulkan 等）与 Mod 兼容状态；拿不到运动矢量时禁止标称“基于真实运动矢量的帧生成” |
| REQ-ENH-03 | P2 | **B 模式（画面捕获级）**：优先验证进程内离屏 `SurfaceTexture` → GPU 处理 → 最终输出 Surface 路径；研究 MediaProjection 路径并明确处理权限弹窗、Android 14+ MediaProjection 前台服务与单次 VirtualDisplay 限制、安全窗口（`FLAG_SECURE`）与 Surface 尺寸变化 | UI 与文档均明确“B 模式不保证兼容所有游戏/所有场景”；记录捕获到显示的额外延迟、帧丢弃率与功耗增量 |
| REQ-ENH-04 | P2 | 超分类型支持模型：空间超分（双三次/Lanczos、锐化 RCAS、FSR1 类 pass）、Shader 超分、时间超分（有深度/运动矢量时）、设备支持时 AI 超分（检查 NNAPI/NPU/Vulkan ML 或特定硬件能力，无硬件则隐藏而非硬跑） | 算法按能力门控启用；空间超分在纯 CPU/GPU 通用 Shader 下可运行且无需 ADB/Root |
| REQ-ENH-05 | P2 | 帧生成类型支持模型：基于运动矢量的插帧、屏幕空间估算插帧；实现**严格按顺序：分辨率缩放 → 空间超分 → 时间超分 → 帧生成** | 每步有独立验收报告；插帧处理 HUD/UI 重影伪影选项（UI 区域遮罩或后插帧叠加） |
| REQ-ENH-06 | P2 | 监控输入延迟、功耗、伪影、帧时间、温度与真实模拟/渲染帧率 | 增强报告同时列出：游戏渲染 FPS、显示输出 FPS、1% Low（分别对真实帧与插值帧说明是否适用）、P99 帧时间、额外输入延迟估算（ms）、功耗（mW 或 µA 换算并注明估算误差）、温度变化曲线 |

### 1.3.9 ADB / Root 与系统访问（`system-access`）

- **REQ-SYS-01（P0）三档独立能力**：普通权限、ADB 授权、Root 授权三个通道可独立检测、授权、关闭、撤销；互不为前置条件。
  - 普通权限下 Vulkan、图形增强（超分/插帧算法本身）与基础性能监控（FPS、帧时间、Java 堆、进程 RSS、电池温度/电流估算等系统 API 可读项）**必须可用**。
  - ADB 通道：优先评估成熟 ADB 客户端协议库（如无线配对调试协议库）或 Shizuku 兼容桥接（引入前核查许可证与维护状态）；不在后台偷偷拉起持久 root shell。
  - Root 通道：明确用户触发 `su` 请求，记录授权状态，可随时关闭不再发起请求。
- **REQ-SYS-02（P1）硬件监控与 SoC 后端**：提供统一 `TelemetryProvider` 与 `DeviceBackend`（`QualcommBackend`、`MediaTekBackend`、`SamsungBackend`、`GoogleTensorBackend`、`GenericBackend`），采集 CPU 各核/policy 频率与在线状态、GPU 频率/负载（节点可读时）、SoC/电池温度、RAM、ZRAM/Swap、内存压力 PSI（`/proc/pressure/memory` 若可读）、OOM adj（`oom_score_adj`）与调度信息（`/proc/<pid>/stat`、线程状态）。
- **REQ-SYS-03（P1）sysfs 动态发现**：禁止写死单一 `thermal_zone0` 或 `cpu0` 路径。CPU policy 通过遍历 `/sys/devices/system/cpu/cpufreq/policy*` 并读 `related_cpus`/`affected_cpus`/`cpuinfo_max_freq`/`scaling_available_frequencies` 发现；热区通过遍历 `thermal_zone*/type` 匹配名称；GPU 节点通过 devfreq/平台目录特征匹配并维护厂商后端规则。所有读取容忍权限拒绝与文件短暂消失（离线 CPU 核）。
- **REQ-SYS-04（P0）调频安全七步门禁**：每次修改 governor/min_freq/max_freq（或其它调频参数）前必须：
  1. 检查节点存在；
  2. 检查当前通道有写权限且权限仍有效；
  3. 检查目标值在硬件允许范围内（匹配 `scaling_available_frequencies` 或 `cpuinfo_min/max_freq`）；
  4. 首次修改前保存所有原值到持久原子快照；
  5. 退出游戏时按原值精确恢复并校验；
  6. 异常退出由看门狗/下次启动启动时检查未完成恢复标记并回滚（对 ADB/Root 可用时）；
  7. 尊重并保留厂商温控机制——**禁止修改/删除 thermal 节点、热保护配置或温控服务，禁止绕过 thermal throttling**。

### 1.3.10 下载与整合包修复（`download-manager`）

- **REQ-DL-01（P0）HTTP Range 与续传**：支持断点续传与多连接分段下载；启动分段前像 FCL `FileDownloadTask` 一样发 **1 字节 Range 探测请求**（`Range: bytes=0-0`）验证服务端确实返回 `206 Partial Content` 且 `Content-Range` 总长度与预期一致；服务端返回 200 或不支持 Range 时自动单流下载，不报错卡死。
- **REQ-DL-02（P0）分段安全与一致性**：每段请求校验 HTTP 206 且响应头 `Content-Range` 起始偏移精确等于请求起点、总大小未变化；服务端文件变更（ETag/Last-Modified 不一致或 Content-Range 总长变化）时废弃旧 `.part` 重新下载，绝不拼接新旧版本字节。
- **REQ-DL-03（P0）动态并发与网络恢复**：线程数根据下载速度导数、失败率、RTT/连接耗时与省电/流量模式在合理区间（如 1–16）动态调整；断网/连接中断指数退避恢复，切 Wi-Fi/移动网络不丢失已落盘分块（chunk bitmap + 原子写元数据 + `fsync`）。
- **REQ-DL-04（P1）多下载源与 GitHub 镜像**：内置官方源（Mojang piston-meta/piston-data、libraries.minecraft.net、resources.download.minecraft.net、launchermeta）与可配置镜像/备用源（国内社区镜像、GitHub Release 镜像加速地址模板），支持源优先级、测速、故障切换与健康冷却。任何镜像字节只有在哈希通过时才被接受。
- **REQ-DL-05（P0）SHA 与增量修复**：支持上游 SHA-1/SHA-256 校验，生成本地 SHA-256 锁定清单；支持缺失文件检测、大小/SHA-256 损坏检测、仅重下损坏块/文件（先尝试分段/单文件重下，仍失败则换源）。整合包（Modrinth `.mrpack`、CurseForge ZIP 等）解析时校验 overrides 解压路径与文件大小，防路径穿越。
- **REQ-DL-06（P0）非关键缺失“待修复”规则**（已按完整总纲确认）：
  - 文件元数据携带 `critical: boolean`（版本 client jar、必需 libraries、loader 主文件等默认 critical；可选光影、可选资源包、可选非加载必需附件可标 non-critical；用户可查看分类原因）。
  - 非关键文件暂时缺失/下载失败时允许安装收尾，但必须持久标记 **`PENDING_REPAIR`（待修复）**，安装结果状态为 **`READY_WITH_PENDING_REPAIRS`**，UI 在实例卡片与详情页显示明显“待修复（N 项）”角标并提供一键后台/手动修复。
  - **关键依赖缺失或损坏时返回 `BLOCKED` / 安装失败，严禁显示安装成功或点亮正常启动**（启动前校验再次阻断，除非用户明确进入安全诊断，但仍需清晰警告）。

### 1.3.11 GitHub 插件市场与插件系统（`plugin-manager`）

- **REQ-PLG-01（P1）插件类型**：驱动插件（Driver）、渲染插件（Renderer）、超分插件（Upscale）、帧生成插件（FrameGen）、LWJGL 兼容补丁插件、模组兼容扩展插件、其它启动器扩展。仓库索引采用 GitHub 托管的插件市场索引（JSON 索引 + 签名）与 GitHub Releases 附件分发。
- **REQ-PLG-02（P0）Manifest 必填字段**：版本 `version`（语义化版本）、`author`（含维护者/来源信息）、`license`（SPDX 标识）、支持的 Minecraft 版本范围 `minecraftVersions`、支持的 Loader `loaders`（可声明 `any`）、依赖 `dependencies`（含启动器最低版本、前置插件、系统 API 级别）、GPU 与驱动兼容性 `gpuCompatibility`（GPU 家族、驱动名/版本约束）、`abi`（如 `arm64-v8a` / `any`）、`sha256`（产物摘要）、`signature`（Ed25519 detached 签名与公钥指纹/签名算法标识）、`permissions`（权限清单）；另含 `id`、`type`、`displayName`、`entry` 等基础元数据。
- **REQ-PLG-03（P0）信任与确认模型**：GitHub 来源不自动可信。默认信任锚点来自启动器内置根公钥集与可更新的签名信任列表（信任列表自身需签名并防版本回滚，参考 VPL）；未知作者首次安装显示完整权限风险与指纹确认页；BANNED 证书/插件不可被普通确认绕过。
- **REQ-PLG-04（P0）权限分级**：例如 `read:basic_status`（低危）、`read:telemetry`（低危）、`net:download`（中危）、`instance:write_config`（高危）、`native:load_library`（高危）、`jvm:javaagent_inject`（高危）、`system:modify_perf`（高危）。高危权限每次新授予或权限扩大必须用户明确勾选确认；执行 native 库加载前再次校验包/文件哈希与信任快照未变。
- **REQ-PLG-05（P1）生命周期与回滚**：支持在线检索、安装（staging 解压→校验签名/哈希/ABI/Manifest→原子激活）、更新（保留上一版本）、卸载（清理仅属于该插件的私有文件，不删用户存档）、依赖解析与冲突检查（循环依赖、版本区间交集为空即拒绝）与故障回滚（新版本启动后插件宿主抛未捕获异常或崩溃超阈值自动切回上一版本并禁用异常插件）。
- **REQ-PLG-06（P2）模组兼容扩展专项**：
  - **Create**：记录版本/Flywheel 渲染路径与图形后端兼容标签；
  - **Valkyrien Skies**：记录物理线程、Kotlin 前置、Create 联动版本与图形 API 兼容标签；
  - **Axiom**：识别官方 Fabric 版本、ImGui 等原生 JNI 库是否为 glibc 桌面版——若是则提示需要 Android bionic native 补丁（`LWJGL 兼容补丁`/`native 兼容层`），不得直接分发 Axiom 包；
  - **ZSTD 类压缩 Mod**：检查 `zstd-jni` native 是否含 bionic `arm64` 库、提供兼容 native 替换/加载扩展，检查服务端/客户端协议匹配与 Krypton 等压缩 Mod 冲突警告。

### 1.3.12 悬浮窗与输入扩展（`runtime-manager` 原生宿主 + 插件）

- **REQ-OVR-01（P0）复用输入映射**：触控按键、虚拟鼠标、键盘/物理鼠标捕获、手柄与触摸映射优先复用成熟开源实现（Amethyst/Pojav 输入通道、FCL 的 SDL/GLFW 桥接与控制器布局转换、TouchController 等，按许可证审核），不重写一套未验证映射器。
- **REQ-OVR-02（P0）游戏内悬浮窗**：两种运行模式 A/B 都支持游戏内悬浮窗（FPS/内存/温度简表、快捷开关、返回启动器菜单）。优先在 `:game` 窗口内原生 View 渲染，只有需要跨外部界面显示且用户授予 `SYSTEM_ALERT_WINDOW` 时才用系统悬浮窗（并说明权限用途）。
- **REQ-OVR-03（P2）Bongo Cat 插件**：
  - 键盘输入触发按键动画、鼠标按键与移动（或点击）触发动画；
  - 皮肤管理（序列帧/精灵图表包校验，可换皮肤）；
  - 位置拖动、透明度、大小调整、独立启用与关闭；
  - 监听输入事件时**只做非阻塞事件观察（tee 分发）**，绝不消费或延迟发往游戏的事件；默认低帧率动画或脏区域重绘，不每帧无变化重绘浪费 GPU。
- **REQ-OVR-04（P2）鼠标指针插件**：
  - 支持 PNG/JPG 静态指针、GIF 动态指针（限制最大尺寸与帧数防爆内存）、多主题、自定义热点（hotspot x/y 边界校验）、大小调整、动画速度调整；
  - 研究 Windows `CUR`（ICO 头 + hotspot 字段）与 `ANI`（RIFF `ACON`：`anih`、`LIST fram`、`rate` 1/60 秒单位、`seq `）文件解析与转换，解析器只接受有界尺寸（单帧 ≤256×256，总帧数 ≤256）防畸形文件 OOM；
  - **明确区分两层指针**：Android 系统层 `PointerIcon`（`View.setPointerIcon`，影响硬件鼠标系统光标，`PointerIcon` 静态位图，GIF 动画需帧定时器节流刷新）与 **Minecraft 游戏窗口内部指针**（GLFW/SDL 软件光标或游戏自绘光标，尤其鼠标抓取模式下系统光标隐藏时）。插件配置项必须标明作用于哪一层（可同时生效，也可只改其中一层）。

### 1.3.13 AI Agent 本地接口（`agent-api`）

- **REQ-API-01（P2）端点契约**：首版支持总纲示例端点（JSON 请求/响应，统一 `requestId`、错误码与错误信息）：
  - `GET /api/status`（权限 `status:read`）
  - `GET /api/instances`（权限 `instances:read`）
  - `GET /api/performance`（权限 `performance:read`）
  - `POST /api/instances/launch`（权限 `launch:write` + **默认危险确认**）
  - `POST /api/drivers/select`（权限 `drivers:write` + **危险确认**，驱动更改影响稳定性）
  - `POST /api/plugins/install`（权限 `plugins:install` + **危险确认** + 强制插件签名校验）
  - `POST /api/downloads/repair`（权限 `downloads:repair`；单实例可修复操作可配置低风险免确认，大批量/强制重下需确认）
  - 以及 `GET /api/agents/ws`（或独立 WebSocket 升级路由）订阅状态事件；管理面 `POST /api/admin/revoke` 仅限本机 UI 手动调用。
- **REQ-API-02（P0 安全要求随接口阶段生效）**：
  - **默认只允许 localhost**：仅监听 `127.0.0.1` 与/或 `::1` loopback；测试断言从外部非 loopback 地址连接失败或 socket 绑定地址为 loopback；
  - **随机 Token**：首次启用时生成密码学安全随机 Token（≥256 bit），存储于 Android Keystore 保护或私有 0600 权限文件；不在 URL 查询串里长期传递（防日志泄露，优先 `Authorization: Bearer` 或首包认证）；
  - **每个 Agent 独立授权**：每个接入 Agent 有独立 `agentId`、名称、Token/会话密钥与能力作用域（scope），可单独禁用/撤销，互不影响；Token 支持过期与轮换；
  - **危险操作需要用户确认**：服务端收到危险请求后进入 `PENDING_USER_CONFIRMATION`，向启动器 UI（或悬浮窗）弹出具体参数预览与风险说明，只有用户在限定时间（如 60 秒）内确认并回传一次性确认票据才执行；拒绝/超时返回明确状态；
  - **随时可以断开授权**：UI 一键暂停整个 API 服务（关闭监听端口）或撤销单个 Agent；
  - **不得默认开放整个文件系统**：API 不接受任意绝对路径参数；实例、插件、驱动均以**系统内注册 ID**引用，内部解析后做 canonical path 包含校验，禁止 `..` 与符号链接逃逸。

### 1.3.14 测试与性能标准（总纲第十五节）

- **REQ-TST-01（P0）性能测试数据义务**：所有性能优化合并默认配置前，必须有同机、同版本、同 Mod 集、同渲染配置的对照测试数据，至少记录：
  - 游戏启动时间（细分：进程启动→`JLI_Launch`→窗口创建→首帧→标题界面，不能只给一个总毫秒数）；
  - 世界加载时间（点击单人世界→进入可交互帧，排除或单独记录预生成出生点区块抖动）；
  - 区块生成速度（新生成区块数/秒，固定种子与新区域飞行基准路线，同时记录 server thread mspt）；
  - 平均 FPS、**1% Low FPS**（定义为最慢 1% 帧时长的平均值换算 FPS，公式见开发规则）、帧时间分布（P50/P95/P99 与 >50ms 尖峰次数）；
  - GC Pause（均值/P99/最大暂停）与 GC 频率（次/分钟，分 Young/Old 或对应收集器口径）、JVM 堆内存（used/committed）、原生内存（进程 RSS/PSS、native heap、图形 gralloc/驱动私有内存可获取时）；
  - GPU 负载、CPU 负载（整机与游戏进程分核归一化说明）、温度（SoC/电池，注明传感器来源）、功耗（电流×电压估算 W，注明采样间隔与瞬时噪声）；
  - 长时间运行稳定性（连续运行 ≥2h  soak 测试：内存增长斜率、崩溃次数、降频曲线、ANR/看门狗事件）。
- **REQ-TST-02（P0）模组矩阵**：兼容性测试不能只测纯净版。基线矩阵至少包含：
  - 纯净基线：MC `1.12.2`（Java 8 老生态代表）、`1.16.5`（经典 Mod 版本）、`1.20.1`（Forge/NeoForge 大版本）、`1.21.1`（NeoForge/Fabric 现代 Mod 版本）、最新正式版（如当前 `26.4.1` 及其 Java 25 要求）；
  - Loader 矩阵：Forge（1.12.2/1.20.1 代表分支）、Fabric（1.20.1/1.21.1 代表分支）、NeoForge（1.20.1/1.21.1）、Quilt（选稳定代表版本）；
  - 典型 Mod 组合：优化组合（Sodium/Lithium 或 Embeddium 等对应版本代表，注意 Loader 对应关系）、光影组合（Iris/对应版本）、重度内容组合（Create 及其依赖）、物理组合（Valkyrien Skies + 对应前置）、**远景 LOD 组合（Distant Horizons 多版本 × Fabric/NeoForge/Forge，按 REQ-DH-* 执行）**、编辑器（Axiom 需有合法测试来源包时执行）；
  - 每个组合记录：`PASS` / `PASS_WITH_KNOWN_ISSUE` / `FAIL_RENDER` / `FAIL_CRASH` / `FAIL_MODLOADER` 与精确测试环境。

### 3.13 Distant Horizons（DH）免手动补库原生兼容（发起人 2026-12-26 确认新增）

详细设计见 `docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`（已核实 `dhcompat` 二进制双 JNI 符号前缀、无 `libpthread.so.0` 依赖、16KB 页对齐，以及 SQLite `dh_1sqlite` 重定位机制）。

| 需求 ID | 优先级 | 需求内容 | 验收标准 |
| --- | --- | --- | --- |
| REQ-DH-01 | P0 | 自动识别实例 `mods/` 或整合包中的 Distant Horizons（按 `modId` + 版本号），无需用户手动下载/复制任何 `.so` 或添加 JVM 参数 | 全新环境仅装 DH，点击启动即可自动准备预装原生兼容包并生成正确 `LaunchPlan` |
| REQ-DH-02 | P0 | **优先内置预装社区已验证插件负载**（首选 `NativeLibPlugin` `plugin/zstd-jni-dhcompat`，固定 commit `0a3af836...` 与 AAR/`.so` SHA-256 锁定、16KB 对齐、双 JNI 符号；提供标准与 DH `dhcomgithubluben` 兼容），自研 NDK 重编译仅作未覆盖版本兜底；SQLite 按 DH 包内是否自带 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so` 分流校验与补齐；附 BSD-2/Apache-2.0 许可证文本 | ELF 预检 `DT_NEEDED` 无 `libpthread.so.0`/`libc.so.6` 等 glibc soname 黑名单；注入 `-DZstdNativePath` 与 native 搜索路径；预装准备器脚本通过正负测试 |
| REQ-DH-03 | P0 | **禁止**全局设置 `-Dos.name=Android`（防 MC 崩溃），禁止默认篡改用户原始 DH JAR；禁止照搬 ZL2 扫描共享密码（`common_plugin.jks`）签名的第三方 APK 原生插件机制；默认不安装外部插件 APK、不要求 Root，而是把校验后的社区 AAR 原生负载放入启动器私有目录（`INTERNAL_NATIVE_BUNDLE`） | 代码审查与启动参数快照检查不含 `-Dos.name` 全局覆盖；预装包从启动器受控私有目录加载并复检哈希；无 Root 设备（联想平板）同样生效 |
| REQ-DH-04 | P0 | 对无法静态确认的 DH 版本组合，启动游戏前在隔离自检进程中做 `dlopen`/JNI 符号与 zstd 压缩往返、SQLite 临时库读写自检；失败自动切换匹配兼容包版本或明确报错，不假装就绪 | 故意损坏兼容库或放入冲突 glibc 库时，自检拦截并给出中文可读原因/修复选项，不进入反复崩溃循环 |
| REQ-DH-05 | P1 | 崩溃日志识别 `libpthread.so.0`、`dhcomgithubluben_zstd`、`dh_1sqlite`、`NativeDB` 等特征并触发受控自愈/一键重试（自动重试不超过 1 次，防死循环） | 注入历史失败日志样本，诊断器返回正确分类与修复动作；连续失败停止自动重试 |
| REQ-DH-06 | P1 | DH 兼容矩阵覆盖多款 DH 版本、对应 Loader 与 OpenGL/Vulkan 后端，并提供手机端 LOD 视距/后台线程的省电预设建议（只改 DH 自身公开配置，不改 Mod 代码） | 按 T-DH-01～T-DH-05 出具真机报告，区分 `PASS` / `PASS_WITH_KNOWN_ISSUE` / `FAIL_RENDER` / `FAIL_CRASH`，外拍确认远景渲染 |

---

## 1.4 非功能需求（NFR）

| ID | 类别 | 指标/规则 |
| --- | --- | --- |
| NFR-01 | 稳定性 | 默认配置优先兼容；自动回退只在非用户强制模式下静默执行，且回退原因必须在通知/UI 可见 |
| NFR-02 | 内存安全 | 游戏启动前估算总预算不超过 cgroup 上限与系统可用内存安全阈值；低内存广播或 LMK 压力升高时提醒用户并建议降低堆/视距 |
| NFR-03 | 功耗与发热 | 超分/插帧不得导致持续热失控；连续游戏 30 分钟对比基线的温升与整机功耗增量超阈值（如 >20%，具体阈值按基准标定）时自动建议降档 |
| NFR-04 | 可观测性 | 所有模块输出结构化日志（会话 ID、阶段、耗时、错误码）；崩溃包自动剔除 access token、refresh token、Cookie、插件私钥 |
| NFR-05 | 国际化与易用性 | 首发简体中文与英文资源外置；面向非专业用户用“推荐/兼容优先/自定义高级”分层呈现技术开关，每个高级开关附一句话风险解释 |
| NFR-06 | 可维护性 | Kotlin/Java/C++/Dart 分层；C++ 代码开 ASan/HWASan 调试变体（支持机型）；Gradle 版本目录集中管理依赖并定期核对 CVE |
| NFR-07 | 隐私 | 默认不向开发者自有服务器上传游戏日志或设备信息（本项目不设强制遥测后台）；下载、Mojang 认证与第三方 Mod 平台请求分别向用户说明连接域名 |

---

## 1.5 总纲章节 → 模块 → 文档追溯矩阵

| 总纲章节 | 需求 ID 前缀 | 负责模块 | 详细设计文档 |
| --- | --- | --- | --- |
| 一 工作原则 | 全局规则 | 全项目 | `AI_CONTEXT/DEVELOPMENT_RULES.md` |
| 二 核心理念 | §1.1.2 优先级 | 全项目 | 本文件、`03_TECHNICAL_ARCHITECTURE_DRAFT.md` |
| 三 基础技术路线 | ADR-0001/0002 | 全项目 | `02_OPEN_SOURCE_SURVEY.md` |
| 四 UI 与液态玻璃、安全区 | `REQ-UI-*`、`REQ-SAFE-*` | `launcher-ui`、`runtime-manager` | `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md` |
| 五 游戏生命周期 | `REQ-LC-*` | `runtime-manager` | `docs/runtime/PROCESS_AND_LIFECYCLE.md` |
| 六 JVM 底层优化 | `REQ-JVM-*` | `jvm-engine` | `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md` |
| 七 GPU/Vulkan 系统 | `REQ-GFX-*` | `graphics-engine` | `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`、`docs/vulkan/VULKAN_CAPABILITY_MODEL.md` |
| 八 GPU 驱动管理 | `REQ-DRV-*` | `driver-manager` | `docs/drivers/DRIVER_MANAGER_DESIGN.md` |
| 九 超分与帧生成 | `REQ-ENH-*` | `enhancement-engine` | `docs/graphics/UPSCALE_AND_FRAMEGEN_DESIGN.md` |
| 十 ADB/Root 系统管理 | `REQ-SYS-*` | `system-access` | `docs/security/SYSTEM_ACCESS_AND_SECURITY_MODEL.md` |
| 十一 下载系统 | `REQ-DL-*` | `download-manager` | `docs/architecture/03_TECHNICAL_ARCHITECTURE_DRAFT.md` §8 |
| 十二 插件市场 | `REQ-PLG-*` | `plugin-manager` | `docs/plugins/PLUGIN_SYSTEM_AND_MARKET_DESIGN.md` |
| 十三 悬浮窗与输入扩展 | `REQ-OVR-*` | `runtime-manager`、`plugin-manager` | `docs/runtime/OVERLAY_AND_INPUT_EXTENSIONS.md` |
| 十四 AI Agent 接口 | `REQ-API-*` | `agent-api` | `docs/security/AGENT_API_SECURITY_SPEC.md` |
| 十五 测试与性能标准 | `REQ-TST-*` | `tests`、各引擎监控接口 | `docs/performance/PERFORMANCE_METRICS_SPEC.md` |
| 十六 阶段性开发 | 阶段门禁 | 全项目 | `PHASED_ROADMAP.md`、`05_PHASE1_TASK_PLAN.md` |
| 发起人新增确认（2026-12-26） | `REQ-DH-*`、`REQ-BASE-01`（离线+微软确认）、minSdk=30/arm64 基线 | `jvm-engine`、`download-manager`、`plugin-manager` | `docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`、`docs/performance/DEVICE_TEST_MATRIX.md` |
