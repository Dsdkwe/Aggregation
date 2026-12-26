# 2. 开源项目调查清单（源码级核查）

调查日期：2026-12-26。调查方式：`git clone --depth 1 --filter=blob:none`、指定分支拉取、codeload tarball 源码离线检索、LICENSE 原文核对、官方文档/官方版本 JSON 核查，以及本机 `readelf`/Python ELF 解析实测。所有 commit SHA 均固定，避免上游后续变动导致结论失真。

---

## 2.1 生态格局总览（相比“Pojav / FCL / ZL2 三分”的旧认知有重要变化）

1. **PojavLauncher 原仓库进入历史维护终点**：`PojavLauncherTeam/PojavLauncher` 最后提交停在 **2025-09-23**（commit `b12ad048...`）。社区资料与 Amethyst/FCL 官方说明均指向 **Amethyst-Android（`AngelAuraMC/Amethyst-Android`）** 作为原班/后继延续方向之一，持续发版（检索到 2026-07 的 1.1.7 发布索引，代码最新 commit 2026-11-23，支持到 26.3-snapshot 的 README 描述）。由于未认证 GitHub REST API 本次返回 403，`archived=true` 布尔字段未由 API 直接读取（状态标记：高置信社区/仓库页面事实，非 API 直读）。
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
- **PanVK（Mesa panvk / `libvulkan_panfrost.so`）**：Mesa MIT；面向 Mali Midgard/Bifrost/Valhall 的 Vulkan 实现。与 Turnip 不同，Mali 设备上的内核 KMD（`mali_kbase`）版本与 ioctl 兼容性是关键约束；部分老 Mali 内核驱动与新版 PanVK 用户态无法直接匹配，因此**不能用 AdrenoTools 的“换 Turnip 包”思维承诺 Mali 普遍可用**。第一阶段仅支持导入/静态识别与明确的实验白名单机制。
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

---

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
