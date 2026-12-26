# 架构决策记录（DECISIONS）

状态说明：`Accepted`（团队当前执行约定）/ `Proposed-Owner`（推荐方案，需项目发起人确认后锁定）/ `Superseded`。

## ADR-0001：项目整体许可证与代码复用策略（Accepted — 发起人 2026-12-26 回复“1 支持”确认 GPL-3.0-only）

- 背景：FCL、ZL2 为 GPL-3.0；ZL2 有 Section 7 名称/非官方标识/专有协议排除条款；Amethyst 与最新 Pojav 快照为 LGPL-3.0；MobileGlues 为 LGPL-2.1；libadrenotools 为 BSD-2-Clause。
- 推荐：项目整体采用 **GPL-3.0-only**（本仓库原创模块同为 GPL-3.0-only），不追求闭源商业核心。
  - 借鉴 FCL 下载体验优先**复用接口思想或在其许可证下合规引入 FCLCore 模块**并保留版权头，避免逐行无标记复制。
  - ZL2 代码若复用：逐文件登记来源 commit，遵守 Section 7（不含 ZL/ZalithLauncher 名称、标注“非官方修改版”、不复制专有协议/隐私政策）。UI 因采用 Flutter 且独立编写，默认不复制 ZL2 Compose UI 代码。
  - Amethyst/Pojav 运行时桥（LWJGL native stub、JRE launcher C 代码）优先作为独立组件/LGPL 动态链接边界集成，固定 commit 并记录补丁集。
  - 建立 `THIRD_PARTY_NOTICES` 自动生成与发布门禁。
- 后果：闭源专有插件 SDK 若调用 GPL 核心内部接口会受 GPL 传染约束；第三方插件通过明确的插件 ABI/进程边界发布，并在插件开发文档中写明许可证要求。若发起人希望商业闭源分发，则必须避免复制 GPL 代码、仅进程隔离使用 LGPL/自研替代——成本显著更高，需重新评估。

## ADR-0002：UI 用 Flutter，但游戏窗口与输入不放进 Flutter 引擎（Accepted）

- 背景：发起人初步确定 UI 用 Flutter，核心运行时用 Kotlin/Java/C/C++。游戏内触控/鼠标映射、GLFW/SDL 事件通道、高帧率 Surface/Vulkan swapchain 已在上游启动器原生层成熟。
- 决策：
  - 启动器主界面使用 Flutter；UI 结构与设计 token/主题分离，业务逻辑在原生/Kotlin 领域服务与控制器，Flutter 通过平台通道调版本化 `ControlApi`。
  - 游戏 Activity 在独立进程（`:game`）中使用原生 Android 容器（优先评估 SurfaceView/TextureView + SDL3/上游原生 GLFW 桥）渲染游戏与游戏内原生悬浮层（性能 HUD、Bongo Cat、鼠标指针插件）。
  - `Kyant0/AndroidLiquidGlass`（Backdrop）是 Compose Multiplatform 库，**不直接作为 Flutter 依赖**。未来液态玻璃作为可选主题用 Flutter 自绘/shader 实现，低性能设备自动关闭折射与模糊。
- 后果：两套 UI 工具包并存（Flutter 主界面 + 原生游戏内覆盖层），但边界清晰、游戏性能与输入延迟不受 Dart/平台通道影响。

## ADR-0003：独立游戏进程 `:game` + 同进程前台服务 + 会话状态持久化，不承诺永久保活（Accepted）

- 背景：Activity 退出不代表进程退出；模式 A 要求关闭/释放启动器主 UI 后游戏、Runtime Manager、悬浮窗继续工作。
- 决策：
  - `:game` 独立进程承载游戏 JVM、原生输入、游戏内悬浮窗，并在 `:game` 进程内运行 `GameSessionService`（`START_NOT_STICKY`、前台通知、API 34+ `specialUse`）。这样模式 A 销毁主进程 Flutter Activity 甚至主进程被回收时，游戏进程仍有独立前台服务优先级。
  - `RuntimeSessionController`（逻辑在 `runtime-manager`）在 `:game` 中维护会话状态机，通过 Binder/AIDL 或 `LocalSocket`（文件描述符传递、权限校验、会话 nonce）向主进程提供 IPC；主进程存活时订阅状态流，主进程被杀后重开 UI 可通过扫描/绑定活跃会话重新接管。
  - 模式 A：启动确认进入可玩状态后调用 `finishAndRemoveTask`/`finish` 销毁主 UI（可配置是否杀主进程，默认只销毁 UI Activity 并释放其资源，不主动杀可能持有其他任务的主进程）；模式 B：主 UI 保留在后台继续展示状态与监控。
  - 会话状态与驱动/调频/下载快照采用原子写文件（`.tmp` + `fsync` + rename）持久化。异常重启后**默认提供恢复选项而不是自动加载旧世界**（防止世界损坏与循环崩溃）；只有 ModLoader 安装器等无界面幂等任务允许有限次数自动重试（参考 ZL2 的 15 分钟超时与 JRE 回退链）。
- 后果：不承诺“永久保活”；若系统（尤其是激进省电 ROM）杀掉 `:game` 进程，游戏随之结束，UI 能准确报告“被系统终止 / native 崩溃 / JVM 退出码”。安装器 `:jvm` 进程与游戏 `:game` 进程隔离，不采用 ZL2 安装器与游戏互相强杀的互斥模型（仅对共享全局实例目录加文件锁，防止同时写坏同一实例）。

## ADR-0004：JVM 生命周期与 GC 支持一律以二进制探针实测为准（Accepted）

- 背景：MC 26.4.1 已要求 Java 25；ZGC 在 JDK 21 与 JDK 23/24/25 的参数语义不同；Android/Bionic 的 HotSpot 移植对 GC 支持缺乏官方保证。
- 决策：
  - 内置/可下载运行时规划 **JRE 8、17、21、25**（`aarch64` 为第一优先级；`x86_64` 模拟器兼容；arm32 仅旧运行时可选）。
  - 按版本 JSON `javaVersion.majorVersion` 选择最低匹配 JRE，允许高级用户覆盖但经 `JVM Compatibility Checker` 给出红/黄/绿风险。
  - `GCManager` 对 G1GC、ParallelGC、ZGC、分代 ZGC 分别生成候选参数列表，**实际执行 `<java> <flags> -Xlog:gc:stdout -version` 探针**（超时保护），必须退出码 0 且日志包含对应收集器标识才标记支持。分代 ZGC 只有在探针确认分代模式启用后才显示可用。
  - 不盲目加 `-Xmx`、不强制 C2 线程数、不全局改 `nice` 优先级；采用基于 `MemAvailable`、cgroup 内存上限、native/图形保留内存的堆预算公式。
  - JIT/类加载优化优先验证低风险项（参数透传保护、classpath 长度优化、按 classpath 哈希隔离的 AppCDS 实验），并明确自定义 ClassLoader（Forge LaunchWrapper 等）对 CDS 的覆盖限制。
- 后果：少数 JRE 上 ZGC 开关会显示“当前运行时未验证支持”，这是刻意设计而非缺陷。

## ADR-0005：图形架构采用“四轴正交模型”，游戏自有 Vulkan 对象不被启动器越权管理（Accepted）

- 背景：Minecraft 26.2+ 官方原生 Vulkan、OpenGL→Vulkan 转译（Zink）、VulkanMod、GPU 驱动是四个不同层次；总纲要求区分它们，且列出 Vulkan Engine 的 Instance/Pipeline/Shader 等组件。
- 决策：四轴独立配置与校验（详见 `docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`）：
  1. 游戏图形 API（`OpenGL` / `NativeVulkan`，映射 `preferredGraphicsBackend` = `opengl` / `vulkan` / `default`）；
  2. 渲染器/管线实现（原版、VulkanMod、Sodium/Iris 等模组组合约束）；
  3. OpenGL 后端（游戏走 OpenGL 时：系统 EGL/GLES 路径、GL4ES、MobileGlues、ANGLE、Zink、VirGL 等）；
  4. GPU 驱动绑定（System、Turnip、实验 PanVK、插件驱动）。
- `VulkanEngine` 内部区分**探测/校验子系统**（启动器自建临时 `VkInstance` 查扩展、Features、`VkPhysicalDeviceProperties`、queue family surface 支持、内存属性，并在必要时做离屏/最小 swapchain 初始化）与**自有后处理/呈现子系统**（超分 shader、合成 pipeline、Vulkan 内存管理）。原生 Vulkan Passthrough 模式下，`VkInstance`/`VkDevice`/`VkSwapchain` 由游戏官方渲染器创建，启动器不越权接管。
- 驱动/Vulkan 探测放在**独立一次性 `:probe` 进程**执行（带超时和崩溃捕获），崩溃只标记该驱动/组合不可用，不拖垮启动器或游戏。
- 图形偏好支持：`AUTO`、`NATIVE_VULKAN_FIRST`、`NATIVE_OPENGL_FIRST`、用户强制指定；每次回退必须记录原因并在 UI 可见。

## ADR-0006：驱动管理分阶段承诺；静态 ELF 预检 + namespace 动态验证 + 快照回滚（Accepted）

- 决策：
  - 第一阶段先实现领域模型与本机可测的静态检查（SHA256、ABI、ELF `PT_LOAD` 16KB 对齐、`DT_NEEDED` 分类依赖检查），并在文档中定义实例绑定、配置快照、崩溃回滚契约。
  - 实际加载优先评估 **FCL 式 `android_dlopen_ext` hook + 隔离 namespace（继承 Vulkan loader namespace）** 与 **libadrenotools** 两条路线，在第二阶段用真机基准比较维护成本、API 版本兼容与 16KB 兼容。注意 libadrenotools 官方要求 `useLegacyPackaging=true`、内部私有存储路径、arm64；与 16KB 未压缩 `.so` 打包策略冲突必须实测取舍（风险 R-07）。
  - 驱动依赖白名单分两类：公开 NDK 库与 Android 系统/vendor 共享库（如 Turnip 实测的 `libcutils/libhardware/libnativewindow/libsync`），后者必须在目标 namespace 内验证可解析，不可一刀切拒绝也不可无视。
  - 驱动成功标准不是 `dlopen` 非空，而是：驱动探针实际加载成功 + `vkEnumeratePhysicalDevices` 返回预期设备且 `vendorID/deviceID/driverUUID` 匹配 + Vulkan 实例/设备与基本 Surface 能力满足目标游戏要求 + 游戏实际渲染存活观察窗通过。
  - Mali/PanVK 不承诺通用；PanVK 须绑定 `mali_kbase` 内核版本检查与单独驱动适配配置。

## ADR-0007：游戏画面安全区域采用“真实视口内缩 + 圆角圆弧几何约束 + 可配置用户边距”（Accepted）

- 决策：
  - 不使用纯全面屏无保护沉浸。游戏渲染容器（`TextureView`/`SurfaceView`）按计算出的安全视口矩形内缩，使**游戏 framebuffer 内部的左上角 F3 文本**物理位置进入安全圆内，而非只在系统 UI 层画个框。
  - 圆角计算基于圆角圆心 `(R, R)` 与半径 `R - safetyPadding` 的圆内约束（解析求最小对称内缩），同时叠加 `WindowInsets`（cutout/systemBars/必需区域）、横竖屏旋转、挖孔位置与用户自定义附加边距。
  - API 31+ 优先读取 `WindowInsets.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT)` 等；低版本或厂商未上报圆角时采用保守默认半径 + 设备档案 + 用户手动校准滑块。
  - 输入事件坐标必须按 `displayedTextureRect -> gameViewport` 逆变换（吸收 FCL `JVMActivity` 强制分辨率 letterbox 经验：显示区域与输入换算同源）。
  - 实时显示验收不以 F2 截图代替：用实体圆角遮挡模板叠加屏幕拍照/录屏外拍 + 游戏内 F3 锚点自动采样点截图（`PixelCopy` 检查游戏侧位置）双重验证；允许用户开启半透明“安全框参考线”调试模式。
- 后果：极限追求屏占比的用户会看到一定黑边，但可在不越过 F3 可见性硬底线的前提下微调。

## ADR-0008：下载文件校验采用“源哈希 + 本地 SHA-256 锁定”双轨（Accepted）

- 背景：Mojang 官方版本 JSON 中大量库与客户端文件提供的是 **SHA-1** 而非 SHA-256；发起人要求 SHA-256 与镜像安全。
- 决策：首次下载校验上游元数据提供的哈希（SHA-1/SHA-256，若有官方 SHA-256 优先使用）；验证通过后计算并写入本地实例锁文件 `integrity-lock.json` 的 SHA-256。后续修复、镜像下载与增量校验一律对照已锁定的 SHA-256，镜像源即使被劫持也无法替换字节。完整文件替换前不污染现有可用文件（先下 `.part` 校验通过后原子 rename）。
- 非关键整合包文件缺失标记 **`PENDING_REPAIR`（待修复）**，安装结果状态为 `READY_WITH_PENDING_REPAIRS`；关键文件（版本 jar、必要库、loader 核心 jar 等，由元数据与规则分类）缺失返回 `BLOCKED`，严禁显示“安装成功”。

## ADR-0009：超分与帧生成分模块、先空间后时间，B 模式优先探索进程内离屏呈现（Accepted）

- 超分（`UpscaleEngine`）与帧生成（`FrameGenEngine`）在接口、配置、开关、指标上分开，但共享可选的 `FrameContext`（颜色、深度、运动矢量、抖动、帧时间、同步 fence）。缺少深度/运动矢量时不得伪装成时间超分或基于真实运动矢量的插帧。
- 落地顺序：渲染分辨率缩放 + 空间超分（如双三次/Lanczos、RCAS 锐化、FSR1 类空间 pass）→ 评估时间超分（深度/运动矢量/抗抖动可得性）→ 屏幕空间估算插帧与运动矢量帧生成。
- A 模式：按渲染管线族（官方 OpenGL、官方 Vulkan、特定光影管线）逐个做适配器；不承诺所有 Mod 兼容。
- B 模式：优先研究在**自有 `:game` Activity 内**将游戏渲染到离屏 `SurfaceTexture`（降分辨率），再由启动器后处理 Surface 渲染到最终显示 Surface；这比 MediaProjection 录屏少一次跨进程编码/权限弹窗。MediaProjection 作为跨场景补充方案需处理 Android 14+ 单次授权单次 VirtualDisplay 限制与 `mediaProjection` 前台服务类型。B 模式输出明确标注“捕获级增强”，不保证所有游戏/驱动可用。

## ADR-0010：原生插件安全参考 VPL，但核心契约自建为可测模型（Accepted）

- Manifest 必含总纲全部字段；native/含原生代码的插件分发包必须有 SHA-256 与 Ed25519 签名验证，权限分级（只读配置类 vs 注入 native 库/执行脚本/修改系统参数/访问网络账号等危险类）。
- 对 **APK 型 native 插件**，第二阶段评估直接依赖或借鉴 ZL `VerifiedPluginLoad`（LGPL-3.0，证书信任链、Ed25519 签名信任列表、封禁优先、fail-closed、加载前复查）而非自造 APK 签名校验轮。对 **ZIP/tar 驱动包与资源插件**，用本阶段验证过的 Ed25519 detached 签名 + SHA-256 + 权限确认模型。
- GitHub Releases 只是分发渠道，不等于可信；危险权限必须交互确认，安装/更新采用 staging 目录 → 校验 → 原子切换 → 保留上一版本用于回滚。

## ADR-0011：原始总纲输入与阶段范围的确认（Accepted）

- 用户上传的 `总纲.json` 实为 UTF-8 纯文本（13903 字节、540 行），内容完整，包含第 378–380 行“非关键文件暂时缺失标记待修复、关键依赖缺失不得假装安装成功”，并明确要求**第一阶段先输出六项文档、不要立即生成整个项目全部代码**。
- 因此本阶段交付 = 完整目录与 `AI_CONTEXT` + 六项核心交付文档与分领域设计文档 + `tests/phase1/` 下 5 组小型可验证原型与测试报告。各业务根目录本阶段仅放职责/边界 `README.md`。

## ADR-0012：最低系统锁定 Android 11（API 30）、正式目标架构 `arm64-v8a`（Accepted — 发起人 2026-12-26 确认）

- 发起人答复第 3 条：“安卓11以上，64位V8a”。取代早期文档中的 `minSdk = 26` 建议值。
- 基线：`minSdk = 30`，`targetSdk` 按现代 Android 构建要求取最新稳定目标版本；正式对外支持 ABI 仅 `arm64-v8a`，`x86_64` 仅作 CI/模拟器辅助构建，不支持 32 位 `armeabi-v7a`。
- 积极影响：最低 API 30 已具备 memfd、现代 linker namespace 与 `WindowInsets` 行为基础，减少 API 26～28 兼容分支；但 Android 10+（含 API 30）的应用可写目录 `execve` 限制必须在 T-11/T-13 真机验证 JRE 启动方式（`JLI_Launch` 进程内启动或打包进原生库目录的启动器二进制），不能照搬 Linux 桌面直接 exec `data/` 下 `java` 可执行文件的做法。
- 真机测试矩阵：现有物理机覆盖 Android 12～17；API 30 底线通过官方 API 30 `arm64-v8a` 模拟器做冒烟门禁（不强求用户刷机降级）。

## ADR-0013：Distant Horizons（DH）免手动补库原生兼容包（供应链策略已被 ADR-0015 更新，信任红线保留）

- 背景：发起人第 8 条说明“ZSTD”实际指让 **DH（地平线 LOD Mod）直接运行无需手动补全库**。经上游源码与二进制核查，DH 在安卓失败由三层因素叠加：①桌面版 zstd-jni 链接 glibc `libpthread.so.0`（Bionic 无此库）；②DH 将 Java 包重定位为 `dhcomgithubluben.zstd`（JNI 需导出 `Java_dhcomgithubluben_zstd_*`）；③DH 将 `org.sqlite` 重定位为 `dh_sqlite`（JNI 符号 `Java_dh_1sqlite_*`），旧版 sqlite-jdbc（< 3.50.1.0）在安卓非 Termux 环境下平台检测错误。
- 决策：
  - 采用启动器管理的**一方 `mc-native-compat` 包**（优先本仓库 CI 固定源码 commit + NDK r28+ 交叉编译，16KB 页对齐，`DT_NEEDED` 不含 glibc soname），随实例识别 DH 自动下载/校验/注入 `-DZstdNativePath` 与 native 库路径；不篡改用户原始 DH JAR、不全局覆盖 `-Dos.name`。
  - 安全红线：不采用 ZL2 `NativeLibPlugin` 那种扫描本机其它 APK 且上游公开共享签名密码 `common_plugin.jks` 的信任方式；兼容包必须有 SHA-256 锁定与签名/清单校验、加载前 ELF 预检（复用 T-08 规则扩展 glibc soname 黑名单与 JNI 前缀检查）。
  - 启动前对未锁定组合做隔离进程原生自检（zstd 往返 + SQLite JDBC 读写），失败按 `dhVersionRange` 切换匹配兼容包版本（最多 1 次自动重试），并在日志诊断中识别原生崩溃特征自动恢复。
  - DH 能加载库不等于各渲染后端画面正常：纳入 MobileGlues / ANGLE / Turnip+Zink / 原生 Vulkan 真机矩阵与手机端 LOD 视距省电预设测试。详见 `docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`。

## ADR-0014：发起人对其余关键事项（D-04～D-07）的确认记录（Accepted — 2026-12-26）

- D-05 安全区：发起人确认默认“标准安全（圆角/挖孔自动计算 + F3 硬底线）+ 纯黑黑边”。
- D-06 账号：发起人确认只做 **Microsoft 官方 OAuth 登录 + 明确标注的本地离线账户**（不内置第三方 authlib-injector 皮肤站）。
- D-07 插件安全：发起人回复“安全就行”，按推荐安全底线执行（能执行代码/注入 native 的插件必须有效签名 + 权限确认 + 封禁永不放行；纯资源包放宽）。
- D-04 MVP 边界：发起人表示“不清楚你的意思”，团队已用通俗语言解释并按推荐默认边界执行——**先把“能装游戏、能装常用 Mod（含 DH 免手动补库）、登录能进世界、左上 F3 不被圆角挡住、切后台/关主界面游戏照跑、不闪退”的基础体验做扎实**；超分插帧、Root 调频、Bongo Cat 美化市场、AI Agent 远程控制等放在后续阶段逐步开放，不在第一版可玩版里打包票。

## ADR-0015：无电脑测试拓扑（iQOO KSU + Operit 本机执行）与 DH 社区插件内置预装优先（Accepted — 发起人 2026-12-26 第二次确认）

- 发起人最新条件：① 没有电脑；② iQOO `V2507A` 装有 **Operit** 且 Root 框架确认为 **KernelSU（KSU）**；③ 联想小新 Pad Pro 13 **确认无 Root**；④ DH 修复社区已有插件，要求**预装即可**；⑤ 要求输出整个当前项目供下载。
- 无电脑测试拓扑：
  - D-A（iQOO）真机编排与采集由 **Operit** 完成：Ubuntu 24 PRoot 终端跑 Python/Java 逻辑测试，**明确标注 PRoot/glibc 结果不等同于 Android Bionic**；安卓属性、页大小、Root `id`、后续 `am start`/`run-as` 拉起测试组件通过 **Android 原生 Shell（`/system/bin/sh` 与 `su`）**执行。默认脚本不调用 `su`，避免未经用户同意弹 KSU 授权框；`--probe-root` 显式传入才触发。
  - D-B（联想无 Root）与朋友设备 D-C1/D-C2：后续提供 `DeviceProbe.apk` **本机自测 + 导出 zip + 微信/QQ/互传分享**，彻底取消 USB/电脑 ADB 依赖；API 30 下限通过 GitHub Actions 云端模拟器验证，不要求用户有电脑或刷机。
  - 详细操作与可复制给 Operit 的提示词见根目录 `OPERIT_QUICKSTART.md`；本机探针脚本为 `tools/operit/android_device_probe.sh`。
- DH 社区插件预装策略（取代 ADR-0013 中“优先一方自研编译”的供应链顺序，保留其安全与运行时护栏）：
  - 采用 **`INTERNAL_NATIVE_BUNDLE`（启动器内部原生包预装）**：固定社区仓库 `ZalithLauncher/NativeLibPlugin` 分支 `plugin/zstd-jni-dhcompat` commit `0a3af836ef704f0e2275d0b1c167375dcd178e6a`（movte 提交、GitHub 签名验证有效），锁定 AAR SHA-256 `b08dab9d...` 与 arm64 `.so` SHA-256 `142005e9...`（已实测 16KB 对齐、双 JNI 符号、只依赖 `libm/libdl/libc`），随构建/首次运行把 `.so` 和 BSD-2 许可证释放到启动器私有目录并自动注入 `-DZstdNativePath`。
  - **不安装也不默认可信外部插件 APK**：因为该插件 APK 模板使用公开密码 `common_plugin` 的共享签名密钥，安装外部 APK 既不安全、又需要用户走系统安装确认且无法跨设备静默预装；内部原生包模式**无需 Root、无需安装 APK 权限、联想无 Root 平板同样可用**。
  - **SQLite 覆盖边界诚实分流**：社区 dhcompat AAR **只解决 zstd**。上游 DH `NativeRelocator` 缓存清单与新版打包资料显示新版 DH 已自带 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so`，此类版本配合 zstd 插件即可跑通；旧版 DH 若无此条目，仍需实例级 SQLite 原生兜底或明确提示不支持该旧版本（自研重编译降为兜底）。同时本机直接读取 `xerial/sqlite-jdbc` 最新 `OSInfo.java` 源码确认其新版 `isAndroid()` 通过 `java.runtime.name` / `uname -o` / `/system/lib(64)/libGLESv1_CM.so` 判断 Android（3.50.1.0 修复线）。
  - 工具实现：`tools/native-compat/prepare_preinstalled_bundle.py` 与 `plugin-manager/builtin-plugins/dh-zstd-dhcompat.lock.json` 已落地并通过单元测试（含固定 commit URL 真实 HTTPS 下载验证、坏哈希/路径穿越/4KB 对齐/glibc 依赖拒绝与失败不破坏旧版本）。

## ADR-0016：git 对象库外置（FUSE 约束）与 Mali/PanVK 驱动路线（Accepted — 2026-12-26）
- **git 对象库外置**：工作树位于 `/storage/emulated/0/MinecraftLauncher`（`/sdcard`，FUSE 文件系统），git 在该文件系统上写 loose object 失败。因此仓库以 `git init --separate-git-dir=/root/repos/MinecraftLauncher.git -b main` 建立，`.git` 为文本指针文件，真实 gitdir 与对象库在 `/root/repos/MinecraftLauncher.git`。约束：任何克隆/备份必须同时带走 gitdir；`git gc`/迁移请在 Linux（proot）侧执行；不要删除 `.git` 指针文件。
- **Mali 驱动默认策略**：系统 Mali 驱动（`mali_kbase_mt6991_r49` + 厂商 `libmali`）为**默认且唯一硬回退路径**；PanVK/Panfrost+zink 属**实验白名单**，仅在实例级显式开启，失败必须能回滚到系统驱动。
- **候选顺序**：`JimVulkan/mali-panvk`（MIT，源码可审计，唯一可进入发行链路评估）→ `zenithblue-oss/panvk-kbase-android`（多许可证，需按其 `NOTICE.md` 与 `LICENSES/` 逐项履行，含 GPL-2.0 WITH Linux-syscall-note 的 UAPI 头）→ 自建构建。`MrClone22/PanVK-Mali`（源码未发布，许可证缺位）与 `K11MCH1/AdrenoToolsDrivers`（无 LICENSE，含高通提取驱动）**不得进入发行链路**，仅可作本机实验对照或只读参考。
- **前置门禁（已满足，结论不变）**：2026-12-26 用最小 native 探针（`tools/kbase-probe/kbase_ver_probe.c`）调 `KBASE_IOCTL_VERSION_CHECK`（CSF nr 52）交叉验证，内核回写 `major=1 minor=30`，与 sysfs `r49p1-03bet0 (UK version 1.30)` 一致 → `UK/uAPI 1.30 < 1.34`，本机 G925 = panvk v13 **确实在 zenithblue 记录的 GPU hang 风险带**。同轮又用 `tools/kbase-probe/vk_probe.c` 对 zenithblue `panvk-kbase-v27.0.0`（Mesa 27.0.0-devel git-521d5e60aa，`libvulkan_panfrost.so` SHA-256 `96529f74…f63388`）做了直载 smoke test：instance 1.4.370、设备 `Mali-G925-Immortalis MC12`、`vkCreateDevice`/`vkCreateBuffer`/`vkAllocateMemory`/`vkBindBufferMemory` 全 `rc=0`（root 与非 root 一致，`PANVK_KBASE_TILER_IR=0` 亦通过）。**但** loader/AdrenoTools 包装路径、`vkCreateAndroidSurfaceKHR` 真实出图、长时高负载 GPU hang 复现仍未验 → 自定义 Mali 驱动继续只走实验白名单，不得作为用户可选项暴露，真机压测必须带 `PANVK_KBASE_TILER_IR` 开/关两组对照。
- **构建依赖**：`JimVulkan` 需 NDK ≥ r29（r28 在 gralloc 代码处失败）；`faux123` 记录 NDK 27.3/API 29。若确定走自定义驱动，CI 需提供对应 NDK 版本。

## ADR-0017：UI 技术基底裁决 —— fork ZalithLauncher2（Kotlin + Jetpack Compose），附录「采用 Flutter 实现」作废（**Proposed / 待发起人复核签字** — 2026-12-26 口头指示，尚无书面签署）　→　**【2026-12-26 第三轮：已被 ADR-0020 部分取代（D-UI-01 裁定 B = Flutter）】**

- **触发冲突**：`docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` v1.0 第 1／8 节写「采用 Flutter 实现，UI 与业务逻辑分离」，但发起人同轮口头指示「ui 这边我让你直接看 zl2 启动器的 github 链接，基本上只要在它上面做一些小修改就行」。两者不可兼得。
- **上游事实核查 `[已验证-上游源码]`（ZL2 = Kotlin + Jetpack Compose，无 Flutter）**：
  - GitHub `/languages`：Kotlin 8,066,596 / Java 2,096,674 / C 1,352,665 / Python 60,885 / Makefile 4,722 / C++ 2,040 —— **无 Dart**。
  - `settings.gradle.kts` 模块：`:ZalithLauncher`、`:LWJGL`（`:patches`、`:lwjgl-3.3.3`、`:lwjgl-3.4.1`）、`:LayerController`、`:ColorPicker`、`:CardGrid`、`:Terracotta`、`:InputMap`、`:Guide`、`:PetLib`。
  - `ZalithLauncher/build.gradle.kts`：`alias(libs.plugins.kotlin.compose)`、`buildFeatures { compose = true }`、`androidx.compose.bom` + material3 + `hilt-navigation-compose` + `coil-compose` + ktor + kotlinx-serialization；`compileSdk` 取变量、`minSdk = 26`、`targetSdk = 34`、`ndkVersion = "25.2.9519653"`。app 模块内有 **974 个 `.kt`**。
  - 上游 CI `.github/workflows/build.yml`：`ubuntu-latest` + JDK 21 + `gradle/actions/setup-gradle@v5` + `sdkmanager --install "ndk;27.0.12077973"`，matrix `arch = all/arm/arm64/x86/x86_64`。
- **决策**：以 **fork ZL2** 作为 UI 与业务基座；**附录第 1／8 节「采用 Flutter 实现」作废**，附录其余条款全部保留（横屏主线、主界面元素位置、全局设置 13 项、实例独立设置 19 项且须能看出继承/覆盖来源、ADB 与 Root 只在全局设置维护、下载源默认不内置并走独立文本配置文件且不得执行任意脚本、不重复开发 ZL2 已成熟功能、每页先交可运行原型、六条禁令）。
  - 若发起人坚持 Flutter，本条可被推翻，但必须二选一：「在 ZL2 上小改」⇒ Kotlin+Compose；「用 Flutter」⇒ 只能把 ZL2 当参考、不能在其上小改。
- **已执行（本轮）**：
  - fork 创建 **`Dsdkwe/ZalithLauncher2`**（public，`fork=true`，默认分支 `main`），上游基准 commit `be191e5d7c318ce0d8bb99ece44e6d91d7dadd79`（ZL2 `main`）。
  - 骨架提交 **`0d7a7eba71ad65d9b920489bd76dd738adfb329f`**（用 GitHub Git Data API 直接生成，避免在设备上全量克隆 1.18 GB）：
    1. `ZalithLauncher/gradle.properties`：`launcher_name`/`launcher_app_name` → `Aggregation`、`launcher_short_name` → `AGG`、`url_home` → 本仓库、`launcher_version_name` 2.9.3 → **0.1.0**、`launcher_version_code` 200053 → **1**。
    2. `ZalithLauncher/build.gradle.kts`：`applicationId` → **`com.dsdkwe.aggregation`**（原为 `com.movtery.zalithlauncher` + 后缀 `.v2`），**`namespace` 保持 `com.movtery.zalithlauncher` 不变**以缩小改动面；可与原版 ZL2 并存安装。
    3. 新增 `AGGREGATION_FORK.md`：fork 来源、改动清单、GPL-3.0 声明、**不向上游提 PR**（遵守上游 `AGENTS.md`）。
  - **无密钥构建已核实可用 `[已验证-上游源码]`**：缺 `LEGAL_DOCS_TOKEN` 时 `fetchLegalDocs` 只 warn「APK 不打包协议文本」不失败；`OAUTH_CLIENT_ID`／`CURSEFORGE_API_KEY` 经 `getKeyFromLocal` 缺省为空串。
  - 已手工 `workflow_dispatch` 触发 fork 的 `Build CI`（run id `51939571625`）验证云端出包能力。
- **影响**：T-11 中「升级 Flutter stable、`flutter doctor -v`」一项随本裁决作废；Android SDK/NDK 由 fork 的 CI 提供，本机（无 SDK）不需要装。Aggregation 本仓库 `launcher-ui` 等模块由「独立新建工程」改为「fork 内小改」，本仓库继续承担架构文档／ADR／探针工具的角色。
- **待办（裁决后执行）**：① 全局设置／实例设置的继承与覆盖模型如何落到 ZL2 现有 `Setting`/`Config` 体系；② 下载源改为「默认不内置 + 独立文本配置导入」需改造 ZL2 内置源与其格式（同时调查 FCL 下载源格式）；③ 上游 CI 的 5 架构 matrix 与本项目「仅 `arm64-v8a`」策略对齐。
- **云端出包验证结论 `[已验证-上游源码]`（2026-12-26 11:22 UTC）**：fork CI run `51939571625` 状态 `completed success`，5 个架构 job（all／arm／arm64／x86／x86_64）全部 success，产出 artifact：`debug apk (arm64)` 205.4 MB（id `17908572746`）、`debug apk (all)` 389.5 MB（id `17907869868`）、arm 196.9 MB、x86_64 211.4 MB、x86 186.5 MB；Release 上传步骤按条件 skipped。→ **fork 无自有 secrets 即可稳定出 Debug APK**，云端构建路线成立。
- **`applicationId` 变更安全性代码核实 `[已验证-上游源码]`**：`AndroidManifest.xml` 的 provider authority 全用占位符（`${packageName}.provider`、`${packageName}.document.provider`）；`provider/FolderProvider.java:79` 取 `context.getPackageName()`；全仓 code search 无写死 authority 字符串（唯 `zalithlauncher.v2` 命中在测试文件 `JvmExclusiveProcessTest.kt`）。→ 改包名不破坏 provider 链路（真机实装仍待验）。

### ADR-0017 复核稿（2026-12-26 第二轮，助手整理，**未代签**）
- **状态修正**：发起人本轮明确「ADR-0017 暂不视为已完成签署」。本条状态改为 **Proposed（待签字）**，此前文中出现的 "Accepted" 措辞以本行为准。
- **过时内容修正**：上文「待办（裁决后执行）」第 ③ 项（上游 CI 5 架构 matrix 裁剪）**已完成**——fork commit `1df16e02ebb41e6642b058db916fbaace37b5894`，`strategy.matrix.arch = ["arm64"]`；`workflow_dispatch` run `51941793992` 为 `completed success`，`jobs 1`（仅 `Build / build (arm64)`），artifact `debug apk (arm64)` 215,349,309 字节（id `17909198288`）。
- **仍未完成的两项待办**：① 全局/实例设置的继承与覆盖模型（本轮已开 PoC 分支，见 ADR-0018）；② 下载源「默认不内置 + 文本配置导入」改造与 FCL 格式调查。
- **新的未决冲突（D-UI-01）**：发起人本轮指示「UI 需求」时再次写入「UI 使用 Flutter，业务逻辑和主题分离」。这与本条裁决（fork ZL2 ⇒ Kotlin + Compose）不可兼得，**仍为二选一**：
  - 选 A（继续在 ZL2 上小改）⇒ Kotlin + Compose，Flutter 条款作废；
  - 选 B（用 Flutter 新建 UI）⇒ ZL2 只能当参考，不能在 fork 上小改，等于推翻本条。
  - 实质要求「业务逻辑与主题分离、为 Liquid Glass 预留主题能力」与选项无关，保留。
- **D-UI-01 裁决结果（2026-12-26 第三轮，发起人在会话中明确表态）**：发起人给出 5 条理由后选定 **B = 优先采用 Flutter 作为启动器 UI 技术栈**（详见下方 `ADR-0020`）。据此：
  - 本条「fork ZL2 作为 UI 与业务基座」以及「附录第 1／8 节『采用 Flutter 实现』作废」**两项被取代**；`Dsdkwe/ZalithLauncher2` fork 转为**参考实现 / 行为对照**，不再作为 UI 代码交付面；
  - 本条其余内容（GPL-3.0 合规要求、ZL2 上游事实核查数据、CI 不可用密钥即可出包结论、`applicationId` 改包名安全性核实）**继续有效**，作为 ADR-0020 的事实依据保留。
- **原待发起人签署栏（原件保留不动，未代填，未伪造签字）**：
  - 选择：☐ A（Kotlin+Compose / fork ZL2） ☐ B（Flutter 新建）
  - 发起人签字：____________ 日期：____________

## ADR-0018：实例设置「继承 / 覆盖」来源可见 + jvmArgs / gameArgs / javaRuntime 合并规则（Proposed — PoC 在分支 `poc/setting-origin`，待发起人评审）
- **背景**：附录 §4 要求「实例独立设置必须能看出该项是继承全局还是本实例覆盖」。上游 ZL2 只有部分字段做了「空串回退全局」，且回退逻辑散落在 `Version` 与 `GameLauncher` 两处，UI 无法得知来源。
- **上游事实（已核对源码，均在 fork `main` `1df16e02…`，文件已下载到本地 `/root/survey/zl2/`）**：
  - `VersionConfig.kt:63-76`：`isolationType` 用 `SettingState{FOLLOW_GLOBAL, ENABLE, DISABLE}` 三态；`javaRuntime` / `jvmArgs` / `gameArgs` 都是 `String = ""`。
  - `Version.kt`：`getRenderer/getDriver/getGraphicsApi/getRamAllocation/getControlPath/getCustomInfo/getTouchVibrateKind` 有全局回退；三态类字段通过 `versionConfig.isXxx()` 委托（内部 `SettingState.toBoolean(global)`，见 `VersionConfig.kt:235-249`）。
  - **更正上一轮记录**：`javaRuntime` 与 `jvmArgs` 的全局回退**确实存在，但在调用方**——`GameLauncher.kt:162` `version.getJvmArgs().takeIf { it.isNotBlank() } ?: GameSettings.jvmArgs.getValue()`、`GameLauncher.kt:362-363` `version.getJavaRuntime().ifEmpty { GameSettings.javaRuntime.getValue() }`；而 `Version.getJavaRuntime()/getJvmArgs()` 本身只返回实例值。`JvmLauncher.kt:76-80` 的 `useUserJvm` 分支直接用全局 `GameSettings.jvmArgs`。
  - `gameArgs` 在**已检查的 4 个启动链文件**（`GameLauncher/JvmLauncher/Launcher/GameLaunchFlow`）中**没有任何消费点**，只出现在 `VersionConfig`/`Version`/`StatefulVersionConfig`（存储与 UI）。GitHub code search 对本 fork 未索引（返回 0 命中，含已知串），因此**全仓核实未完成**。
- **决策（PoC 设计，已进分支付代码）**：
  - 新增 `SettingOrigin{INHERITED, OVERRIDDEN}` 与 `data class ResolvedSetting<T>(value, origin)`。
  - `Version.resolveXxx()` 系列：`resolveRenderer / resolveDriver / resolveGraphicsApi / resolveRamAllocation / resolveIsolation / resolveJavaRuntime / resolveJvmArgs / resolveGameArgs`，原 getter 改为取其 `.value`，**解析语义与原实现逐项等价**（行为零变化，仅多给出来源）。
  - **三项参数分别定义规则**（`InstanceArgMerger.kt`，纯函数）：
    | 项 | 类型 | 允许模式 | 合并规则 |
    |---|---|---|---|
    | `javaRuntime` | 单值路径 | 继承 / 覆盖 | 实例空 ⇒ 继承 `GameSettings.javaRuntime`；非空 ⇒ 覆盖。无合并冲突问题 |
    | `jvmArgs` | 参数列表 | 继承 / 覆盖 / 追加(APPEND) | 见下方 R1–R4 |
    | `gameArgs` | 参数列表 | 继承 / 覆盖 / 追加(APPEND) | 同 `jvmArgs`；全局项为**新增** `GameSettings.gameArgs`（默认空串，行为不变） |
  - **R1 不做无条件拼接**：`ArgMergeMode.OVERRIDE`（及旧配置非空）取实例串整体，**不并入全局**；只有显式 `APPEND` 才合并。
  - **R2 冲突按「键」判定**（`InstanceArgMerger.key`）：`-Xmx512m`→`-Xmx`；`-XX:MaxRAMPercentage=70`→`-XX:MaxRAMPercentage`；`-XX:+UseG1GC` 与 `-XX:-UseG1GC` 同键 `-XX:UseG1GC`（正负号归一，实例胜）；`-Dfoo=bar`→`-Dfoo`；`--add-opens=…`→`--add-opens`；其余 `-` 开头整 token 作键；非 `-` 开头用字面量作键。**同键全局项被实例项替换并产生 warning（不阻断启动）**。
  - **R3 重复去重**：字面完全相同的 token 只保留一份（`distinct()`），保持顺序（全局过滤后的 token 在前，实例 token 在后）。
  - **R4 分词与回写**：自研 `tokenize`（支持双引号包裹含空格的参数值）+ `join`（含空格的 token 重新加引号）。上游 `splitPreservingQuotes()` 的签名未核实，故不依赖它。
  - **旧配置迁移规则（mode == null）**：实例空 ⇒ `INHERITED`（取全局）；实例非空 ⇒ `OVERRIDDEN`（实例整体，不拼接）——与上游 `takeIf { it.isNotBlank() } ?: global` 逐字等价，**升级后老实例行为不变**。`gameArgs` 因全局项默认空，`INHERITED` 结果仍是空 ⇒ 行为不变。
  - **本 PoC 不改 `VersionConfig` 存储层**（不加 mode 字段、不动 Parcelable 字段顺序，避免握手失败风险）；持久化与 UI 三元下拉是下一侧工作项（`VersionSettingsLayout.kt:64/124` 已有 `SettingState.entries` 渲染先例）。
- **验证（截至 2026-12-26 第二轮）**：
  - 代码已提交到 fork 分支 `poc/setting-origin`，commit `39ec262b0eb6bcdc8b552eb38c97462f488c9be0`（`main` 未动，仍在 `1df16e02…`）。
  - 新增 12 个 JUnit 用例（`InstanceArgMergerTest.kt`），覆盖：旧配置空值/非空迁移、FOLLOW_GLOBAL 忽略实例、OVERRIDE 空值回退、APPEND 同键实例胜并出 warning、字面去重、`-XX:+/-` 同键归一、引号值分词回写、`key()` 归一化。
  - CI 结果见 `AI_CONTEXT/CURRENT_PROGRESS.md`；**本机无 Android SDK，单测未经本机执行**。
  - **fork CI 实测结论（2026-12-26）**：POC Unit Test run `51944058350`（commit `732aaf02`）= `completed success`（`BUILD SUCCESSFUL in 3m 35s`，12 个 JUnit 用例全过）；Build CI run `51944058343` = `completed success`（PoC 分支全量 assembleDebug 通过）。首轮 run `51943387001` 为 failure，原因**仅为测试自身断言写错**（`join()` 对整个含空格的 token 加引号，实际产物是 `"-Dmsg=hello world"`），已在 `732aaf02` 修正；首轮 Build CI `51943386995` 也为 success。
  - **真机行为：仍未验证**（不得宣称可用）。

## ADR-0019：凭据（PAT）泄露事件与处置（记录，2026-12-26）
- **事实**：一个 GitHub PAT（`ghp_…`，作用域覆盖 `Dsdkwe/Aggregation`、`Dsdkwe/ZalithLauncher2`）被以**明文**写入 `/root/dl2.sh`、`dl3.sh`、`dl4.sh`、`dl5.sh`、`dl9.sh`、`dl10.sh`、`dl11.sh`、`resume_apk.sh`、`clean-github-token.sh` 共 9 个 shell 脚本，并且以 `curl -H "Authorization: Bearer <token>"` 的形式出现在**正在运行的进程命令行**（`pgrep -a` 可读）。
- **排查范围与结论（2026-12-26 第二轮实测）**：
  - 9 个脚本均已就地脱敏为 `ghp_REDACTED`（`grep -c 'ghp_[A-Za-z0-9]{10,}'` 无残留）。
  - 运行中的 curl 进程已 `pkill`，改用 `-H @/root/agg-apk/.h`（header 文件，chmod 600）后重启下载；新启动的命令行经 `pgrep -af` 复查**无明文**。
  - Aggregation 工作区 `grep -rIl 'ghp_|github_pat_'` = 0 命中；该仓库 git 历史 `git log --all -S'ghp_'` = 0 命中；fork 仓库从未提交过含 token 的文件。
  - 唯一存 token 的文件是 `~/.git-credentials`（权限 `-rw-------`，内容形如 `https://Dsdkwe:ghp_****@github.com`）——这是预期位置。
  - **不可消除的暴露面**：token 曾在 AI 会话上下文与工具输出（`pgrep` 回显）中出现，**视为已泄露**。
- **处置结论**：**必须吊销并重签**（见 docs 中轮换步骤）。在轮换完成前，不使用该 token 做新的写操作。
- **轮换步骤（发起人手动在 GitHub 完成）**：
  1. GitHub → Settings → Developer settings → Personal access tokens → 找到对应 token → **Revoke/Delete**。
  2. 新建 token，优先 **Fine-grained PAT**，只勾选 `Dsdkwe/Aggregation` 与 `Dsdkwe/ZalithLauncher2` 两个仓库；权限最小集：Contents (Read & Write)、Actions (Read & Write)、Metadata (Read)。过期时间取最短（如 30 天）。
  3. 把新 token 写入 `~/.git-credentials`（`chmod 600`），**不要**写入任何脚本/命令/仓库文件。
  4. 之后所有脚本一律从 `~/.git-credentials` 读，或使用 `curl -H @header_file`，禁止 `-H "Authorization: Bearer $TOKEN"` 出现在命令行（`/proc/*/cmdline` 对同用户可读）。
- **纪律（写入 PROJECT_KNOWLEDGE_BASE）**：token 不得出现在脚本、日志、git 提交、命令行参数中。

### ADR-0019 补记（2026-12-26 第三轮：新 PAT 的权限与暴露面）
- **新凭据已落盘**：`~/.git-credentials` 已改为**新的 fine-grained PAT**（`github_pat_…`，120 B，`-rw-------`），`GET /user` 返回 `login Dsdkwe`，属主正确；旧 `ghp_…` 是否已在 GitHub 侧 Revoke **仍未确认**（需发起人自查）。
- **新 PAT 的权限边界（实测）**：
  - 可见仓库 9 个：`Aggregation`、`AliveAI`、`ZalithLauncher2`、`FCLDriverPlugin`、`NativeLibPlugin`、`aliceincradle_mosaicpatch`、`iqoo-temp-root`、`Manage`、`panvk-kbase-android-g925`。
  - **无建仓权限**：`POST /user/repos` → `403 Resource not accessible by personal access token`。⇒「新建独立 UI 仓库」路线不可用，Flutter 原型改落在本仓库已预留的 `launcher-ui/prototype/`。
  - **无写入权限**（历史记录）：`PUT /repos/Dsdkwe/Aggregation/contents/...` → `403 Resource not accessible by personal access token`；`git push origin main` → `remote: Permission to Dsdkwe/Aggregation.git denied to Dsdkwe. (403)`。**注意**：`GET /repos/...` 返回的 `permissions.admin/push == true` 是**用户对仓库的权限**，不代表 token 的授权范围，不可据此判断可写。**【2026-12-26 第四轮更新】写权限已由发起人侧解决：`git push origin main` 成功（`eb7b03b..337c01b`），CI 随即运行并全绿；发起人明确指示「PAT 的事别再追，只要不把 token 写进仓库」——仓库与全历史已扫描确认**无任何可用凭证**（仅脱敏占位文本）。**
  - ⇒ 当时的结论（**已过时**）：该 token 只具备**读**能力，需补勾 **Contents: Read and write**（推送 workflow 还需 **Actions / Workflows: Read and write**）。**第四轮实测：写权限现已可用，push 与 CI 均正常**；此项不再阻塞，仅留档。
- **暴露面未消除**：该 fine-grained token 的明文已在会话上下文中出现过，**仍按已泄露处理**；建议直接吊销重签，并按上节「轮换步骤」第 2 条补齐权限与最短过期时间。

## ADR-0020：D-UI-01 裁决 —— 启动器 UI 技术栈改用 Flutter；Kotlin 保留为系统侧运行时桥（**Proposed / 待发起人书面签字** — 2026-12-26 会话明确表态，尚未书面签署）

- **背景（D-UI-01 冲突闭环）**：ADR-0017（fork ZL2 ⇒ Kotlin + Jetpack Compose、Flutter 条款作废）与 `docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` 条款 12（UI 使用 Flutter、业务逻辑与主题分离）不可兼得。
- **发起人裁决（2026-12-26 第三轮，会话内明确表态）**：**优先采用 Flutter 作为启动器 UI 技术栈**。理由（发起人给出，原文要点）：
  1. 未来要做 **Liquid Glass** 视觉主题；
  2. 需要**统一管理**横屏 UI、组件、动画与主题；
  3. UI 必须与 **Kotlin/Java/C++ 底层运行时解耦**；
  4. 需要调研 `Kyant0/AndroidLiquidGlass` 与 `fluid_glass` 的 Flutter 移植可行性；
  5. 优先验证 **Impeller 下 Shader / 折射 / 模糊 / 动画**性能。
- **同时下达的三条硬约束**：
  1. **液态玻璃效果不得与业务逻辑绑定**（玻璃只是 presentation 层外观）；
  2. **Kotlin 保留**，继续承担系统服务 / 权限 / ADB / Root / Activity / Service / JNI 桥接；
  3. 更新 D-UI-01 与 ADR-0017，**生成待发起人确认的决策记录，不得伪造签字**。
- **决策（状态 Proposed，待签署）**：
  - **UI 栈**：启动器主界面用 **Flutter**（Dart）实现，独立于游戏运行时；游戏 Activity 与游戏内悬浮层仍走原生（ADR-0002 未变）。
  - **系统侧**：**Kotlin 保留**，负责 System Service、运行时权限、ADB、Root、Activity/Service 生命周期、JNI/C/C++ 桥接；Flutter ↔ Kotlin 的边界是**版本化 `ControlApi`（MethodChannel/EventChannel）**，UI 不得直接触碰 JVM 参数拼接、`-Xmx`、GC 探针、ELF 解析、sysfs 读写、Vulkan 创建、SHA/Ed25519 校验（与 `launcher-ui/README.md` 既有硬边界一致）。
  - **主题/玻璃层**：`GlassTokens`（`ThemeExtension`）+ `GlassEngine`（`FragmentProgram`/`ImageFilter.shader`）自成一层，**只读 `UiSettings` 外观字段，不依赖任何业务状态**；业务逻辑不得反向依赖玻璃层。
  - **降级为第一等公民**：`GlassQuality{off, lite, balanced, full}` 四档；`full` 才启用折射 shader，且必须同时满足 `ui.ImageFilter.isShaderFilterSupported`（上游源码：`=> _impellerEnabled`）、shader 已加载、盒子尺寸有效，任一不满足**返回 `null` 并由 Widget 回退到 blur+tint，不抛异常**。
  - **依赖策略**：原型阶段**零外部 UI 依赖**（仅 Flutter SDK + `flutter_lints`），液态玻璃自绘；`fluid_glass` 记为候选库，是否引入待真机性能实测后决定（其许可与 Impeller 硬要求需一并评估）。
- **调研结论 `[已验证-外部文档 / 上游源码]`**：
  - `Kyant0/AndroidLiquidGlass`：Compose Multiplatform，Apache-2.0，release 2.0.2，Kotlin 99.7%；**不提供高层组件**（按钮/开关/滑块/底部标签需自行实现）；底层是 Android 13+ AGSL `RuntimeShader`；文档站 `kyant.gitbook.io/backdrop`。⇒ **不能直接作 Flutter 依赖**（与 ADR-0002 一致）。
  - `fluid_glass` 0.6.1（pub.dev）：自称 `AndroidLiquidGlass`（backdrop）+ `Kyant0/Shapes` 的 Dart 移植，**折射/高光走 fragment shader + `ImageFilter.shader`，需要 Impeller**；后端不支持时 `isRuntimeShaderSupported()` 返回 `false` 并**自动降级为 blur/tint 而非报错**；含 `LiquidButton/LiquidPanel/LiquidBottomTabs/LiquidSettingsSection/LiquidSwitchTile/LiquidSliderTile` 等成品组件；两条用法约束：Backdrop 必须显式传入（无 inherited lookup）、包裹玻璃的 `Stack` 需 `clipBehavior: Clip.none`。
  - Flutter 官方 fragment shaders：`.frag` 在 `pubspec.yaml` 的 `shaders:` 段声明，由 `flutter`/impellerc 编译进 asset；`ImageFilter.shader` **仅 Impeller 支持，Skia 下会 `throw UnsupportedError`**；ImageFilter 的 shader 有**两个引擎自动填的 uniform**——第一个 `sampler2D` = 输入图像、第一个 float（必须 `vec2`）= 图像宽高，**Dart 侧不得设置**；`IMPELLER_TARGET_OPENGLES` 下采样纹理需 y 翻转；不支持 UBO/SSBO/uint/bool，只支持 `sampler2D` 与两参数 `texture()`。
  - 上游源码核实（`engine/src/flutter/lib/ui/painting.dart`，已下载 `/root/uicheck/painting.dart`）：`static bool get isShaderFilterSupported => _impellerEnabled;`；`ImageFilter.shader(FragmentShader shader, {FilterQuality filterQuality = FilterQuality.none})`；`FragmentShader` 提供**按名取槽位** `getUniformVec2/getUniformFloat/getUniformVec4(...) → *Slot`（槽位有 `set(...)`），原型据此**按名设值而不按索引**。
  - api.flutter.dev 页脚显示查阅时 stable 为 **3.50.4（2026-12-21）**；`launcher-ui/README.md` 里「本机 Flutter 3.0.0 过旧」的记录随之更新（本机无 Flutter/Dart，工具链一律走 CI）。
- **本轮产出（原型，`launcher-ui/prototype/`，提交 `1170e24`；**后续已随 `337c01b` 一同推送成功**，见下方「首次云端运行结果」）**：
  - 结构：`shaders/glass_refract.frag`（77 行，SD 圆角盒 SDF 折射 + 三通道色散 + 内缘高光，uniform 顺序严格满足引擎契约）；`lib/glass/{glass_quality,glass_engine,glass_widgets}.dart`；`lib/theme/{glass_tokens,app_theme}.dart`；`lib/state/ui_settings.dart`；`lib/pages/{main_page,settings_page,home_shell}.dart`；`lib/main.dart`；`test/{glass_quality_test,shell_smoke_test}.dart`；`pubspec.yaml` / `analysis_options.yaml` / `.gitignore`。
  - 覆盖的验证目标：横屏主界面（按附录 §2 锚点布局）、液态玻璃按钮与面板、玻璃底部导航、设置页面、主题切换（浅色/深色/跟随系统 + 4 主题色）、低端设备降级（四档 + 设备探测 `DeviceProbe` + 非 Impeller 自动回退提示）。
  - CI：新增 `.github/workflows/flutter-prototype-ci.yml`，两个 job —— `analyze-and-test`（`flutter analyze --no-fatal-infos` + `flutter test`）、`android-debug-apk`（`flutter create --platforms=android` 后 `flutter build apk --debug --target-platform android-arm64`，**唯一能真实经 impellerc 编译 `.frag` 的通道**）。
- **`[已验证-CI]` 首次云端运行结果（2026-12-26，第四轮更新）**：`git push origin main` 已通（`eb7b03b..337c01b`）；`flutter-prototype-ci` run **`51948139328`**（head `337c01b`）= **`completed success`**，`analyze-and-test` 与 `android-debug-apk` 两 job **每一步骤 success**（pub get / analyze / test / JDK 17 / generate android scaffold / build debug APK arm64 / upload artifact）。⇒ **77 行 `.frag` 确实经 `impellerc` 编译成功**，shader 契约（首 `vec2 uImageSize` + 首 `sampler2D uBackdrop`）与 `flutter analyze`/`flutter test` 均在真实引擎上通过。artifact `ui-prototype-debug-apk` 40.18 MB（id `17912635524`，过期 2027-01-09）。故「首个 CI run 失败属预期内」这一预判**未发生**，已作废。
- **未验证（不得宣称可用）**：
  - 本机**无 Flutter/Dart 工具链**，Dart 代码编译**只发生在 CI**，本地从未编译；
  - 真机 Impeller 下的折射/模糊/动画**帧率、功耗、发热**全部**未实测**（APK 尚未装机）；降级档位的实际观感**未实测**；`pickGlassQuality` 的核数/内存阈值**为初值，待真机实测调整**；
  - `subosito/flutter-action@v2` 的 `channel: stable` **未锁版本**（实际解析版本见 CI "Toolchain versions" 日志，待发起人决定是否写死 `flutter-version`）。
- **后果**：
  - ADR-0017 的「fork ZL2 作 UI 基座」被取代，`Dsdkwe/ZalithLauncher2` 降级为**参考实现**；其 **GPL-3.0** 代码**不可**直接搬进 Flutter 工程（只能参考重写；若确要复用 Kotlin 侧代码，仍需逐文件登记来源 commit 并遵守 Section 7）。
  - 新开工作项（待发起人确认）：Flutter 侧 `ControlApi` 契约、Kotlin 侧宿主插件（`FlutterActivity`/`FlutterEngine` 复用、`:game` 进程与 CHANNEL 边界）、Flutter 工具链版本锁定（写死 `flutter-version` 而非 `channel: stable`）、真机性能基线测量方案。
  - 成本提示：放弃 ZL2 现有的 974 个 `.kt` 成品 UI，UI 层需从零重写；换来的是 UI 与运行时的彻底解耦与 Liquid Glass 视觉自由度。
- **待发起人签署（留空，不代填，不伪造）**：
  - 是否确认本决策：☐ 确认采用 Flutter（ADR-0020） ☐ 改用 A（Kotlin+Compose / fork ZL2）
  - 发起人签字：____________ 日期：____________

### ADR-0017 / ADR-0020 第五轮复核稿（2026-12-26，助手整理，**未签署、未代签**）
- 两条 ADR 的**状态不变**：`Proposed / 待发起人书面签字`（ADR-0017 另被 ADR-0020 部分取代）。本轮**未**把任何一条改为 Accepted，**未**填写任何签字栏与日期。
- 本轮唯一闭环的待定项：CI 的 `subosito/flutter-action@v2` 已从 `channel: stable` 锁定为 `flutter-version: 3.50.4`（= run `51948139328` 实测通过版本），Dart 随之锁为 3.14.4。
- 仍未验证（不得宣称可用）：真机 Impeller 下的帧率 / 功耗 / 发热 / 降级观感；`pickGlassQuality` 阈值仍为初值。真机数据入口为 `docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`。
- `fluid_glass` 本轮结论：兼容但不引入，维持零外部 UI 依赖（复议条件见 `docs/ui/FLUID_GLASS_EVALUATION.md`）。
- 本轮新增待审核文件：`docs/ui/ADR-0017_0020_REVIEW_DRAFT.md`（含三条待裁决项与**空白**签字栏）、`docs/ui/GLASS_QUALITY_TIERS.md`、`docs/ui/FLUID_GLASS_EVALUATION.md`、`docs/ui/BUILD_RECORD_337c01b.md`、`docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`。
### 第五轮 CI 验证补记（2026-12-26，助手，**仍未签署任何 ADR**）
- 提交 `f4d968a` 已推送 `main`；`flutter-prototype-ci` run `51955305140` 两个 job **全 success**：`analyze`/`test` 通过、`Enforce landscape orientation in AndroidManifest` 成功（artifact 中 `6: <activity android:screenOrientation="sensorLandscape"`）、`Record toolchain versions` 成功。
- 第 4 条（锁定 Flutter 版本）从此不是「待验证的改动」，而是**已由 CI 验证生效**的事实：两 job 实际使用 3.50.4。
- 第 2 条的 Gradle 版本证据缺口已补：`ui-prototype-build-info/toolchain.txt` 给出 Gradle **9.5.0**、AGP **9.3.1**、Kotlin **2.4.20**、JDK **17.0.21.1 (Temurin)** 字面值；原「推断」标注已撤销。
- **未变**：ADR-0017 / ADR-0020 仍 `Proposed / 待发起人书面签字`，签字栏留空；真机帧率 / 功耗 / 温度 / 降级观感仍为**全未实测**。
