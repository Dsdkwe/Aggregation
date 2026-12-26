# 2. 开源项目调查清单（源码级核查）

调查日期：2026-12-26。调查方式：`git clone --depth 1 --filter=blob:none`、指定分支拉取、codeload tarball 源码离线检索、LICENSE 原文核对、官方文档/官方版本 JSON 核查，以及本机 `readelf`/Python ELF 解析实测。所有 commit SHA 均固定，避免上游后续变动导致结论失真。

---

## 2.1 生态格局总览（相比“Pojav / FCL / ZL2 三分”的旧认知有重要变化）

1. **PojavLauncher 原仓库进入历史维护终点**：`PojavLauncherTeam/PojavLauncher` 最后提交停在 **2025-09-23**（commit `b12ad048...`）。社区资料与 Amethyst/FCL 官方说明均指向 **Amethyst-Android（`AngelAuraMC/Amethyst-Android`）** 作为原班/后继延续方向之一，持续发版（检索到 2026-07 的 1.1.7 发布索引，代码最新 commit 2026-11-23，支持到 26.3-snapshot 的 README 描述）。**2026-12-26 复核（已认证 REST API 直读，证据标签由“高置信社区事实”升级为 `[已验证-上游源码]`）**：`archived=true`、`pushed_at=2025-09-23T20:12:28Z`、默认分支 `v3_openjdk`、HEAD `b12ad048157b`、license `LGPL-3.0`、9612★，仓库 description 原文即写 `Succeeded by https://github.com/AngelAuraMC/Amethyst-Android`。同批复核：Amethyst 2553★/LGPL-3.0/HEAD `9423d6054115`；ZL2 2509★/GPL-3.0/HEAD `be191e5d7c31`（2026-12-24）；FCL 5443★/GPL-3.0/HEAD `b39b64cbad0b`（2026-12-26）；Kyant0/AndroidLiquidGlass 5299★/Apache-2.0/默认分支 `kmp`/HEAD `28df770f7a7b`。
2. **FCL 后端与官方自我定位已更新**：FCL 官方文档站（`fcl-team.github.io/docs/intro`）写明“基于 **HMCL 的启动器内核与 Amethyst-Android 游戏后端**”，网站列出内置 Java **8/17/21/25**、VirGL/Zink/MobileGlues 渲染器与渲染器/驱动插件。源码树保留 `FCL`（UI/壳/桥）、`FCLCore`（HMCL 启动器核心与下载任务）、`FCLLibrary`（控件）、`LWJGL`、原生 JNI（SDL、JLI、driver hook、vkshim 等）。不再只是简单“Pojav 套壳”。
3. **ZL2 是另一条活跃分支**：Jetpack Compose 全新 UI + 自定义游戏后端整合，最后核查提交为 **2026-12-24**，开发非常活跃。进程模型、驱动/渲染插件体系、Vulkan 检测器与 FCL 高度相似（共享部分代码血统，如 `VulkanCapabilities`/`VulkanDependency`/`vulkan_checker.c`、`kopper-zink`、`MobileGlues` AAR、`libvulkan_freedreno.so`），且带有自己的 `LWJGL` 源码/patches 与 `PetLib`。
4. **Minecraft 官方自身已引入实验性 Vulkan**：2026-06-16 正式版 **26.2** 加入官方 Vulkan 后端，官方版本已进入 **26.4.1**（2026-12-17，要求 **Java 25**）。因此 2026 年底立项的下一代启动器，不能把图形路线只押注在“GL4ES vs Zink vs VulkanMod”老三样上，而必须原生支持官方 Vulkan 后端、转译后端和 Mod 渲染器之间的正交组合。

---

## 2.2 详细项目调查表

### 2.2.1 Amethyst-Android（以及 PojavLauncher）

- 官方仓库：https://github.com/AngelAuraMC/Amethyst-Android ；旧仓库 https://github.com/PojavLauncherTeam/PojavLauncher
- 核查版本：Amethyst `9423d6054115767b56de7ed0b83ed18fc1eba3c2`；Pojav 最终快照 `b12ad048157b3aa255d078c235dd4571e1900309`。
- 许可证：两者当前快照 LICENSE 均为 **LGPL-3.0**（Pojav 更早时期 commit 与部分 README 文案曾写 GPL-3.0，复用旧 commit 必须单独核对）。
- 主要语言与 UI：Java + C（JNI）为主，传统 Android View/AppCompat UI（非 Compose，非 Flutter）。
- 运行时架构（源码证据）：
  - `AndroidManifest.xml`：进程 `:launcher`、`:game`（`MainActivity`）、`:gui_installer`（`JavaGUILauncherActivity`）。
  - `JREUtils.java`（`utils/JREUtils.java`）与 `jre_lwjgl3glfw`：动态 `dlopen` `libjli.so`/`libjvm.so` 等；`jni/jre_launcher.c` 用 `JLI_Launch` 在进程内运行 JVM，信号处理器重置与 `SIGABRT` waiter 线程。
  - LWJGL：内置自定义 LWJGL 3.3.3 / 3.4.1 与 GLFW 适配（`jre_lwjgl3glfw` 模块），`scripts/patch_vulkanmod.sh`（存在 VulkanMod 相关处理脚本）。
  - 渲染相关：源码内置 `MobileGlues-release.aar`、`kopper-zink-release.aar`、`libvulkan_freedreno.so` 等二进制组件；`Tools.java` 为 Java 模块系统添加多条 `--add-opens`（`java.base/java.util`、`java.desktop/java.awt`、`sun.font`、`sun.java2d`、`java.lang.reflect`、`java.net` 等）以兼容模组。
  - JRE：README 声明 OpenJDK 8/17/21（ARM32/ARM64/x86/x86_64），JRE 通过 CI 产物打包到 `assets/components/jre/`。
- 优势：LWJGL/GLFW bionic 适配、输入管线、Hook 退出/崩溃处理、原生 OpenGL 桥接经过多年大量真机验证；LGPL-3.0 相对 GPL 更容易以动态链接/独立运行时方式被复用。
- 局限（对本项目而言）：启动器 UI、设置全局偏好（如 `PREF_RAM_ALLOCATION` 全局值）、渲染器选择、生命周期散落在 `MainActivity`/`Tools`/`LauncherPreferences` 与全局静态状态中；JVM 与游戏宿主耦合在单个 Activity 进程（一个进程一次 JVM 生命周期）；缺少细粒度按实例 GC/JIT/内存压力管理与驱动快照事务模型。
- 本项目建议：
  - **优先复用/派生**：LWJGL bionic native 适配层、JRE 打包/桥接经验、LWJGL/GLFW Hook、输入协议与 native hooks（保留 LGPL 许可与版权，按模块边界隔离）。
  - **不直接照搬**：全局静态偏好 + Activity 直接拼装 JVM 参数的方式；改为我们的 `jvm-engine` / `runtime-manager` 生成显式、可快照、可测试的 `LaunchPlan`。

### 2.2.2 FoldCraftLauncher（FCL）

- 官方仓库：https://github.com/FCL-Team/FoldCraftLauncher ；官方文档：https://fcl-team.github.io/docs/intro
- 核查版本：`b39b64cbad0b07b91aad204378d80b35c1014edc`（2026-12-26）。
- 许可证：**GPL-3.0**。源码含 HMCL 衍生包 `com.tungsten.fclcore.*`（文件头保留 huangyuhui GPL-3.0 声明）与 Amethyst/Boat 桥接痕迹。README 还包含 `ZipFileSystem` 等子模块。
- UI：Java/Kotlin 混合 + 自研 `FCLLibrary` 控件体系（非 Compose 为主）。
- 运行时与游戏宿主（源码证据）：
  - 游戏 Activity 为 `JVMActivity`（进程 **`:jvm`**），崩溃页 `JVMCrashActivity` 在 **`:crash`**；渲染容器为 `TextureView`（`SurfaceTextureListener`），集成 SDL (`SdlBridge`)、`DrawerLayout` 侧边菜单 `GameMenu`/`JarExecutorMenu`。
  - `GameService`（`com.mio.service.GameService`）在同一 `:jvm` 进程运行前台服务（`START_NOT_STICKY`、API 34+ `specialUse`），职责注释清晰：提升进程优先级防止切后台被回收。
  - 分辨率 letterbox：`applyForceResolutionLayout()` 按固定宽高与缩放修改 `TextureView` 宽高与 `x` 偏移，`OnGlobalLayoutListener` 在窗口尺寸稳定后重算；触摸输入按相同 letterbox 基准换算。
  - 高刷屏维护：监听 `DisplayManager.DisplayListener` 防止系统智能刷新率中途降档，重新请求刷新率（带 1s 冷却）。
  - 启动参数：`FCLGameLauncher extends DefaultLauncher`（HMCL `DefaultLauncher`）。`DefaultLauncher` 中默认强制 `UseG1GC` 代码被注释；`FCLGameLauncher` 生成 `options.txt`（默认关 Forge splash `enabled=false`、语言修正等）；`LauncherHelper.kt` 写 `preferredGraphicsBackend` 到 `options.txt`（选项 `"default"/"opengl"/"vulkan"`）。
  - 官方 Vulkan 后端适配：源码注释明确指出 26.2 早期 FML 加载屏在 Vulkan 下会崩/冻、26.3+ 扫描期 gralloc 锁与启动器 UI present 互堵导致 ANR，因此非 OpenGL 后端时修改 `fml.toml` 根作用域 `earlyWindowControl = false`（有单测 `FCLGameLauncherTest`）。
- 下载系统（源码证据 `FCL/src/main/java/com/tungsten/fclcore/task/`）：
  - `FileDownloadTask.java`：用 1 字节 `Range: bytes=0-0` 探测 Range 支持并核对 `Content-Range` 总大小；分段请求核对 `Content-Range` 以 `"bytes " + from + "-"` 开头且总长一致；`FetchTask.java` 提供并行任务框架与单流回退条件（服务端不支持 Range、剩余量过少）。
  - 工程化测试：`src/androidTest` 中存在 `DownloadProvidersTest`、`FileDownloadTaskTest` 等测试。FCL 下载体验在中文社区口碑好，**其 Range 探测、Content-Range 严格校验、分段状态与多镜像 Provider 思想值得直接借鉴或合规复用 FCLCore 模块**。
- 插件与驱动体系（源码证据）：
  - `com.mio.plugin`：`AbstractPlugin` 扫描已安装插件 APK 的 `metaData`（`META_PLUGIN`）→ `DriverPlugin`（`driver`、`driver_lib` 默认 `libvulkan_freedreno.so`、`driver_gpu` 默认 `adreno`，支持 `mali`/`any`）、`RendererPlugin`、`NativeLibPlugin`、`FFmpegPlugin`。
  - `MioLibPatcherManager`：通过 `-javaagent` 与系统属性开关（如 `alc10`、`asmBackport`、`sablerapier`）提供运行时补丁——说明现有生态用 javaagent/ASM 后门处理老 ASM、特定 mod 字节码问题，这对模组兼容很重要（但默认开关策略须按兼容性证据管理）。
  - `DriverPlugin` 从插件 APK 的 `nativeLibraryDir` 取驱动路径——好处是 `.so` 由系统包管理器解压到私有目录；注意点是我们用 `nativeLibraryDir` 同时受 16KB 未压缩对齐和 `extractNativeLibs` 配置影响。
- `VulkanCheckManager`/`VulkanDependency.kt`/`vulkan_checker.c`：实现了比“只看版本号”更细的检测设备、驱动状态缓存与版本区间评估；但也暴露了 FCL 用 `vkshim` 补 divisor 扩展和模拟 `fillModeNonSolid` 的复杂妥协——**shim 补丁层本身是维护负担与兼容性风险源，我们应保持默认原生能力诚实暴露，只有经测试证明无损的兼容项才启用**。
- 驱动 native 加载（源码证据 `jni/driver_helper/internal_android_dlopen_hook/driver/hook.c` 与 `jni/androidnsbypass`）：hook `android_dlopen_ext` 与 `android_load_sphal_library`，创建隔离 `custom-driver-NS` 继承调用方 loader namespace，支持 `DRIVER_PATH`/`DRIVER_LIB`，导出 `fcl_linkerhook_driver_state` 供检测实际加载结果。
- 本项目建议：
  - **借鉴/合规复用**：下载核心（FCLCore `task` 与 `download` 的 Range 校验与断点设计，若复制需 GPL-3.0 合规）、版本/Mod 管理领域设计（HMCL 血统成熟）、驱动 hook namespace 思路与 `driverLoadState` 实际状态验证模式、Vulkan 版本区间需求表思想、`fml.toml` earlyWindowControl 兼容处理与 letterbox 输入同源经验。
  - **不直接照搬**：`:jvm` 命名（我们要区分“游戏会话进程”与“安装器 JVM 工具进程”，减少心智混淆，采用 `:game` 和 `:tooljvm`）；UI 耦合的静态桥字段（`JVMActivity.setFCLBridge(static)` 跨进程静态引用脆弱，必须改为显式 `LaunchPlan` Parcelable/序列化经 Intent/IPC 传递——**注意跨进程 Intent 传递超大 classpath 参数可能触发 Binder TransactionTooLargeException，应传配置文件路径 + 摘要哈希，在 `:game` 内读取**）。

### 2.2.3 ZalithLauncher 2（ZL2）

- 官方仓库：https://github.com/ZalithLauncher/ZalithLauncher2 ；文档：https://docs.zalithlauncher.cn/docs/projects/zl2
- 核查版本：`be191e5d7c318ce0d8bb99ece44e6d91d7dadd79`（2026-12-24）。
- 许可证：**GPL-3.0 + Section 7 附加条款**：
  1. 修改版名称/版本号需与原版区分，**名称不得包含 “ZalithLauncher” 或缩写 “ZL”** 或近似混淆名称，启动页/主界面须醒目标注“非官方修改版”；
  2. 不得移除版权声明；
  3. 《用户协议》《隐私政策》为专有文件、不在 GPL 内，修改版不得捆绑/复制/仿冒（未包含时启动跳过同意页）。
- UI：Kotlin + Jetpack Compose + Material 3（含玻璃模糊/背景效果实验测试文件），与我们的 Flutter UI 路线不同，因此 **UI 层只参考交互与动效信息架构，不复用其 Compose 组件代码**。
- 运行时与进程模型（源码证据）：
  - Manifest 进程：`:game`、`:filemanager`、`:jvm` 等，`foregroundServiceType="specialUse"`。
  - `game/download/jvm_server/`：`JvmService` + `GameJVMRunner.kt` + `JVMSocketServer.kt` + `ProcessLogTailer.kt` 用于**安装 ModLoader 等 JVM 工具任务**。机制细节：先启动 `JVMSocketServer` 再拉起前台服务（避免 JVM 秒退丢失退出码）；最多重试拉起服务 4 次（指数退避 0.5s 起）；JVM 总退出等待超时 15 分钟，超时停服务并抛错；退出码非 0 时按 **JRE 8 → 17 → 21** 顺序尝试其它 Java 运行时。测试目录有 `JvmExclusiveProcessTest.kt`。
  - 互斥与强杀逻辑：`waitForJvmExclusiveProcessesStopped` 等待 `:jvm` 与 `:game` 均退出，15 秒宽限后强杀非主进程（再等 5 秒仍不退出则报错）。**警示：该设计保证了安装器独占环境，但若直接用于游戏生命周期，会出现“装模组/跑安装器误杀正在玩的游戏进程”或互斥冲突。我们应对安装器进程与游戏进程彻底解耦，只在文件写入目标实例目录时按实例加互斥锁（FileChannel.lock）并阻止对同一实例并发启动。**
- 模组与前置生态：源码内含多平台搜索（Modrinth、CurseForge）、整合包解析（ModPack 平台抽象）、微软正版认证（`MicrosoftAuthenticator`）、账号皮肤仓库、TouchController 集成。
- 与需求第 13 节相关的现成资产：
  - 输入与触控：`InputMap` 模块、`TouchController`、`game/input/AWTInputEvent.java`、SDL 键盘/鼠标处理。
  - 自定义指针：`CursorRegistry`（GLFW shape 映射）+ `SDLSurface.onResolvePointerIcon` / `SDLActivity.createCustomCursor`（基于 `PointerIcon.create`）支持静态指针热点；支持 GIF/ANI 需在其上做帧调度或软件光标层。
  - `PetLib`：3D 玩家模型宠物（glTF/GLB、骨骼动画、皮肤贴图），可启发“桌宠”工程结构，但**不能当作 Bongo Cat 直接复用**（交互模型完全不同）。

### 2.2.4 图形转译与原生后端组件

| 组件 | 仓库 / 官方文档 | 许可证 | 作用与路线 | 本项目评估与使用建议 |
| --- | --- | --- | --- | --- |
| **GL4ES / NG-GL4ES** | lunixbochs/gl4es；FCL/ZL2 内集成 `NG-GL4ES-release.aar`（第三方分支） | GL4ES **MIT**（NG-GL4ES 分支保留原版权并标注，引入前查 AAR 元数据） | 桌面 OpenGL 1.5/2.1 + 部分 GL 扩展转 GLES，经环境变量（如 `LIBGL_ES`、`LIBGL_NORMALIZE` 等，见 `JREUtils`）调优 | 老版本 MC（1.7.10/1.12.2）兼容性兜底成熟；GLSL 版本与 newer GL 特性有边界。优先集成上游维护中的预构建或源码构建并锁定版本 |
| **MobileGlues** | https://github.com/MobileGL-Dev/MobileGlues | **LGPL-2.1** | 在 host OpenGL ES 3.2 上实现面向 MC 的 GL 层（非 Vulkan 转译） | FCL/ZL2 均直接集成其 AAR 与插件化配置；**建议作为 P1 重点 OpenGL 后端**（Shader 编译与光影路径在某些场景优于老旧 gl4es），保持动态 AAR 可替换以符合 LGPL-2.1 |
| **Mesa Zink** | https://docs.mesa3d.org/drivers/zink.html | **MIT**（Mesa 主体） | 通过 Mesa Gallium 在 Vulkan 之上提供 OpenGL（可配合 Turnip 或系统 Vulkan 驱动） | OpenGL→Vulkan 转译主路线。FCL/ZL2 中的 `kopper-zink` 是把 Zink 接入游戏窗口/呈现链路的工程化封装（集成 AAR 16MB，需核实其精确开源仓库与许可证并登记）。要求较全的 Vulkan 扩展集（provoking vertex、custom border color、timeline semaphore 等），必须做实际 GL 上下文测试 |
| **ANGLE** | https://github.com/google/angle | **BSD-3-Clause** | GLES 实现跑在 Vulkan 后端（或原生驱动）上；FCL `jniLibs` 含 `libEGL_angle.so`/`libGLESv2_angle.so` | 对部分 GL ES 兼容或驱动怪癖有缓解作用；但 Minecraft LWJGL 桌面 GL profile 与 GLES 上下文之间需要上层 GL 桥配合，不能单独当作桌面 GL 直通 |
| **VirGL / vgpu** | Mesa virglrenderer 相关 + virglrenderer 虚拟化（FCL `libvgpu.so`） | **MIT** | 通过虚拟 GPU 协议转译 OpenGL | 兼容特定老游戏/绕开驱动缺陷的备选路径，性能开销通常更大；仅保留为高级回退项，不作默认性能主力 |
| **VulkanMod** | 开源 Mod（Minecraft Vulkan 渲染器重实现） | 需按具体发布版本 LICENSE 核对（源码树引用第三方） | **Java Mod 层**：替换 Minecraft 渲染路径为 Vulkan，不等于启动器 GL→Vulkan 转译 | 通过实例 Mod 管理安装与管理，配合“渲染插件/渲染器实现”轴标记；与 Sodium/Iris/Forge/官方 Vulkan 后端互斥或冲突规则写入兼容性数据库 |
| **Kopper-Zink / Kopper** | Mesa 源码树内的 **Kopper**（GLX 与 Vulkan WSI/swapchain 桥接层）+ FCL/ZL2 仓库内预编译的 `kopper-zink-release.aar` | Mesa 主体（含 Kopper、Zink）为 **MIT**；预编译 AAR 内附 `assets/licenses/mesa-licenses.rst` | Kopper 是 Mesa 中连接 GLX 与 Vulkan 呈现窗口的层；预编译 AAR 的 Mesa 二进制来自社区 `mesa_zink_kopper` 构建链（AngelAuraMC / Mesa fork，第三方许可证文档与构建项目引用） | 已消除“完全不知名黑盒”的不确定面，但**精确 AAR 对应源码 commit 与 AAR 内 license 文件核验仍列 T-19 硬门禁**；若无法精确对应 commit，优先基于固定 Mesa commit 自行构建 Zink + Kopper 呈现桥 |
| **Ironized Zink（渲染器插件）** | https://github.com/GoyDevv/IronizedZink | 插件打包/配置代码 **GPL-3.0**；其所用的 Zink/Kopper/Mesa `.so` 与 AAR 二进制为 **MIT** | 社区渲染器插件，提供 4 档 Zink 配置预设并复用同一套 `kopper-zink` AAR 二进制 | **GPL 插件代码与 MIT Mesa 二进制许可证必须分开登记**；可参考其 Zink 预设参数（在 GPL-3.0 合规下）而不把插件代码误标 MIT |

> **图形兼容社区案例补充（2026-11-28，非官方基准）**：Amethyst-Android issue #417 报告在疑似 Mali 设备（Galaxy Note10+）上运行 Immersive Portals 时出现 `gl_ClipDistance` 相关 shader 失败（维护者评论归为已知驱动问题并提及后续移动端 GL 路线计划）。这再次证明 `VulkanEngine`/`OpenGlBackend` 必须维护“Mod × GLSL 特性 × GPU 家族 × 驱动”兼容规则表并做真实 shader 冒烟，而非只看扩展名是否枚举到。

### 2.2.5 驱动加载与图形栈项目

- **libadrenotools**（https://github.com/bylaws/libadrenotools ，BSD-2-Clause，commit `8fae8ce...`，2024-09-10 后上游 master 更新少，但衍生集成仍广）：
  - 官方范围声明：Android 9+、Arm64；免 root 替换驱动（Turnip 等），也支持 BCn 纹理解码补丁、文件重定向与 GSL 用户内存导入、turbo 请求（头文件明确说 thermal constraints 仍生效）。
  - 硬性工程约束（`driver.h` 官方注释）：
    1. App 打包必须 `useLegacyPackaging = true`（即 `.so` 解压落盘，`hookLibDir` 指向 `nativeLibraryDir`）；
    2. 自定义驱动目录必须在内部私有存储（不可 sdcard）；
    3. API < 29 无 `memfd` 时需可写 `tmpLibDir`；
    4. `hookLibDir` 传错会返回非空句柄但 hook 实际失败或回落原驱动/枚举 0 设备——印证**句柄非空不能当驱动生效证据**。
  - 子模块 `lib/linkernsbypass`（bylaws/liblinkernsbypass）在克隆时需 `--recursive` 单独收集 LICENSE 与源码审查。
- **Turnip（Mesa freedreno Vulkan）**：Mesa 开源、MIT 许可证；对接高通 **KGSL** 内核接口（交叉编译 meson 参数 `-Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl`）。A6xx/A7xx 支持成熟，新 A8xx 系列需社区补丁构建（如社区 Turnip CI 对 Gen8 芯片的补丁打包，检索到 `minApi:28` 的 AdrenoTools 包示例）。风险：某些社区 Turnip 包是改 hex/补丁版本，稳定性不一，必须记录构建来源、Mesa 版本、补丁说明与 SHA-256。
- **PanVK（Mesa panvk / `libvulkan_panfrost.so`）**：Mesa MIT；面向 Mali Midgard/Bifrost/Valhall 的 Vulkan 实现。与 Turnip 不同，Mali 设备上的内核 KMD（`mali_kbase`）版本与 ioctl 兼容性是关键约束；部分老 Mali 内核驱动与新版 PanVK 用户态无法直接匹配，因此**不能用 AdrenoTools 的“换 Turnip 包”思维承诺 Mali 普遍可用**。第一阶段仅支持导入/静态识别与明确的实验白名单机制。**2026-12-26 追加核查已覆盖 4 支 PanVK 仓库实例与本机 MT6991 环境，见 §2.2.8 / §2.2.9 与 §2.5 上游基线清单。**
- **FCL/ZL2 的 `androidnsbypass` + `linkerhook`**（源码树内）：相比直接链接 libadrenotools，FCL 选择自维护一套 linker namespace 逃逸/绕过 + `android_dlopen_ext` hook + `vkshim`，通过环境变量指定 `DRIVER_PATH`/`DRIVER_LIB`。**推荐把它作为重点对比基准**：它是针对 MC 场景裁剪且正在随 FCL 维护的活跃代码，但其内部依赖 Android 私有 linker 数据结构/符号偏移（namespace bypass），Android 大版本升级时有失效风险——必须用隔离 `:probe` 进程探测与特性开关保护，提供“不支持自定义驱动时自动退回系统驱动”安全通道。

### 2.2.6 JRE / OpenJDK 构建项目

- **FCL-Team/Android-OpenJDK-Build**（https://github.com/FCL-Team/Android-OpenJDK-Build ）：
  - 分支：`Build_JRE_8`、`Build_JRE_11`、`Build_JRE_17`、`Build_JRE_21`、`Build_JRE_25`。README 矩阵显示 JRE 25 支持 `aarch64`、`x86_64`（不支持 arm/x86）。
  - JDK 17/21：NDK r21、API 21、`linux` target + Android patch、`server` VM、`headless-only`；JDK 21 使用 4 个补丁（含特定 `InitializeNode` 优化误编译规避补丁）；JDK 25 用 NDK r28 + API 21 与额外编译告警抑制。
  - 构建产物拆分为通用部分与各 ABI 包（继承 Pojav CI 打包习惯），适合我们做成**签名/SHA-256 清单化的按需下载运行时包**（减小 APK 体积——FCL/ZL2 内置多 JRE 与大量 AAR 导致安装包超百 MB，ZL2 官方索引提到整包 165–356MB 量级）。
- **PojavLauncherTeam/android-openjdk-build-multiarch**：`master` 分支源码较老（默认分支脚本停在早期 JDK 8 脚本，目录时间戳 2020），多版本 JDK 构建实际按不同分支演进。**不要默认 clone 其 master 就认为拿到了 JRE 21 构建链**；以对应活跃分支（如 FCL 分支模型）为准。
- **OpenJDK Mobile 官方页面**（https://openjdk.org/projects/mobile/android.html ）：页面内容仍停留在 JDK 9 早期移植（ARM32 使用 Zero 解释器、NDK r10e），**不能代表现代 JDK 17/21/25 Android 支持水平**，现代可用实现主要来自社区分支（FCL/Pojav 系、MojoLauncher 等）。
- **其他可跟进运行时生态**：GitHub 搜索发现 `MojoLauncher/android-openjdk-build-17-25` 于 2026-12 仍活跃。第一阶段后续可补充对 MojoLauncher / MJLauncher 等社区活跃分支的运行时与原生库加载差异调研（列入任务 T-08），不作盲目排他。

### 2.2.7 插件安全与液态玻璃参考库

- **ZalithLauncher/VerifiedPluginLoad（VPL）**（https://github.com/ZalithLauncher/VerifiedPluginLoad ，commit `9bda9d9...`，**LGPL-3.0**，minSdk 26、Kotlin/Java 17）：
  - 作用：决定一个已安装或归档的插件 APK 是否允许为宿主启动器提供 native 代码。本身**不负责**发现插件、画确认 UI 或加载 `.so`。
  - 安全契约（README 与文档核实）：**fail-closed**（缺失、不可读、未签名、被封禁、验证失败一律不可加载）；全局封禁当前证书覆盖一切用户决定；信任列表更新须通过 **Ed25519 签名 + 严格 schema + active-version 防回滚**；支持用户信任决定持久化；要求宿主在**最终消费 native 路径前重新检查已安装包并比对先前的 `PluginLoadAuthorization`**，并保证每个 `.so` 路径都在已验证包的 `nativeLibraryDir` 内（防 TOCTOU 路径替换）。依赖 Gson 2.10.1 与 Bouncy Castle bcprov 1.79（Ed25519）。
  - 对本项目的价值：直接解决 APK 插件 native 库加载的信任与 TOCTOU 问题。LGPL-3.0 允许以库形式使用；可采用“仅 APK 插件引入 VPL + 非 APK 驱动 zip 包用我们的 Ed25519 文件签名”双层方案（对应 ADR-0010）。
- **Kyant0/AndroidLiquidGlass**（https://github.com/Kyant0/AndroidLiquidGlass ，commit `28df770...`，**Apache-2.0**）：
  - 现名/制品：**Backdrop**，Maven `io.github.kyant0:backdrop:2.0.2`，Compose Multiplatform（Kotlin Multiplatform），minSdk 21；README 明确说明它是 backdrop 效果库、**不含高层组件**。
  - 对本项目的结论：视觉参数与形变/折射思路可参考；代码**不能直接给 Flutter 用**。若未来在主 UI 局部使用原生 Compose 视图嵌入液态玻璃，会增加 Compose 运行时体积与 Hybrid Composition 复杂度且 Flutter 与 Compose 模糊上下文跨层不一致，**不推荐**。推荐 Flutter 主题层按设计 Token 自研轻量玻璃材质，提供 `disabled/blurOnly/fullGlass` 三档性能档。

### 2.2.8 Mali / PanVK 驱动生态（2026-12-26 追加核查，一手 API + README 直读）

核查方式：已认证 GitHub REST API（`/repos`、`/repos/*/contents`、`/repos/*/releases`）+ 仓库 README 原文，全部落盘于本机 `/root/survey/`，未采用二手传言。

**结论先行**：Mali 侧与 Adreno/Turnip 完全不是一回事 —— PanVK 跑在厂商的 **`mali_kbase`** 内核驱动上，用户态 `.so` 必须与内核 **uAPI 版本**匹配。四支仓库全部处于「单人/小团队 + 单机型验证」阶段，无一提供「装上就通用」的保证。因此本项目对 Mali 的立场**不变**：实验白名单 + 真机逐项验证 + 硬回退系统驱动，**不因上游 README 的宣传而升级为承诺能力**（DEVELOPMENT_RULES 红线）。

| 仓库 | ★ | 许可证（contents API 实测） | 分支 / HEAD | 最后推送 | 形态 |
| --- | --- | --- | --- | --- | --- |
| `zenithblue-oss/panvk-kbase-android` | 238 | **无单一 SPDX**：无 `LICENSE`，有 `NOTICE.md`(11739B) + `LICENSES/`(6169B) | main / `f9db75de5ee7` | 2026-12-26 | 源码 + Release 二进制 |
| `JimVulkan/mali-panvk` | 197 | **MIT**（`LICENSE` 200 / 2423B，另有 `LICENSES/` 8421B） | main / `f43437501d8c` | 2026-12-16 | 源码 + Release 二进制 |
| `faux123/panvk-faux123-driver-rp4pro` | 43 | **MIT 文本**（`LICENSE` 200 / 2768B；API SPDX 报 NOASSERTION 属识别失败） | main / `e378c41bee1a` | 2026-12-23 | 补丁 + adpkg 包 |
| `MrClone22/PanVK-Mali` | 5 | **无任何 LICENSE 文件**（LICENSE/LICENSE.md/LICENSE.txt/NOTICE.md/LICENSES 全部 404） | main / `9052ab34f9d9` | 2026-12-26 | **仅 docs/tools + Release 二进制，源码未发布** |
| `K11MCH1/AdrenoToolsDrivers` | 5242 | **无任何 LICENSE 文件**（5 个候选路径全部 404，仅 README） | main / `c8b8dbdedada` | 2026-11-08 | 驱动归档（Adreno 为主） |

#### ① `zenithblue-oss/panvk-kbase-android` —— 通用包来源（本机候选之一）

- 定位（README）：独立开源 Mesa PanVK，**直接与 Android 专有 `mali_kbase` 通信**，免 root。
- 覆盖矩阵明确 `v12, v13 | 5th Gen | Immortalis-G720, G925`（README 第 71 行）→ **本机 Immortalis-G925（Panfrost v13, CSF）在覆盖范围内**。
- 验证深度：README 称 PanProbe 1.4.0 曾达 **49/49**（Mali-G52/G720/**G925**/G1-Ultra），1.3.2 为 41/41。成绩来自**作者侧其它整机**，不是本机。
- **已知问题原文（README 第 113 行，`[已验证-上游源码]` 引用）**：
  > `v11 to v13 with a kbase uAPI below 1.34: a game that nearly fills the memory can hang the GPU (seen in Fallout 4). Driver git-521d5e60aa makes this much less likely, but it can still happen when the phone has no memory left at all. PANVK_KBASE_TILER_IR=0 in the environment of the game avoids it, but heavy geometry gets slower.`
  → 本项目动作项：**必须先把本机 MT6991 `mali_kbase` 的 uAPI 版本取到**（是否 ≥ 1.34）。若 < 1.34，该风险直接命中 v13；验收脚本必须内置 `PANVK_KBASE_TILER_IR=0` 规避开关与「内存近乎吃满」压力场景。
- 其它已知限制：v10 待测、v15 不完全支持、`12_2` 为硬件不支持（非驱动缺陷）。
- **许可证结构（重要）**：`NOTICE.md` 明写不是单一 MIT；`LICENSES/` 含 Apache-2.0、GPL-2.0、Linux-syscall-note、MIT、bcn_layer-MIT；其中 Arm `mali_kbase` UAPI 头为 **GPL-2.0 WITH Linux-syscall-note**（vendored）。→ 登记时**整仓不得标 MIT**，须按 `NOTICE.md` 分项登记（见 §2.3）。
- Release：`panvk-kbase-v27.0.0`（2026-12-26）= `libvulkan_panfrost-android-aarch64.so` 29.78 MB + `SHA256SUMS` + `panfrost_icd.aarch64.json` + 同一 `.so` 的 6 种封装 `*.adpkg.zip`（各 9.69 MB：adrenotools / bannerlator / cmod / gamehub / ludashi / winlator）；上一版 `panvk-kbase-v26.3.1` 的 adrenotools 包累计下载 53962 次（生态热度证据）。

#### ② `JimVulkan/mali-panvk` —— **唯一源码可审计**的一支

- 支持表（README 第 13 行）：`Valhall and 5th generation with the command stream frontend | Mali-G610, G710, G615, G715, G720, Immortalis-G925, Mali-G1-Ultra | 1.4 | tested on G720, G925 and G1-Ultra`。
- 实测机型列表含 `Galaxy Tab S11 (Immortalis-G925, MediaTek Dimensity 9400+)` —— 与本机 **同 GPU 同 SoC 族**，但整机/内核/固件不同，**不能当作本机结论**。
- 明确未做（README 第 44 行）：**sparse resources（kbase 无法重映射 GPU 页）→ Direct3D 12 止步 feature level 11_0/11_1**；mesh shader 硬件不存在。`PANVK_FORCE_IDVS=1` 可在 Bifrost 重新开启 index-driven vertex shading。
- 构建约束：**NDK r29 或更新**（r28 在 gralloc 代码编译失败）、LLVM/clang 21 已测；`GRALLOC=0 ./build.sh` 可完全去掉 gralloc 后端；gralloc 附 66 个 AOSP 头（Apache-2.0，`android/gralloc/NOTICE.md` 逐个登记）+ linker stub 名单（`stubs.txt`/`mkstubs.py`）。
- README 自陈「开发中大量使用 AI 工具，每个改动都在真实硬件上构建与测试」→ 对本项目的含义：AI 参与开发不构成问题，但**结论必须由我们自己真机复核**。
- Release：`v1.7.0`（2026-12-16）`mali-panvk-27.0.0-devel-r11.zip` 4.44 MB（另有 glibc / wayland 变体）；`v1.6.0` r10 单包下载 130630 次。

#### ③ `faux123/panvk-faux123-driver-rp4pro` —— 覆盖不到本机机型

- 定位：Retroid Pocket 4 Pro（Mali-G77）免 root 驱动包；其 `mali_kbase` 支持补丁来自 **`zenithblue-oss/panvk-kbase-android` release `v0.1.0-rc4`（`5b87b74`）**；工具链 NDK 27.3、API 29。
- 自我定位极保守（README 原文）：`This is an early, experimental driver. It is not conformant, ...`；`Everything here is verified on one device: my Retroid Pocket 4 Pro, Mali-G77`。
- 同系列另有 4 个机型分仓（ace / pixel7 / rp4pro / rg556 ↔ G610 / G710 / G77 / G57）；运行时读 GPU + 芯片 + 内核驱动，只启用该机型需要的修正。
- Release：`v2.0.0` `panvk_faux123_universal_v2.0.0.adpkg.zip` 6.34 MB；历次单包下载量 6k～45k。
- **对本项目判定**：`universal` 是作者对多机型的合并策略，**不是对 Immortalis-G925 的支持声明** → 仅作参考实现，不作本机候选。

#### ④ `MrClone22/PanVK-Mali` —— 唯一专攻本机 SoC，但**无许可证、无源码**

- 定位：把 Mesa 27 PanVK 移植到 **Mali-G925 Immortalis MC12（MediaTek MT6991）**，跑在厂商 kbase CSF 上；kbase CSF 后端取自 `JimVulkan/mali-panvk`，再叠加 MT6991 专用修正（README 第 56 行）。
- README 第 29 行原文：**`The source and patches are not published yet.`** → 不发布源码。
- **contents API 实测：5 个许可证候选路径全部 404** → 对我们而言等于「许可证缺失/待确认」：既不能随产品分发、也无法审计。**在作者补充许可证或明确授权前，只能作为本机实验性对照物，禁止进入发行链路。**
- Release：`panvk-mesa27-adrenotools-r2.zip` 5.61 MB（2026-12-26，下载 1 次）；r1（2026-12-16，下载 184 次）。
- 价值：「同 SoC 同 GPU 已有人在跑」的最强存在性证据 → 值得做本机 A/B 对照（vs zenithblue 通用包），但必须带许可证与来源标签登记。

#### ⑤ 链接更正：`bylaws/AdrenoToolsDrivers` → 实际为 `K11MCH1/AdrenoToolsDrivers`

- 用户提供的 `bylaws/AdrenoToolsDrivers` 经 API 实测 **404**（该路径不存在）。
- 现网活跃者是 **`K11MCH1/AdrenoToolsDrivers`**（5242★，HEAD `c8b8dbdedada`，最后推送 2026-11-08）。
- README 原文自述：`I'm not a programmer. Therefore I do NOT make/code the drivers. Mesa does. I merely "compile" them.` 面向 **Skyline / Strato / Vita3K / Dolphin / PPSSPP / Winlator Bionic**；Qualcomm 驱动「从高通设备提取」，Turnip「编译自 Mesa」。
- 许可证：**根目录无 LICENSE（5 路径全 404）** → 再分发许可需逐二进制追溯（Turnip 本体为 Mesa MIT；提取出的 Qualcomm 驱动受高通闭源条款约束）。
- **对本项目判定**：属 **Adreno/Turnip 生态，与我们的 Mali 主线无关**，也不提供 Mali/PanVK 驱动。仅参考其分发形态与命名习惯（`.adpkg`、按 GPU 家族归档）。**禁止把 Qualcomm 提取驱动纳入任何发行物。**

### 2.2.9 本机 Mali 环境实测（iQOO V2507A / MT6991，2026-12-26，KSU root shell）

| 项 | 实测值 | 证据标签 |
| --- | --- | --- |
| `ro.hardware.vulkan` | `mali` | `[已验证-本机]` |
| `ro.board.platform` | `mt6991` | `[已验证-本机]` |
| Android 版本 | 16 | `[已验证-本机]` |
| `/sys/class/misc/mali0/device/gpuinfo` | `Mali-G925-Immortalis 12 cores r0p1 0x0D080300` | `[已验证-本机]` |
| 内核模块 | `mali_kbase_mt6991_r49`、`mali_mgm_mt6991_r49`、`mali_prot_alloc_mt6991_r49` | `[已验证-本机]` |
| `/vendor/lib64/hw/vulkan.mali.so` | → `mt6991/vulkan.mali.so` | `[已验证-本机]` |
| `/dev/dri` | 不存在（Panfrost 主线的 `/dev/dri` 呈现路径不适用，走 kbase `/dev/mali0`） | `[已验证-本机]` |
| `core_mask` / `fw_timeout` | `0xEE0077` / `1775` | `[已验证-本机]` |
| `/sys/module/mali_kbase_mt6991_r49/version` | `r49p1-03bet0 (UK version 1.30)`（先前读 `/sys/module/mali_kbase/version` 得空，因为真实模块名是 `mali_kbase_mt6991_r49`） | `[已验证-本机]` |
| kbase 模块文件与 DDK | `/vendor_dlkm/lib/modules/mali_kbase_mt6991_r49.ko`（2,422,872 B），内嵌源码路径 `.../mt6991/mali_avalon/mali-r49p1/drivers/gpu/arm/midgard/...` → Arm DDK **r49p1** | `[已验证-本机]` |
| dmesg 中的 DDK/uAPI 版本行 | 未出现（仅有 `mali 48000000.mali: Invalid PTE found @ level 2/3` 类告警） | `[已验证-本机]` |
| **kbase uAPI（UK）版本** | **1.30**（sysfs 与 `KBASE_IOCTL_VERSION_CHECK` ioctl 双路一致，见 §2.2.11；低于 zenithblue 所述 1.34 阈值） | `[已验证-本机]` |

**取数办法与结论**：sysfs 字段 `version` = `r49p1-03bet0 (UK version 1.30)`（DDK r49p1）；2026-12-26 又用最小 native 探针（`tools/kbase-probe/kbase_ver_probe.c`）调 `KBASE_IOCTL_VERSION_CHECK`（CSF 变体 nr 52）交叉验证，内核回写 `major=1 minor=30`，与 sysfs 完全一致（详见 §2.2.11）。因此 **本机确实落在 zenithblue 记录的 uAPI < 1.34 风险带内（本机 G925 = panvk v13）**。**在该风险未规避前，Mali 自定义驱动不得作为默认可选项，仅走实验白名单；已知缓解开关 `PANVK_KBASE_TILER_IR=0`（重几何会变慢）。**
### 2.2.10 本机已安装的第三方渲染器插件实测（一手数据，2026-12-26）

本轮 `pm list packages` 发现：本机已存在 **11 个 `com.mio.plugin.renderer.*` 插件 APK**（即“驱动以 APK 交付、宿主按插件选渲染器”的形态），另有 `com.android.angle` 与 `com.fcl.plugin.mobileglues.ap`。未找到对应宿主应用（`pm list packages | grep -i mio` 仅剩插件），推测为历史安装残留。

**对 ADR-0006 的参考价值（`[已验证-本机]` 包形态）**：插件 `base.apk`（以 `panvk_g925_14` 为例，5.68~6.68 MB）内容为 —— `assets/panfrost_icd.aarch64.json`（`api_version` `1.3.278`、`library_arch` `64`、`library_path` `libvulkan_panfrost.so`）+ `lib/arm64-v8a/libvulkan_panfrost.so` + `classes.dex`（Kotlin）+ 签名别名 `PANVK`。即 **一个驱动 = 一个 APK，内仅一个 `.so` 加一份 ICD JSON**，版本隔离交给 Android 包管理。本项目驱动管理层可直接对齐此形态（现状验证与回滚仍按 ADR-0006）。

| 插件包（实测） | 主 `.so` | 体积 | Mesa 版本字符串 | `PANVK_KBASE_TILER_IR` |
| --- | --- | --- | --- | --- |
| `renderer.panvk_g925_14` | `libvulkan_panfrost.so` | 23,175,424 B | `PanVK-kbase beta.13-d4 (Mesa 26.3.0-devel git-f97e8c93c7)` | 无 |
| `renderer.zenithblue.panvk` | `libvulkan_panfrost.so` | 同量级 | Mesa 26.3.0-devel | **有（唯一命中）** |
| `renderer.soulexit.panvk` | `libvulkan_panfrost.so` | 同量级 | Mesa 27.0.0-devel | 无 |
| `renderer.panvk.faux123` | `libvulkan_panfrost.so` | 同量级 | Mesa 26.3.0-devel | 无 |
| `renderer.turnip2600d.r27d.sdk29` | `libvulkan_freedreno.so` | — | Mesa 26.0.0-devel | — |
| `renderer.turnip2434.r27c.sdk33` | `libvulkan_freedreno.so` | 10,394,224 B | Mesa 24.3.4 | — |
| `renderer.purplevk2500d.r27.sdk30.a6xx` | `libvulkan_freedreno.so` | 11,450,065 B | — | — |
| `renderer.MGL.Magma` / `renderer.MGL.Espryt` | `libMobileGL.so` | 16,903,984 B / — | —（非 Mesa，MobileGL） | — |
| `renderer.ltw` | `libltw.so` | 1,282,912 B | — | — |
| `renderer.angle` | `libtinywrapper.so` | 13,928 B | — | — |

**关键推断**：机上较旧的 G925 专用构建（`panvk_g925_14`，beta.13-d4）**没有 `PANVK_KBASE_TILER_IR` 开关**，而本机 `UK version 1.30` 正好落在它适用的风险带内。若要真机跑 PanVK，应选 **带该开关的新构建（如 zenithblue v27.0.0）**，而不是直接复用机上旧插件。

**合规红线（不得依赖这些插件做分发）**：它们是第三方渠道安装的二进制，包内**无 LICENSE / NOTICE 文件**（`unzip -l` 未见），且正卡在 zenithblue 与 faux123 两支许可证义务上限；本机仅可用作**实验对照与包形态参考**，不得随本项目分发、也不得作为默认驱动来源。

---

### 2.2.11 kbase uAPI 交叉验证与 PanVK 直载首测（真机实验，2026-12-26）

工具：`tools/kbase-probe/`（`kbase_ver_probe.c` + `vk_probe.c`，只读探测，源码随仓库公开，构建方式见该目录 README）。

**kbase uAPI = 1.30，双路一致** `[已验证-本机]`

- `/sys/module/mali_kbase_mt6991_r49/version` = `r49p1-03bet0 (UK version 1.30)`
- `KBASE_IOCTL_VERSION_CHECK` CSF 变体（`_IOWR(0x80, 52, struct kbase_ioctl_version_check)`）`rc=0` → `major=1 minor=30`；`/dev/mali`（JM 变体 nr 0 备用路径）本机不存在
- `/dev/mali0` 权限为 `crw-rw-rw-`（0666）：**`su 2000` 普通 app UID 与 root 运行结果完全相同 → 探测不需要 Root 权限**
- 结论：本机（G925 / panvk v13）确实落在 zenithblue 记录的 `uAPI < 1.34` GPU hang 风险带

**zenithblue `panvk-kbase-v27.0.0` 直载可初始化** `[已验证-本机]`（不经 Vulkan loader、不经 AdrenoTools 包装）

- 被测：release 资产 `Mesa-PanVK-Android-v27.0.0-521d5e60aa.adpkg.zip` 与 `-adrenotools.zip`（各 10.16 MB，本地 SHA-256 与上游 `SHA256SUMS` 一致）；内含同一 `libvulkan_panfrost.so` 31,221,680 B，SHA-256 `96529f74c4e7d2eb0200c557e50c887157823b50ef68b264abf36a5c70f63388`（与包内 `MANIFEST.json` 一致）；Mesa 27.0.0-devel git-521d5e60aa，`profile=universal-v6-v14`，`minApi=35`，`prerelease=true` / `published=false`，`bcCompatibility.included=false`
- 结果：instance 1.4.370；1 个物理设备 `Mali-G925-Immortalis MC12`，`api=1.4.370`，`driverVersion=0x06863063`，`vendorId=0x13b5`，`deviceId=0xd8300015`；单 heap 8511 MB；2 个队列族；`vkCreateDevice` / `vkCreateBuffer` / `vkAllocateMemory` / `vkBindBufferMemory` / `vkDeviceWaitIdle` 全 `rc=0`；`su 2000` 结果与 root 一致
- `PANVK_KBASE_TILER_IR=0` 重跑同样全 `rc=0`（`strings` 可见 30+ 个 `PANVK_KBASE_*` 可调项，含 `PANVK_KBASE_TILER_IR`）
- 驱动自报警告：`panvk is not a conformant Vulkan implementation, testing use only.`

**仍未覆盖** `[待验证-真机]`：Vulkan loader / AdrenoTools 包装路径下的驱动替换、`vkCreateAndroidSurfaceKHR` 真实窗口出图、长时高负载下 GPU hang 复现（1.30 风险带）、以及与 Minecraft 实例的帧率/兼容性对照。

**对 ADR-0016 的影响**：uAPI 前置门禁从「未满足」变为「已满足（1.30 实测）」，但风险带结论**成立**，所以 PanVK 继续被限定在实验白名单，默认驱动与硬回退仍是系统 Mali。下一步真机压测必须带 `PANVK_KBASE_TILER_IR` 开/关两组对照。

## 2.3 许可证兼容与复用风险总表

| 来源 | 许可证 | 与推荐 GPL-3.0-only 主项目的组合方式 | 关键义务与雷区 |
| --- | --- | --- | --- |
| FCL / HMCL（FCLCore） | GPL-3.0 | 复制修改模块 / 链接同进程 | 整体按 GPL-3.0 发布源码；保留版权头（如 huangyuhui、Tungsten 等）；标注修改日期与内容 |
| ZL2 | GPL-3.0 + §7 | 尽量少复制源码，只借鉴思想或按需复制非 UI 工具类 | 禁含 ZL/ZalithLauncher 名称、启动页标“非官方修改版”、不删版权、不复制其专有用户协议与隐私政策 |
| Amethyst / 最新 Pojav | LGPL-3.0 | 优先动态库 / 独立 native 组件 / 独立运行时进程；若修改其源码则修改部分继续 LGPL | 提供对应源码与许可证；允许用户替换 LGPL 组件；**若混入历史 GPL-3.0 Pojav 文件须逐文件核对** |
| MobileGlues | LGPL-2.1 | 以独立 `.so`/AAR 动态加载，不静态内嵌到自有 native 库 | 提供源码/构建脚本对应版本与替换机制；保留版权与 LGPL-2.1 文本 |
| Mesa（Turnip/Zink/PanVK） | MIT | 预编译 `.so` 驱动包或链接 | 附带 Mesa LICENSE 与版权；第三方 Turnip 补丁包单独记录作者/来源，不冒称官方 Mesa 构建 |
| libadrenotools | BSD-2-Clause | 静态/动态链接 native hook | 保留 BSD 版权与免责声明；`linkernsbypass` 子模块许可证一并保留 |
| OpenJDK | GPL-2.0 + Classpath Exception | 独立 JRE 运行时包随游戏 JVM 使用 | 不修改 OpenJDK 类库则 Classpath Exception 保障游戏字节码不被传染；修改 HotSpot 源码则修改部分开源；附带完整 OpenJDK LICENSE |
| LWJGL | BSD-3-Clause | Java jar + native `.so` | 保留 LWJGL 版权；**上游定制 LWJGL-Pojav / LWJGL-Boat / ZL2 LWJGL patches 也要检查其各自 LICENSE**（仓库中 `LWJGL` 目录随宿主 GPL 发布，但其上游 Java 源码为 BSD-3，需清晰区分文件来源） |
| panvk-kbase-android（zenithblue-oss） | **混合许可**：Mesa MIT + Apache-2.0 + **GPL-2.0 WITH Linux-syscall-note**（Arm `mali_kbase` UAPI 头，vendored）；无单一 SPDX | 作为可选驱动包（`.so` / `.adpkg.zip`）按需下载，不改名冒称官方 Mesa 构建 | 必须按 `NOTICE.md` 分项登记并随包附带 `LICENSES/` 全部文本；明文禁止整仓标 MIT |
| mali-panvk（JimVulkan） | **MIT**（另含 AOSP 头 Apache-2.0，逐个登记于 `android/gralloc/NOTICE.md`） | 可源码编译集成或使用其 Release | 保留 MIT 文本与 `LICENSES/`、AOSP 头版权；不得声称 conformant |
| panvk-faux123-driver-* | **MIT 文本**（GitHub API SPDX 报 NOASSERTION，属识别失败，以仓库 `LICENSE` 原文为准） | 仅作参考实现，不随本项目发行物分发 | 保留 MIT 文本；其 README 自陈非 conformant、仅单机验证 |
| PanVK-Mali（MrClone22） | **许可证缺失**（无任何 LICENSE 文件，且源码未发布） | **不进入发行链路**，仅限本机实验对照 | 需作者授权/补许可；否则不得分发其二进制，文档中须标注“来源不可审计” |
| AdrenoToolsDrivers（K11MCH1） | **许可证缺失**（根目录无 LICENSE） | 不作为依赖、不纳入任何发行物 | 仅参考分发形态；内含高通提取驱动，受闭源条款约束，**禁止再分发** |
| 模组本体（Axiom 等） | 各自许可（Axiom 为专有 EULA） | 启动器只提供用户本地文件兼容补丁/配置，不分发模组本体 | 严禁插件市场提供 Axiom 下载文件、破解商业授权或绕过 EULA |

---

## 2.4 调查结论：明确的技术选型推荐（第一阶段推荐，待关键项确认）

1. **启动器领域与下载**：借鉴并以 GPL-3.0 合规方式吸收 **FCLCore/HMCL** 的版本 JSON 解析、下载 Range 状态机、Mod/整合包解析设计；但外层包装为我们自己的实例隔离、快照和“待修复/阻断”状态机（已在 `tests/phase1/download` 验证核心规则原型）。
2. **JVM 桥与 LWJGL 运行时**：优先站在 **Amethyst（LGPL-3.0）+ FCL 当前原生 JNI 经验** 上，固定上游版本并维护自己的补丁集；游戏宿主进程生命周期按我们的 `:game` 进程模型重构，不沿用全局静态桥与共享 Activity 重开 JVM 的模型。JRE 供应链评估 **FCL `Android-OpenJDK-Build` 各对应分支构建产物**，打包为按 ABI/版本分开下载的包（8/17/21/25），包内附来源、commit、SHA-256 与 OpenJDK 许可证。
3. **图形四路线**：
   - Native OpenGL：系统 GLES 桥/GL4ES（老版本兜底）与 **MobileGlues**（重点现代 GL→GLES）并存，按模组兼容矩阵选优；
   - Native Vulkan Passthrough：面向 MC **26.2+ 官方原生 Vulkan 后端**（写 `preferredGraphicsBackend=vulkan` 并监测实际后端，不接触 VulkanMod/Zink）；
   - OpenGL→Vulkan：Zink（Kopper 是 Mesa MIT 层；`kopper-zink-release.aar` 在 T-19 核对精确源码 commit 与包内 `mesa-licenses.rst` 后集成，或直接基于固定 Mesa commit 自行构建 Zink + Kopper 呈现桥，避免不可溯源预编译 AAR）；
   - VulkanMod：作为 Mod/渲染器轴管理，独立于上述三条路径。
4. **驱动加载**：第一阶段完成静态与契约层；真机优先验证 **FCL `androidnsbypass`/linkerhook 派生方案**（活跃维护、与 MC 检测链耦合完整）与 **libadrenotools**（BSD 许可清晰但上游 master 更新较慢且要求 `useLegacyPackaging=true`）两条路线的可比原型，在第二阶段用数据选定主线。保留回退系统驱动的硬开关。
5. **插件安全**：APK native 插件引入或参考 **VPL（LGPL-3.0）**；文件型驱动/资源/超分插件采用我们自己的 **Manifest + SHA-256 + Ed25519 签名 + 权限门控**（PoC 已在 `tests/phase1/plugin` 跑通）。
6. **UI 与主题**：Flutter 稳定新版 + 原生控制面；设计 Token 主题系统；液态玻璃作为后续纯 Flutter 可选主题，不绑定 Compose Backdrop 库。
7. **Mali / Immortalis-G925 驱动（本项目机型 D-A）**：第一阶段只做「识别 + 实验白名单 + 可回退」。候选顺序：`JimVulkan/mali-panvk`（MIT、源码可审计、支持表含 Immortalis-G925）→ `zenithblue-oss/panvk-kbase-android`（通用包 + PanProbe 生态，但须按 `NOTICE.md` 分项合规并处理 uAPI<1.34 的 GPU hang 风险）→ 自行固定 Mesa commit 构建。`MrClone22/PanVK-Mali`（无许可证、无源码）与 `faux123` 系列（未覆盖 G925）**不作为发行候选**。**必须先取到本机 kbase uAPI 版本再谈真机验收**；系统 Mali 驱动保持默认与硬回退。
---

## 2.5 上游基线清单（Upstream Baseline Manifest，固定 commit，可机器读取）

固定规则：本表是「本项目引用/参考的每一个上游」的唯一登记入口。新增上游必须先在此追加一行，后写入代码或构建流程；未登记不得引入。证据标签口径遵循 `AI_CONTEXT/DEVELOPMENT_RULES.md`（`[已验证-本机]` / `[已验证-上游源码]` / `[待验证-真机]`）。许可证列以仓库内**实际文件**为准，不以 API 的 SPDX 字段为准。采集日期均为 2026-12-26。

### 2.5.1 启动器 / 后端 / UI 上游

| 上游 | 引用形态 | 固定版本（commit / tag） | 许可证（实测） | 本项目用途 | 证据标签 |
| --- | --- | --- | --- | --- | --- |
| `PojavLauncherTeam/PojavLauncher` | 只读参考（已归档） | `b12ad048157b`（2025-09-23，archived=true） | LGPL-3.0 | 历史基线、JREUtils/JLI_Launch 进程内启动思路 | `[已验证-上游源码]` |
| `AngelAuraMC/Amethyst-Android` | 优先复用/派生 | `9423d6054115`（2026-11-24） | LGPL-3.0 | LWJGL bionic 适配、native hooks、JRE 打包经验 | `[已验证-上游源码]` |
| `FCL-Team/FoldCraftLauncher` | 借鉴/合规复用 | `b39b64cbad0b`（2026-12-26） | GPL-3.0 | FCLCore 下载 Range 状态机、driver hook namespace、VulkanCheck 思路 | `[已验证-上游源码]` |
| `ZalithLauncher/ZalithLauncher2` | 仅借鉴交互与进程模型 | `be191e5d7c31`（2026-12-24） | GPL-3.0 + §7 | JvmService 独占安装器设计（需修正为按实例加锁）、输入/指针资产 | `[已验证-上游源码]` |
| `Kyant0/AndroidLiquidGlass`（Backdrop 2.0.2） | 仅参考视觉与形变参数 | `28df770f7a7b`（分支 `kmp`） | Apache-2.0 | Flutter 主题层的液态玻璃设计 Token 来源 | `[已验证-上游源码]` |
| `ZalithLauncher/VerifiedPluginLoad` | 可作库使用 | `9bda9d9`（前次采集） | LGPL-3.0 | APK 插件 native 加载授权（fail-closed + Ed25519） | `[已验证-上游源码]` |

### 2.5.2 图形 / 驱动上游（本轮新增）

| 上游 | 固定版本 | 许可证（实测文件） | Release 资产（本轮核对） | 本项目用途 | 证据标签 |
| --- | --- | --- | --- | --- | --- |
| `JimVulkan/mali-panvk` | `f43437501d8c` / v1.7.0 | MIT（`LICENSE` 2423B）+ AOSP 头 Apache-2.0 | `mali-panvk-27.0.0-devel-r11.zip` 4.44 MB | **Mali 首选候选**（源码可审计，支持表含 Immortalis-G925） | `[已验证-上游源码]` |
| `zenithblue-oss/panvk-kbase-android` | `f9db75de5ee7` / panvk-kbase-v27.0.0 | **混合**（`NOTICE.md` + `LICENSES/`，含 GPL-2.0 WITH Linux-syscall-note） | `libvulkan_panfrost-android-aarch64.so` 29.78 MB + `SHA256SUMS` + 6 种 `*.adpkg.zip` 各 9.69 MB | Mali 候选之二（通用包 + PanProbe 生态）；需按 NOTICE 分项合规 | `[已验证-上游源码]` |
| `faux123/panvk-faux123-driver-rp4pro` | `e378c41bee1a` / v2.0.0 | MIT 文本（API 报 NOASSERTION） | `panvk_faux123_universal_v2.0.0.adpkg.zip` 6.34 MB | 仅参考实现（基线为 G77，未覆盖 G925） | `[已验证-上游源码]` |
| `MrClone22/PanVK-Mali` | `9052ab34f9d9`（r2） | **缺失**（无 LICENSE，源码未发布） | `panvk-mesa27-adrenotools-r2.zip` 5.61 MB | 仅本机 A/B 实验对照，**禁止进入发行链路** | `[已验证-上游源码]` |
| `K11MCH1/AdrenoToolsDrivers` | `c8b8dbdedada` | **缺失**（无 LICENSE） | —（归档仓，无本项目可用 Mali 资产） | 仅参考分发形态；**含高通提取驱动，禁止再分发** | `[已验证-上游源码]` |
| Mesa（`src/gallium/drivers/zink`、panvk） | GitLab project id=176，默认分支 main，`VERSION`=27.0.0-devel（最新活动 2026-12-26） | MIT | —（自建） | Zink/Kopper 与 PanVK 的上游源码基线 | `[已验证-上游源码]` |

### 2.5.3 本机环境基线（非上游，供对照）

| 项 | 值 | 证据标签 |
| --- | --- | --- |
| 机型 / SoC / GPU | iQOO V2507A / MT6991 / Mali-G925-Immortalis 12 cores r0p1 | `[已验证-本机]` |
| 内核模块 | `mali_kbase_mt6991_r49`（KSU root，Android 16） | `[已验证-本机]` |
| kbase uAPI（UK）版本 | `1.30`（`/sys/module/mali_kbase_mt6991_r49/version` = `r49p1-03bet0 (UK version 1.30)`），DDK r49p1 | `[已验证-本机]` |
| 机上已装第三方渲染器插件 | 11 个 `com.mio.plugin.renderer.*`（含 G925 专用 PanVK，Mesa 26.3.0-devel beta.13-d4），无 LICENSE 文件 → 仅作参考 | `[已验证-本机]` |
| PanVK 加载 / PanProbe 运行 | 未执行 | `[待验证-真机]` |

**维护约定**：每轮调研后在本节追加/刷新行并提交（Conventional Commits：`docs(survey): ...`）；同一上游版本变动时必须同时更新 commit 与 Release 资产名，不允许只改星标数。
