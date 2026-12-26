# 项目知识库（PROJECT_KNOWLEDGE_BASE）

更新时间：2026-12-26。本文记录**已经核查的事实**与明确的假设边界。详细对比与链接见 `docs/architecture/02_OPEN_SOURCE_SURVEY.md`。

## 1. 本机开发环境事实 `[已验证-本机]`

- OS：Ubuntu 22.04 x86_64 沙箱；无 Android 真机连接，`adb` 未安装，`ANDROID_HOME` 未设置，`sdkmanager` 未安装。
- JDK：`Zulu20.28+85-CA (build 20+36)`（OpenJDK 20）；`javac` 可用。
- Gradle：`9.8.2`（内嵌 Kotlin DSL 2.4.10）；系统无独立 `kotlinc`。
- Flutter：**3.0.0 stable（2022-05-09）**，Dart **2.17.0** —— 过旧。（**2026-12-26 第三轮更正**：这条是早期 PC 沙箱的事实；**当前实际操作环境是 Android + proot Ubuntu，`flutter` / `dart` 命令根本不存在**，故 Flutter 相关验证一律只能走云端 GitHub Actions，见第 9 节。）
- Native 工具：CMake、Ninja、Clang、GCC 可用；无 Android NDK。
- OpenSSL：`OpenSSL 3.0.13`，可用 CLI 执行 Ed25519 密钥生成与签名验签（本阶段插件 PoC 已使用）。
- GitHub REST API：未认证共享额度在本环境返回 403（core rate limit 耗尽）；`git clone --filter=blob:none`、codeload tarball、`raw.githubusercontent.com` 可正常获取源码。

## 2. 上游开源项目核查基线（源码快照）

以下 commit 均在本地通过浅克隆/codeload 实际获取源码或 LICENSE 核对：

| 项目 | 仓库 | 核查 commit / 日期 | 许可证（实测 LICENSE 文件） |
| --- | --- | --- | --- |
| Amethyst-Android | `AngelAuraMC/Amethyst-Android` | `9423d6054115767b56de7ed0b83ed18fc1eba3c2` (2026-11-23) | **LGPL-3.0** |
| PojavLauncher | `PojavLauncherTeam/PojavLauncher` | `b12ad048157b3aa255d078c235dd4571e1900309` (2025-09-23) | **LGPL-3.0**（该最终快照 LICENSE 为 LGPL-3.0；历史 v3_openjdk 旧 commit 曾为 GPL-3.0） |
| FoldCraftLauncher (FCL) | `FCL-Team/FoldCraftLauncher` | `b39b64cbad0b07b91aad204378d80b35c1014edc` (2026-12-26) | **GPL-3.0**（核心含 HMCL 衍生代码） |
| ZalithLauncher 2 (ZL2) | `ZalithLauncher/ZalithLauncher2` | `be191e5d7c318ce0d8bb99ece44e6d91d7dadd79` (2026-12-24) | **GPL-3.0 + 第 7 条附加条款**；专有用户协议/隐私政策不在许可内 |
| libadrenotools | `bylaws/libadrenotools` | `8fae8ce254dfc1344527e05301e43f37dea2df80` (2024-09-10) | **BSD-2-Clause**（`linkernsbypass` 子模块单独核对） |
| MobileGlues | `MobileGL-Dev/MobileGlues` | `e341beb88fea57e9e4153d36efa0ba1333f77dc0` (2026-12-05) | **LGPL-2.1** |
| AndroidLiquidGlass (Backdrop) | `Kyant0/AndroidLiquidGlass` | `28df770f7a7b4e5aec58b3a27e4e242c72739625` (2026-12-12) | **Apache-2.0** |
| VerifiedPluginLoad (VPL) | `ZalithLauncher/VerifiedPluginLoad` | `9bda9d9c773dfb90526a5e1d808d1e2a494dd15b` (main, 2026-12-26) | **LGPL-3.0** |
| FCL Android-OpenJDK-Build | `FCL-Team/Android-OpenJDK-Build` | 主分支 `29893fa22535fe3cdc601d562d54800c6f9ca76f`；分支 `Build_JRE_17/21/25` | 脚本仓库（逐文件核对） |

**关于 Pojav 停更/归档**：Git 记录最后提交为 2025-09-23；多个社区与仓库索引页面报告原仓库于当日归档并指向 Amethyst-Android 后继，FCL 官方文档亦声明其后端基于 **Amethyst-Android**。因 GitHub REST 返回 403，本次未直接读取 API `archived` 布尔字段，标记为“高置信上游状态、非 API 字段直读”。

## 3. 运行时与进程模型事实

1. **Amethyst / Pojav（`[已验证-上游源码]`）**：
   - Manifest 进程：`:launcher`（默认/显式）、`:game`（`MainActivity` 游戏界面）、`:gui_installer`（`JavaGUILauncherActivity` 安装器 GUI）。
   - JVM 启动：Java 侧 `JREUtils.initJavaRuntime` 先 `dlopen` `libjli.so`、`libjvm.so`、`libjava.so` 等；native `app_pojavlauncher/src/main/jni/jre_launcher.c` 通过 `dlopen("libjli.so")` + `dlsym("JLI_Launch")` 在**当前进程内**启动 HotSpot，并重置大量信号处理器（对 `SIGSEGV` 临时设 `SIG_IGN` 以绕过 Android 警告），用 `abort_waiter_thread` 监控 `SIGABRT` 后调用 `nominal_exit`。
   - 限制：HotSpot + LWJGL/GLFW native 状态在同一 OS 进程内**不能可靠地 `DestroyJavaVM` 后再次重启同一进程**。因此一个游戏进程实例退出后应废弃该进程，下次启动用干净进程；不能指望在存活进程里反复重开 JVM。
2. **FCL（`[已验证-上游源码]`）**：
   - Manifest 进程：游戏 `JVMActivity` 在 **`:jvm`**（独立进程），崩溃页 `JVMCrashActivity` 在 **`:crash`**。
   - `JVMActivity` 使用 `TextureView`（非 `SurfaceView`）+ SDL (`org.libsdl.app.SDLActivity`) + DrawerLayout 游戏内菜单；支持 `FORCE_RESOLUTION` letterbox（按比例改 `TextureView` 尺寸并居中），且**输入换算坐标与布局父容器实测尺寸同源**。
   - `GameService` 与游戏同进程（在 `JVMActivity.onCreate` 中启动），`START_NOT_STICKY`，API 34+ 使用 `FOREGROUND_SERVICE_TYPE_SPECIAL_USE`。源码注释明确说明其用途是提升进程优先级、避免切后台后被当缓存进程优先回收，**并不保证永久不被杀**。
   - 游戏启动核心 `FCLGameLauncher` 继承 `com.tungsten.fclcore.launch.DefaultLauncher`（HMCL 血统）。`DefaultLauncher` 中强制默认 `UseG1GC` 的代码已被注释掉——FCL 不盲目覆盖所有 GC 参数。
3. **ZL2（`[已验证-上游源码]`）**：
   - Manifest 进程包括 `:game`（游戏/游戏相关 Service）、`:filemanager`、`:jvm`（安装器等 JVM 任务）；`foregroundServiceType="specialUse"`。
   - `GameJVMRunner.kt` 中 `:jvm` 用于跑 ModLoader 安装器等任务，通过前台服务 `JvmService` 执行、本地 `JVMSocketServer` 回传退出码，失败按 **JRE 8 → 17 → 21** 顺序重试；并把 `:jvm` 和 `:game` 视为互斥进程，等待退出超时后强杀。这是安装器 JVM 复用的实现，**不是游戏进程本身在 `:jvm` 的设计证据**。
   - ZL2 有 `PetLib`（`com.movtery.petlib`）：基于 glTF/GLB、骨骼与蒙皮的 3D 角色宠物库（经典/ slim 玩家模型），**不是 Bongo Cat 键盘猫**。Bongo Cat 仍须自行设计 2D/序列帧或 Spine/Live2D（注意 Live2D 商用授权）叠加层。
   - ZL2 自定义指针：`LWJGL/patches/.../CursorRegistry.java` 管理 GLFW shape 映射；SDL 层 `SDLActivity.createCustomCursor(int[] colors, w, h, hotSpotX, hotSpotY)` 与 `PointerIcon.create(bitmap, hotspot)` / `setPointerIcon` 支持静态位图自定义指针。Android `PointerIcon` 本质是静态 Bitmap，GIF/动态指针需要定时换帧或自绘软件光标。

## 4. JVM 与 GC 事实

1. **Java 版本要求 `[已验证-官方文档]`**：
   - Mojang 官方 `version_manifest_v2.json`（2026-12-26 实时查询）：最新正式版为 **26.4.1**（发布于 2026-12-17），其版本 JSON `javaVersion = {"component":"java-runtime-epsilon","majorVersion":25}`，LWJGL 为 **`3.4.3-mojang-2.15.0`**。
   - 因此必须支持 **JRE 8（老 Forge 1.7.10/1.12.2 生态）/ JRE 17（MC 1.18–1.20.4）/ JRE 21（MC 1.20.5+ 与部分老新版本）/ JRE 25（26.4+ 等新版本）**。Minecraft 具体版本所需 Java 一律以该版本官方版本 JSON 的 `javaVersion.majorVersion` 为准，不写死经验表。
2. **Android OpenJDK 构建现状 `[已验证-上游源码]`**：
   - FCL `Android-OpenJDK-Build` 支持分支：`Build_JRE_8`、`11`、`17`、`21`、`25`；README 表显示 JRE 25 提供 `aarch64` 与 `x86_64`，不提供 `arm`/`x86`。
   - JDK 17/21 构建固定 `NDK_VERSION=r21`、`API=21`、`JVM_VARIANTS=server`、`JVM_PLATFORM=linux`（在构建系统看来 target 是 linux，靠 `patches/jdk*android.diff` 打 Android/Bionic 补丁）；配置 `--enable-headless-only=yes`、`--with-jvm-features=-dtrace,-zero,-vm-structs,-epsilongc`。
   - JDK 21 另有补丁修复 `InitializeNode::coalesce_subword_stores` 在旧 clang 下 `-O3` 误编译（`jdk21u_memnode_o1.diff`）与 `-static-libgcc` 问题——证明该移植链有特定编译器版本敏感性，不可随意换 NDK。
   - JDK 25 分支 `set_devkit_path.sh` 使用 **NDK r28**（NDK r28+ 默认 16KB ELF 对齐），并加 `-D__ANDROID__=1 -Wno-int-conversion -Wno-error=implicit-function-declaration`。
   - 补丁中包含 `src/hotspot/os/linux/os_linux.cpp` 修改，但未发现专门启用/移植 ZGC 的 `gc/z` 补丁。**构建参数未显式 `-zgc` 不等于 ZGC 在 Bionic 可运行**（ZGC 依赖多映射/地址空间着色、特定虚拟内存与信号/mmap 行为，且 Android/Bionic 页大小与 SELinux 限制不同）。状态：**Android ZGC 支持未证实，必须用目标 JRE 二进制探针实测**。
3. **ZGC 版本规则 `[已验证-官方文档]`**：
   - ZGC 正式版自 JDK 15；JDK 21 引入分代 ZGC（JEP 439），开启为 `-XX:+UseZGC -XX:+ZGenerational`（不加分代参数仍是非分代）；JDK 23 分代成为默认（JEP 474）；JDK 24 移除非分代模式（JEP 490）。
   - 本机 JDK 20 实测：`java -XX:+UseZGC -Xlog:gc:stdout -version` 返回 0 且输出 `Using The Z Garbage Collector`；`-XX:+ZGenerational` 报 `Unrecognized VM option 'ZGenerational'`（退出码 1）；G1 日志为 `Using G1`，Parallel 日志为 `Using Parallel`。
   - 结论：GC 能力检查必须**实际启动候选参数并同时校验退出码与 `-Xlog:gc` 日志中的收集器名称**，不能只看 JDK 版本号或参数名是否被接受（部分参数可能被忽略或延后到分配时才报错）。

## 5. 图形、Vulkan 与驱动事实

1. **Minecraft 官方 Vulkan 后端 `[已验证-官方文档]`**：
   - `Minecraft Java Edition 26.2`（2026-06-16 正式版）官方加入**实验性 Vulkan 渲染后端**，设置项 `Graphics API` 有三个值：`Default`、`Prefer Vulkan (Experimental)`、`Prefer OpenGL`。Default 当时等同 Prefer OpenGL；Prefer Vulkan 会尝试 Vulkan 并在不支持/启动失败时回退 OpenGL；Prefer OpenGL **不接触 Vulkan**。
   - 官方公布当时要求：Vulkan 1.2 + `dynamic rendering` + `push descriptors`（并说明要求可能变化），F3 `system_specs` 可查看当前 `backend_name`（`Vulkan` 或 `OpenGL`）。官方明确标注“实验性，可能更慢或不稳定”。
   - FCL 源码映射：`options.txt` 键为 **`preferredGraphicsBackend`**，FCL 选项值为 `"default"` / `"opengl"` / `"vulkan"`（`LauncherHelper.kt` 写入 `gameOption.set("preferredGraphicsBackend", ...)`）。
2. **FCL 原生 Vulkan 能力检查 `[已验证-上游源码]`**：
   - `VulkanDependency.kt` `MIN_MC_VERSION = "26.2"`，按版本区间声明依赖（说明依赖会随 MC 版本变化）：26.2 起要求 `VK_KHR_synchronization2`、`VK_EXT_vertex_attribute_divisor`、`VK_KHR_swapchain`、features `multiDrawIndirect`、`samplerAnisotropy`、`shaderDrawParameters`、`timelineSemaphore`、`hostQueryReset`、`synchronization2`、`vertexAttributeInstanceRateDivisor` 等；26.2（至 <26.3）额外要求 `VK_KHR_dynamic_rendering`、`VK_KHR_push_descriptor` 与 `fillModeNonSolid`（26.3 起部分依赖调整）。
   - 同时说明两点：①官方 26.2 发布页写的最低要求与 FCL 实际检测项并不完全相同（FCL 是按实际运行 profile 加了更细检测项）；②FCL 对缺失 `EXT_vertex_attribute_divisor` 但有 `KHR` 的设备用 `vkshim` 合成扩展，对缺 `fillModeNonSolid` 的设备降级模拟为实心（仅系统驱动 shim 路径），并记录 `usedCustomDriver` 判断实际加载是否成功。
3. **Zink 要求（Mesa 官方文档 `docs.mesa3d.org/drivers/zink.html`）`[已验证-官方文档]`**：
   - Zink 是 Mesa Gallium 驱动，把 OpenGL 调用转成 Vulkan 调用，**不等于 VulkanMod，也不等于游戏原生 Vulkan 后端**。
   - 即便 Zink 最低 GL 2.1 也有大量必需 Vulkan 扩展/Features（如 `VK_EXT_provoking_vertex` 含 line rasterization 子特性、`VK_EXT_custom_border_color` + `customBorderColorWithoutFormat`、`fillModeNonSolid`、timeline semaphore、dynamic rendering 等）；GL 3.2/4.x 继续叠加 geometry/tessellation shader、`transform_feedback` 等要求。因此**只看 `Vulkan 1.x` 版本号判断 Zink 可用是完全错误的**，应结合 Mesa `VP_ZINK_requirements.json` 与实测 GL 上下文创建结果。
4. **驱动加载与 linker namespace `[已验证-上游源码]`**：
   - libadrenotools 官方 `driver.h` 说明：
     - 支持 Android 9+、arm64；`useLegacyPackaging = true`（即 `.so` 解压到 `nativeLibraryDir`）是其 hook 目录机制要求；
     - `customDriverDir` **不能在 `/sdcard` 或外部存储**，必须在 `/data/user/0/<pkg>/files/...` 等内部私有路径；
     - API < 29 无 `memfd` 时需 `tmpLibDir`；
     - `adrenotools_set_turbo` 官方注释明确写 *thermal constraints will still be applied*。
   - FCL 自研 `driver/hook.c`（`linkerhook`）+ `androidnsbypass`：hook `android_dlopen_ext`，匹配文件名含 `"vulkan."` 时创建隔离 namespace `"custom-driver-NS"`（`ANDROID_NAMESPACE_TYPE_SHARED_ISOLATED`），其搜索路径用环境变量 `DRIVER_PATH`、父/链接 namespace 用 Vulkan loader 的 `extinfo->library_namespace`，再按 `DRIVER_LIB`（默认 `libvulkan_freedreno.so`）加载驱动；导出 `fcl_linkerhook_driver_state()`（0 未尝试 / 1 成功 / 2 失败）供检测器确认真实加载状态。
   - **FCL 预置 `libvulkan_freedreno.so` 本机静态实测结果 `[已验证-本机]`**（`tests/phase1/elf_check/` 复核）：
     - `ELFCLASS64`、`EM_AARCH64`、大小约 10MB；
     - 所有 `PT_LOAD` 的 `p_align = 0x1000`（4096 对齐），**不满足纯 16KB 页大小要求**；
     - `DT_NEEDED` 为 `libcutils.so`、`libhardware.so`、`liblog.so`、`libnativewindow.so`、`libsync.so`、`libm.so`、`libz.so`、`libdl.so`、`libc.so`。其中前几个属于系统/vendor 命名空间库而非公开 NDK 库——解释了为何自定义驱动 namespace 必须挂到 Vulkan Loader 所在 namespace 下继承依赖。
   - 另有第三方源码分析报告符号污染事故（内部函数指针变量命名为 `android_get_exported_namespace` 被导出，导致其它库把变量当函数跳转崩溃）——我们的 native hook 库必须默认 `-fvisibility=hidden`，内部符号加 version script/localize，禁止导出 `android_*` / `vk*` 同名符号（搜索来源：第三方技术草稿，作为设计警示，不作为已复现事实）。
5. **PanVK 与 Mali 边界**：用户总纲要求不能把 AdrenoTools 当 Mali/PanVK 通用方案。补充原则：PanVK（Mesa `panfrost` Vulkan 驱动，产物常见名 `libvulkan_panfrost.so`）用户态必须与设备 Mali **内核 KMD（`mali_kbase`）ioctl 版本/ABI** 匹配，且依赖的 kernel 接口与 Turnip 面向高通 KGSL 的路径不同；FCL 的 `driver_gpu` 字段虽已定义 `mali`，但其 `linkerhook` 的 namespace 加载路径是否在所有 Mali 驱动上验证成功仍需逐驱动真机验证。**第一阶段只承诺：驱动包导入/识别/ELF 与依赖预检/实例绑定/快照回滚框架，以及系统驱动默认路径；不承诺任意 Mali 机器可加载第三方 PanVK**。
6. **16KB 页大小官方要求 `[已验证-官方文档]`**：Android Developers《支持 16 KB 页面大小》：Android 15 起 AOSP 支持 16KB；以 API 35+ 为目标的应用 2027-02-01 起在 Google Play 更新需满足 16KB；NDK r28+ 默认 16KB ELF 对齐；r27 及更低需 `-Wl,-z,max-page-size=16384`；运行时禁止硬编码 `PAGE_SIZE=4096`（NDK r28 在 64 位 ABI 默认不定义 `PAGE_SIZE` 宏），应使用 `getpagesize()`/`sysconf(_SC_PAGESIZE)`；建议 AGP 8.5.1+ 与未压缩 native 库对齐。注意这与 libadrenotools `useLegacyPackaging=true` 的要求存在张力，见风险 R-07。

## 6. UI / 液态玻璃 / 模组生态事实

- **Kyant0 AndroidLiquidGlass**：当前仓库已发展为 Compose Multiplatform 的 **`io.github.kyant0:backdrop`** 库（坐标 `backdrop:2.0.2`），README 明确说明它是 backdrop 效果库，**不提供高层 UI 组件**（按钮等只是 catalog 示例），许可证 Apache-2.0。**它是 Compose Multiplatform/Kotlin 库，不是 Flutter 包，不能在 Flutter UI 中直接依赖**。Flutter 的液态玻璃主题只能参考其光学参数（折射、色散、模糊、高光边缘、按压形变）用 Flutter `BackdropFilter`、自定义 shader/FragmentProgram 或绘制层自研，并提供性能降级开关；原生 Android 视图侧若个别使用 Compose 组件则需额外引入 Compose runtime，第一阶段不做。
- **Create / Valkyrien Skies / Axiom / ZSTD**：
  - **Create（机械动力）**：传动与机械动画渲染重、衍生附属模组极多；不同 Create 版本渲染管线（如 Flywheel 相关后端）差异大，须按 MC 版本固定兼容矩阵实测。
  - **Valkyrien Skies (VS2)**：物理引擎驱动船只/移动结构（MC百科与 Modrinth 页面核实支持 1.12.2–1.20.1 等多 Loader 区间，2.4.x 声明对 Create 6.0 的兼容），物理线程与自定义碰撞/渲染对 native 内存、线程调度与 OpenGL 后端稳定性敏感；通常还需 Kotlin for Forge / Cloth Config / Kotlin stdlib 等前置（以具体 mod 元数据为准）。
  - **Axiom（世界编辑器，Moulberry）**：官方下载页显示当前版本（如 v6.2.1）面向 **Fabric**，已适配到 MC 26.4 及 1.20.1–1.21.x 多版本，采用自带 EULA（商业使用付费等限制，许可证 All Rights Reserved 见第三方平台标注）。技术社区反馈其依赖 ImGui 原生库，在 Android 上面临桌面 glibc `.so` 不可直接加载、ARM64 与 OpenGL ES/GLSL 差异问题（该来源为第三方教程，具体 native 依赖名需在下载真实 Axiom jar 后解包核实）。**绝不可在插件市场重新分发 Axiom 文件**。
  - **“ZSTD”与 DH（2026-12-26 发起人已澄清）**：发起人第 8 条明确其需求是 **让 DH（Distant Horizons，地平线 LOD Mod）直接运行、无需手动补全库**。社区里 DH 安卓崩溃常与 zstd 混在一起，根因已由源码/二进制证实：①DH 自带桌面 glibc `libzstd-jni` 依赖 `libpthread.so.0`（Bionic 无此库）；②DH 把 `com.github.luben.zstd` 重定位为 `dhcomgithubluben.zstd`，JNI 符号变为 `Java_dhcomgithubluben_zstd_*`；③DH 把 `org.sqlite` 重定位为 `dh_sqlite`，JNI 符号变为 **`Java_dh_1sqlite_*`**（JNI `_`→`_1`），JDBC URL 变为 `jdbc:dh_sqlite`；④`sqlite-jdbc` 在 3.50.1.0 才修好非 Termux Android 平台识别（issue #1210），不能靠全局 `-Dos.name=Android` 绕过。
    - **已实测参考二进制**：ZL `NativeLibPlugin`（`plugin/zstd-jni-dhcompat`）AAR 中的 `libzstd-jni-1.5.7-6-dhcompat.so`（arm64-v8a，603,112B，SHA-256 `142005e9b26e0797eb7d3ab64503803522939726d5c964cc1f77fc7665e3c79f`）`PT_LOAD` 全部 `p_align=16384`（16KB 兼容），`DT_NEEDED` 仅 `libm/libdl/libc`，导出 **296 个 `Java_` 符号（同时含标准与 `dhcomgithubluben` 双前缀）**。Amethyst `Tools.java:510` 通过 `-DZstdNativePath=...` 注入；ZL2 通过 `NativePluginManager` 注入 JVM 参数与 `java.library.path`。
    - **安全发现**：ZL `NativeLibPlugin` 模板 `build.gradle.kts` 公开写死签名库密码 `common_plugin` 且 `common_plugin.jks` 公开，任何人可伪造同签名插件 APK——**本项目不扫描/信任第三方 APK 原生插件，改用一方 CI 固定 commit 编译的 `mc-native-compat` 包 + SHA-256/签名锁定**。完整方案见 `docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`。

### 6.1 发起人锁定的平台与授权基线（2026-12-26）

- 项目许可证：**GPL-3.0-only**（ADR-0001 `Accepted`）。
- 最低系统：**Android 11（`minSdk = 30`）**；正式支持 ABI：仅 **`arm64-v8a`**（`x86_64` 仅开发模拟器辅助）（ADR-0012）。
- 安全区默认：自动圆角/挖孔计算 + F3 硬保护底线 + **纯黑黑边**；登录：**Microsoft 官方 OAuth + 本地离线账户**；插件信任：**安全优先**（执行代码/native 必签名验哈希 + 权限确认，封禁永不放行）。

### 6.2 真机测试设备池（详见 `docs/performance/DEVICE_TEST_MATRIX.md`）

1. **iQOO Z10 Turbo+（`V2507A`）**：天玑 9400+、**Immortalis-G925**（用户口述 mailG925）、12/16GB、AMOLED 圆角；用户自报 **Android 16 + 已 Root**（Root 管理器类型待问）。Mali/Immortalis 阵营与 Root 调频门禁主测机（**不能在此机用 AdrenoTools/Turnip**）。
2. **联想小新 Pad Pro 13（`TB376FC`）**：骁龙 8s Gen 4（Adreno 825 公开规格待探针复核）、8/12GB、13" 3504×2190 144Hz LCD；用户自报 **Android 17**（出厂安卓16，待探针确认），未说明 Root 按普通权限处理。Turnip 绑定与 3.5K 大屏主测机。
3. **一加 Ace 6（朋友）**：骁龙 8 Elite、Adreno 830、Android 16（ColorOS），非 Root 测试包回传。
4. **荣耀 WIN RT（朋友）**：骁龙 8 Elite、Adreno 830、12/16GB、6.83" 2800×1272 **185Hz** OLED 中置挖孔、Android 16（MagicOS 10），非 Root 测试包回传。
5. **真我 Q3s**：用户口述“骁龙755”实为官方 **骁龙 778G / Adreno 642L**，6/8GB，6.6" LCD **左上挖孔**，用户自报 Android 12（出厂安卓 11）。用于测试 `WindowInsets` 左上挖孔对 F3 的保护、小内存预算与 Turnip 对 642L 的真实支持度（不预设可用）。
6. 设备池覆盖 OriginOS / ZUI / ColorOS / MagicOS / realme UI 五种 ROM 与 Android 12～17；`minSdk=30` 下限用 API 30 `arm64-v8a` 模拟器冒烟门禁。

## 7. 核心术语与易混概念

- **游戏原生图形 API**：Minecraft 自身选择的底层 API（OpenGL 或 26.2+ 官方实验性 Vulkan）。决定权在游戏 `options.txt` / 渲染初始化代码。
- **渲染器实现**：原版渲染器、Iris/Sodium 光影管线、或 VulkanMod（将游戏渲染器改写为 Vulkan 的 Mod）。VulkanMod 与官方 Vulkan 后端、OpenGL→Vulkan 转译是三件事。
- **OpenGL 转换/实现后端**（仅当游戏走 OpenGL）：GL4ES/NG-GL4ES（GL→GLES）、MobileGlues（GL→GLES 3.2）、Zink（GL→Vulkan，Mesa）、ANGLE（GLES→Vulkan 或原生 GLES）、VirGL（虚拟 GPU 转译）。
- **GPU 驱动**：系统 Vulkan/GLES 驱动（Qualcomm Adreno 闭源驱动、Mali 闭源驱动）或自定义用户态驱动（Turnip `libvulkan_freedreno.so`、实验性 PanVK `libvulkan_panfrost.so`）。
- **超分（Upscale）**与**帧生成（Frame Generation）**：超分降低内部渲染分辨率再放大/重建细节；帧生成提高显示输出帧率，**不改变游戏模拟 tick 速率**。

## 8. 2026-12-26 第二轮：UI 需求 v1.1、fork CI 事实与安全纪律

### 8.1 UI 需求 v1.1（12 条，全文见 `docs/requirements/UI_REQUIREMENTS_ADDENDUM.md`）
1. 横屏优先，主界面布局参考 ZL2。
2. 主界面 4 锚点：右下角「开始游戏」；其上方版本选择器；选择器左侧实例设置齿轮；右上角全局设置齿轮。
3. 全局设置与实例独立设置彻底分离。
4. 全局设置与实例设置**均支持环境变量**。
5. ADB 与 Root 各自独立全局管理页（不入实例设置）。
6. 每实例可独立配置：OpenGL / Vulkan 原生直通 / OpenGL→Vulkan / GPU 驱动 / 超分 / 帧生成。
7. 超分与帧生成各有 A 模式（渲染管线内）与 B 模式（画面捕获）。
8. 下载源默认不内置，文本配置导入；须调研 ZL2 与 FCL 格式；须支持 GitHub 镜像源（调研结论：**未开始**）。
9. Bongo Cat 以插件形式提供。
10. 鼠标指针图片替换优先复用 ZL2 已有实现。
11. 游戏视口保留圆角安全边距，且实时 F3 左上角信息可见。
12. UI 使用 Flutter + 业务逻辑与主题分离 + 预留 Liquid Glass。

✅ **已闭环（2026-12-26 第三轮）**：冲突已由 **D-UI-01 裁决 = 采用 Flutter**（ADR-0020，状态 Proposed / 待发起人书面签字）解决；ADR-0017 的「以 ZL2 作 UI 基座」被部分取代，ZL2 降级为参考实现；Kotlin 保留为系统侧运行时桥；**液态玻璃层不绑定业务逻辑**。详见第 9 节。

### 8.2 fork `Dsdkwe/ZalithLauncher2` 与 CI 事实
- `main` = `1df16e02ebb41e6642b058db916fbaace37b5894`（已含「构建矩阵裁剪为仅 arm64」+ AGENTS 补充）。
- run `51941793992` = `completed success`，`jobs 1`（Build / build (arm64)），artifact `debug apk (arm64)` 215,349,309 B，id `17909198288`。
- workflow id：`469080967` Build APK、`469080969` Build CI、`469080970` Android CI、`469110232` POC Unit Test。
- **push 行为差异**：`main` 的 push 不自动产生 run（需 `workflow_dispatch`，返回 204）；`poc/**` 分支 push **会**自动触发。
- **GitHub code search 对该 fork 未索引**（已知存在的串也 0 命中）→ 「全仓无引用」类结论只能靠本地 grep/tree 遍历，不得引用 code search。

### 8.3 ZL2 源码事实更正（`[已验证-上游源码]`，本地快照 /root/survey/zl2）
- `javaRuntime` / `jvmArgs` 的全局回退在**调用方**而非 `Version`：`GameLauncher.kt:162`（jvmArgs）、`GameLauncher.kt:362-363`（javaRuntime）、`JvmLauncher.kt:76-80`（useUserJvm 分支直接用 `GameSettings.jvmArgs`）。
- `Version.kt:245/247/249` 三个 getter 无回退，仅返回 `versionConfig` 字符串。
- `gameArgs` 在已检查的 4 个启动链文件中 **0 消费点**；`GameSettings` 原本**没有** `gameArgs`（本轮 PoC 新增）。；全仓核实**未完成**（受 code search 未索引限制）。
- `app_build.gradle.kts` 已有 `testImplementation(libs.junit)`、`mockwebserver3`、`androidx.ui.test.junit4`、`testOptions.unitTests.isReturnDefaultValues = true` → 纯函数单测可在 CI 上跑。

### 8.4 安全纪律（详见 ADR-0019）
- token **不得**出现在脚本、日志、git 提交、命令行参数（`/proc/*/cmdline` 对同用户可读）。
- 只存 `~/.git-credentials`（chmod 600）；脚本用 `sed -E 's#https://[^:]+:([^@]+)@.*#\1#'` 提变量，curl 用 `-H @header_file`。
- 事件：`/root` 下 9 个 shell 脚本曾含明文 token（已脱敏为 `ghp_REDACTED`），运行中 curl 的 token 已 pkill 并改为 header 文件方式；token 视为**已泄露**，须发起人 Revoke + 新建 fine-grained PAT（仅 `Dsdkwe/Aggregation`、`Dsdkwe/ZalithLauncher2`；Contents/Actions R&W + Metadata R）。

### 8.5 PoC 分支 `poc/setting-origin`（ADR-0018）
- commit `39ec262b0eb6bcdc8b552eb38c97462f488c9be0`（基于 `main` `1df16e02`）。
- 新增 `InstanceArgMerger.kt`（ArgMergeMode FOLLOW_GLOBAL / OVERRIDE / APPEND，key 归一化，tokenize/join 支持引号）、`InstanceArgMergerTest.kt`（12 个 JUnit 用例）、`.github/workflows/poc-unit-test.yml`；`Version.kt` 增 `resolveJavaRuntime/resolveJvmArgs/resolveGameArgs` 等（语义与原 getter 逐项等价）；`GameSettings.kt` 增 `gameArgs`。
- **行为变化：无**（未改调用点）；**真机验证：无**；单测结论以 CI run 为准。
- **CI 结论（2026-12-26）**：commit `732aaf02`（修正测试断言）→ POC Unit Test run `51944058350` `completed success`（12/12），Build CI run `51944058343` `completed success`；首轮 run `51943387001` failure 是测试断言写错（`join()` 对整个含空格 token 加引号），非实现缺陷。
- `[未验证]` 真机行为仍未验证。

## 9. 2026-12-26 第三轮：D-UI-01 裁决 Flutter、Liquid Glass 事实与 PAT 写权限边界

### 9.1 裁决与边界（ADR-0020，**Proposed / 待发起人书面签字**）
- **D-UI-01 = 采用 Flutter 作启动器 UI 技术栈**（发起人 5 条理由：Liquid Glass 主题、统一管理横屏 UI/组件/动画/主题、UI 与 Kotlin/Java/C++ 底层解耦、调研 `Kyant0/AndroidLiquidGlass` 与 `fluid_glass`、优先验证 Impeller 下 Shader/折射/模糊/动画性能）。
- 三条硬约束：**玻璃层不绑定业务逻辑**（presentation only，不调用 `ControlApi`）；**Kotlin 保留**作系统侧（系统服务/权限/ADB/Root/Activity/Service/JNI 桥接）；文档更新不得代签（签字栏一律留空）。
- ADR-0017 被**部分取代**：ZL2 fork 由「UI 与业务基座」降级为**参考实现**，其「附录 Flutter 条款作废」随之失效；其余内容继续有效。

### 9.2 三项外部来源核查结论（上轮调研，本轮未重新核查）
- **`Kyant0/AndroidLiquidGlass`** `28df770f`：Compose Multiplatform 库 `io.github.kyant0:backdrop:2.0.2`、Apache-2.0、**无高层组件**（catalog 仅为示例）、底层为 AGSL `RuntimeShader` ⇒ **不能作为 Flutter 依赖**，只可参考其光学参数。
- **`fluid_glass` 0.6.1**：上述库的 Dart 移植（+ `Kyant0/Shapes`），**依赖 Impeller**；不支持时 `isRuntimeShaderSupported()` 返回 false 并自动降级 blur/tint；组件齐备（`LiquidButton / LiquidPanel / LiquidBottomTabs / LiquidSettingsSection` 等）；两条约束：Backdrop 必须显式传、包裹玻璃的 `Stack` 要 `clipBehavior: Clip.none`。本轮**未采用**，记为候选库。
- **Flutter 官方 `.frag` 规则**（源码核实：`engine/src/flutter/lib/ui/painting.dart`，本地副本 `/root/uicheck/painting.dart`）：`shaders:` 声明后由引擎自动填两个 uniform（首个 `vec2` = 图像尺寸、首个 `sampler2D` = 背景），Dart 侧不得再设；`ImageFilter.shader` **仅 Impeller 可用**，否则抛 `UnsupportedError`；`isShaderFilterSupported` 上游实现即 `=> _impellerEnabled`；GLES 下 `uv.y` 需翻转；不支持 UBO / SSBO / `uint` / `bool`。

### 9.3 原型工程 `launcher-ui/prototype/`
- 16 文件 / 约 1530 行，**零外部依赖**（仅 Flutter SDK + `flutter_lints`）；`android/` 不入库（由 CI `flutter create` 生成）。
- 分层单向依赖 `pages → glass/theme → state`；`lib/glass/GlassEngine` 在非 full 档 / 非 Impeller / shader 未加载 / box 尺寸 ≤0 时一律返回 null，Widget 回退 blur+tint **不抛错**；`GlassQuality` 四档降级（`pickGlassQuality` 阈值为**初值**，未调优）。
- `pubspec.yaml` 一处缩进错误（`uses-material-design` 顶格）已修。

### 9.4 CI 与**未验证**状态
- 新增 `.github/workflows/flutter-prototype-ci.yml`：job `analyze-and-test`（`flutter analyze --no-fatal-infos` + `flutter test --reporter expanded`）、job `android-debug-apk`（`flutter create --platforms=android` → `flutter build apk --debug --target-platform android-arm64`，artifact `ui-prototype-debug-apk`，保留 14 天）；路径过滤仅 `launcher-ui/prototype/**` + 该 workflow 文件本身，不影响 `phase1-ci.yml`；`subosito/flutter-action@v2` 用 `channel: stable` **未锁版本**（待发起人决定是否写死 `flutter-version`）。
- **`[已验证-CI]` 2026-12-26 首次云端运行全绿**：push 成功后 `flutter-prototype-ci` run **`51948139328`**（head `337c01b`）= `completed success`（12:31:50Z → 12:35:43Z，attempt 1）；`analyze-and-test` 与 `android-debug-apk` **两 job 的每个 step 均 success**（pub get / analyze / test / Set up JDK 17 / Generate android platform scaffold / Compile shaders and build debug APK (arm64) / Upload debug APK）。⇒ **`impellerc` 真的编译了 76 行 `glass_refract.frag`**，shader 契约（首 `vec2 uImageSize` + 首 `sampler2D uBackdrop`）在真实引擎上通过；`flutter analyze` / `flutter test`（两个测试文件）也全过。artifact `ui-prototype-debug-apk` = **40.18 MB**（artifact id `17912635524`，过期 2027-01-09T12:35:20Z）；同批 `phase1-ci` run `51948139322` 亦 success。
- **仍未验证（纪律线）**：真机 Impeller 帧率 / 功耗 / 发热 / 降级观感**全未实测**（APK 尚未装机）；`pickGlassQuality` 阈值为初值；本机无 Flutter/Dart，Dart 编译只发生在 CI；`subosito/flutter-action@v2` 的 `channel: stable` 未锁版本（实际解析版本见 CI "Toolchain versions" 步骤）。

### 9.5 PAT 权限边界（重要坑，已写入 ADR-0019 补记）
- 新 fine-grained PAT：`GET /user` = `Dsdkwe`；可见 9 个仓库；`POST /user/repos` → **403**（无建仓权）；`PUT /repos/.../contents/...` → **403 `Resource not accessible by personal access token`**；`git push origin main` → **403 `Permission to Dsdkwe/Aggregation.git denied to Dsdkwe`**。
- **`GET /repos/Dsdkwe/Aggregation` 返回的 `permissions{admin:true, push:true}` 是「用户对仓库」的权限，不能用来推断 token 是否可写**——本轮曾据此误判，已被实测推翻。
- 结论：该 PAT 的 **Contents 只有读**；推送 workflow 文件还需 **Actions / Workflows: Read and write**。因明文已泄露，**建议吊销重签并一次补齐权限**。
- **本地 git 状态（2026-12-26 第四轮更新）**：三次提交 `1170e24`（原型 + CI）、`7b582ca`（UI 文档）、`337c01b`（AI_CONTEXT 同步）**已全部推送成功**（`eb7b03b..337c01b main -> main`），`origin/main` 与本地一致；`origin/main` 的 `.github/workflows/` 已含 `flutter-prototype-ci.yml`（blob `0f7b1472`）。上一轮的 403 已由发起人侧解决，**不再需要凭据体检**。
- **泄露面自查（发起人硬约束「别把 token 写进仓库」）**：树扫描 `grep -rIl -E 'ghp_…|github_pat_…|gho_…'`（排除 `.git`）= 0 命中；`git grep -Il` 扫 `HEAD` = 0 命中；`git log --all -S'github_pat_'` / `-S'ghp_'` 只命中 `7b582ca`、`53f6490`，逐条看上下文均为**脱敏占位叙述**（`github_pat_…`、`ghp_REDACTED`），**不是可用凭证**⇒ 无需改写历史。真实 token 仅存在 `~/.git-credentials`；CI 轮询/下载脚本均在 Python/shell 内读文件取 token，不落盘、不入命令行参数。
- 仍有效的历史坑：`GET /repos/Dsdkwe/Aggregation` 的 `permissions{admin:true,push:true}` 不能推断 token 可写；明文已泄露的旧 PAT 建议吊销重签（未决议题，保留备查）。

### 9.6 第五轮（2026-12-26）：真机验证底座 + 基线固化
- **唯一测试产物已封存**（用户硬要求「不要覆盖」）：`/storage/emulated/0/Download/ui-proto-baseline/app-debug-337c01b-run51948139328.apk`（76,900,702 B，`cp -p`），`SHA256SUMS.txt` 同时记 APK `d0de9216…0d4ad20` 与 zip `e1135c40…f7db88b`。
- **CI 实际工具链 `[已验证-CI 日志]`**：Flutter 3.50.4 / Dart 3.14.4 / DevTools 2.61.0 / Framework `fd84ba6db8` / Engine `6aa67838…`(rev `9cd60c2018`)；APK 内 `META-INF/com/android/build/gradle/app-metadata.properties` → `androidGradlePluginVersion=9.3.1`；Gradle **9.5.0 为 Flutter 3.50.4 模板默认（日志未见字面值，标为推断）**；模板常量 KGP 2.4.20 / compileSdk36 / minSdk24 / targetSdk36 / NDK 28.2.13676358。
- **版本锁定**：workflow 两个 job 改 `flutter-version: 3.50.4`（不再只用 `channel: stable`）。
- **`fluid_glass 0.6.1`**：`sdk ^3.13.0` / `flutter >=3.47.0`（兼容当前基线），需 Impeller，带 14 个 `.frag`、146 dart 文件/2.1MB、传递依赖 `material_ui ^1.11.1` / `cupertino_ui ^1.1.7`；**结论：本轮不引入，保持零外部依赖**。
- **四档降级参数/开销**已写成 `docs/ui/GLASS_QUALITY_TIERS.md`（含本轮透亮度调参：blur 18/12/6、panelFill α 0.24/0.34、rim 0.42/0.28/0.16、border 0.34，off 档未动）；GPU 开销**只做结构性描述，无任何帧率/功耗数字**。
- **强制横屏双保险**：`main.dart` 的 `SystemChrome.setPreferredOrientations` + CI 给生成的 AndroidManifest 追加 `screenOrientation=sensorLandscape`（✅ CI 侧 run `51955305140` 验证通过，artifact 第 6 行 `<activity android:screenOrientation="sensorLandscape"`；**真机确认仍待做**）。
- **第五轮提交与 CI 结果（2026-12-26 追加）**：第五轮改动已提交 `f4d968a` 并推送 `main`；`flutter-prototype-ci` run `51955305140` 两个 job **全 success**（`analyze` + `test` 均过 → 既有 widget 断言未被新参数破坏；`Enforce landscape…` / `Record toolchain versions` 新步骤 success）。artifact：`ui-prototype-debug-apk` id `17915100866`（42,129,260 B）、`ui-prototype-build-info` id `17915100867`（1,493 B）。
- **工具链字面值已闭环**：`ui-prototype-build-info/toolchain.txt` 给出 `distributionUrl=…gradle-9.5.0-all.zip`、`id("com.android.application") version "9.3.1"`、`id("org.jetbrains.kotlin.android") version "2.4.20"`、`openjdk 17.0.21.1`（Temurin）；**Gradle/KGP 的「推断」标记已撤销**。
- **真机数据仍然为零**：帧率 / 温度 / 功耗 / 降级观感**全未实测**，唯一填写入口 `docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`「没测就写未测」。
- **文档**：`docs/ui/` 五份（四档开销、fluid_glass 评估、构建记录与 SHA256、真机报告模板、ADR-0017/0020 待审核稿）；ADR 仍为 Proposed，**未代签**。- **第五轮 APK 已下载就绪（未装机）**：`/storage/emulated/0/Download/ui-proto-apk-v2/app-debug.apk`，76,900,954 B，SHA256 `0c98f202f14320b73deba065a9134d9b0851238ef5e0748229c869aa6f794a09`（zip `11563481…`）；apktool 解包确认 `AndroidManifest.xml` 第 14 行 `android:screenOrientation="sensorLandscape"`。基线 APK `d0de9216…` 保持未动。
- 下载坑：artifact zip 单连接直拉仅 ≈10KB/s，改为 8 段 `Range` 并行（`/tmp/pdl2.sh`，blob SAS URL 存 `/tmp/loc.txt` chmod600）后 ≈300KB/s，2 分钟拉完；SAS URL 直用 `curl -I` 会 400，需 `-r 0-0 -D -` 取 `Content-Range`。
