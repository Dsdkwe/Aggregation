# 5. 第一阶段可执行任务列表（Phase 1 Task Plan）

第一阶段目标：**项目调查、技术验证、架构设计**。严格遵守总纲：不在本阶段生成整套项目代码，不在未完成前置验证时跳入复杂功能开发。

状态符号：`[x]` 已完成且本机/文档验证；`[ ]` 尚未执行。工时采用规模标记（S ≤ 0.5 人日当量、M ≈ 1–2 人日当量、L ≈ 3–5 人日当量；AI 执行也需真机交互的环节受人工配合时间约束）。

---

## 5.1 本阶段已完成任务（截至 2026-12-26）

| ID | 任务 | 规模 | 具体产出物 | 验收证据 |
| --- | --- | --- | --- | --- |
| T-01 | 初始化目录结构、本地 Git 与 `AI_CONTEXT` 治理文件 | S | 全部指定目录；`PROJECT_MASTER_PROMPT.md`（原文逐字）、`PROJECT_KNOWLEDGE_BASE.md`、`DEVELOPMENT_RULES.md`、`CURRENT_PROGRESS.md`、`DECISIONS.md` | 目录树检查；主总纲与原始上传文件内容一致（UTF-8 纯文本 540 行） |
| T-02 | 调查 PojavLauncher、Amethyst-Android、FCL、ZL2 源码架构、进程模型与许可证 | M | `02_OPEN_SOURCE_SURVEY.md` §2.1–2.2.3；知识库 §3 | 固定 commit SHA；具体源码文件路径与行为引用；LICENSE 原文核对（含 ZL2 §7 与 Pojav LGPL 变化） |
| T-03 | 调查驱动加载（libadrenotools、FCL linkerhook）、Mesa Zink/Turnip/PanVK、VPL 与 AndroidLiquidGlass | M | `02_OPEN_SOURCE_SURVEY.md` §2.2.4–2.2.7；驱动设计文档 | `driver.h` 官方约束、FCL `hook.c` 源码、Mesa Zink 官方要求页、VPL README/安全模型核对 |
| T-04 | 调查 Android OpenJDK 构建链、ZGC 版本规则、16KB 页大小与 Mojang 最新运行时要求 | M | `docs/jvm/` 设计文档、知识库 §4–5 | FCL JRE 17/21/25 分支 `build_jdk.sh`/`set_devkit_path.sh`；JEP 439/474/490 规则；Mojang `version_manifest_v2.json` 实测 26.4.1 需 Java 25 |
| T-05 | 编写六项核心输出文档、十阶段路线图与各分领域设计文档 | M | `01`~`06` 六份文档、`PHASED_ROADMAP.md`、12 个 `docs/<domain>/` 专题文档（另有 `docs/requirements/README.md` 追溯表）、10 个模块 README | 文件齐全；需求 ID 可追溯到模块与文档；统一脚本含文档存在性检查 |
| T-06 | 安全区域圆角几何原型验证（F3 左上圆弧避让） | S | `tests/phase1/safe_area/SafeArea.java`、`SafeAreaTest.java` | `javac` 编译并运行参数化单测通过；结果写入 `PHASE1_VERIFICATION_REPORT.md` |
| T-07 | JVM GC 二进制能力探针原型验证 | S | `tests/phase1/jvm_probe/jvm_gc_probe.py`、`test_jvm_gc_probe.py` | 本机真实 JDK 20 验证 G1/Parallel/ZGC 通过且分代参数被拒；mock 假阳性/错误日志用例通过 |
| T-08 | 驱动 ELF ABI/16KB `PT_LOAD` 对齐/`DT_NEEDED` 检查原型，并实测真实 Turnip `.so` | M | `tests/phase1/elf_check/elf_inspector.py`、`test_elf_inspector.py` | 真实 FCL `libvulkan_freedreno.so` 检查报告（AArch64、4KB 对齐检出、厂商库依赖检出）；合成 16KB/坏 ABI 样例单测通过 |
| T-09 | 下载 Range 探测/断点续传/镜像哈希与“待修复 vs 阻断”状态机原型 | M | `tests/phase1/download/range_download.py`、`test_range_download.py` | 本地故障 HTTP 服务器测试（200 不支持 Range、断流恢复、Content-Range 错误、ETag 变化、SHA 损坏、非关键缺失与关键缺失、ZIP 路径穿越）全过 |
| T-10 | 插件 Manifest/Ed25519 签名/权限确认门控与回滚策略原型 | S | `tests/phase1/plugin/plugin_manifest.py`、`test_plugin_manifest.py` | OpenSSL 3 Ed25519 真签验通过；篡改字节、签名伪造、GitHub 来源绕过、未确认高危权限拒绝用例通过；汇总报告 JSON 生成 |

> 运行 T-06~T-10 的统一命令：`bash tests/run_phase1_tests.sh`（退出码 0 才视为通过）。
> 2026-12-26 本机实测：退出码 0；T-06 为 13 场景 / 58 断言，T-07～T-10 与 T-10P（社区插件预装与 Operit 脚本）分别为 12 / 12 / 10 / 11 / 9 个 Python `unittest` 用例（合计 **54** 个，0 跳过 0 失败），另有文档与 10 个 README 完整性门禁通过（共 7 组检查全 PASS）。完整记录见 `PHASE1_VERIFICATION_REPORT.md`。

---

## 5.2 第一阶段剩余任务（进入第二阶段前完成或明确签署豁免）

> 真机任务（T-12~T-17、T-DH）已明确测试设备池（见 `docs/performance/DEVICE_TEST_MATRIX.md`）：发起人本人持有 **D-A iQOO Z10 Turbo+（天玑 9400+/Immortalis-G925，安卓 16 已 Root）** 与 **D-B 联想小新 Pad Pro 13（骁龙 8s Gen 4，自报安卓 17 待探针实测）**，另有 **D-D 真我 Q3s（骁龙 778G，安卓 12 左上挖孔）**；朋友设备 **D-C1 一加 Ace 6** 与 **D-C2 荣耀 WIN RT**（均骁龙 8 Elite，安卓 16）通过**非 Root 测试 APK + 一键回传报告 zip** 参与测试。在真机跑通前，AI 编写的最小测试 APK 与脚本不标记为“测试已通过”。
>
> 已锁定平台基线（2026-12-26）：**`minSdk = 30`（Android 11+）、仅 `arm64-v8a`、项目 GPL-3.0-only**（ADR-0012）。

### T-11：搭建现代构建工具链与 CI 基线（M）

- 依赖：**发起人没有电脑**，因此 Android SDK/NDK/Flutter 工具链安装在**云端沙箱或 GitHub Actions CI**，不在发起人设备上搭建；真机侧由 iQOO 上的 Operit 负责下载测试 APK、执行 Android 原生 Shell 脚本与回收报告 zip。升级环境内过旧的 Flutter 3.0.0。
- 具体动作：
  1. 安装 **JDK 17 或 JDK 21**（按目标 AGP 版本官方兼容矩阵选择），固定 `settings.gradle`/`libs.versions.toml`（不盲目混用本机 Gradle 9.8.2 与未知 AGP）；`minSdk = 30`、`abiFilters = ["arm64-v8a"]`。
  1b. **真机验证 Android 10+（API 29+）对应用可写 `data/` 目录执行二进制（`execve`）的限制**：对比独立 `java` 可执行文件 vs 将启动器二进制打包进 `lib/<abi>/lib*.so` 原生库路径执行 vs `JLI_Launch` 进程内启动，记录目标系统上哪种方式合法可用（决定 T-13 GC 探针与 `:tooljvm` 形态）。
  2. 安装 Android SDK Platform（API 35/36 或当前稳定目标版本）、Build-Tools 35+、**NDK r28+**（保证 16KB 默认对齐）与 CMake。
  3. 升级 **Flutter stable 当前稳定版**，运行 `flutter doctor -v` 并保存输出。
  4. 建立最小 GitHub Actions / 本地 CI 脚本：纯 JVM 单测、C/C++ 编译（含 `-Wall -Werror`）、16KB ELF 对齐检查脚本、许可证文件扫描、秘密信息扫描（防把 Token/签名私钥提交进仓库）。
- 交付物：版本锁定清单、`docs/DEVELOPMENT_SETUP.md`、CI 配置。
- 验收标准：干净环境一条命令跑通 Hello 级原生 `.so` 编译并通过 `llvm-objdump`/`readelf` 16KB `LOAD` 对齐检查；`flutter analyze` 与 `flutter test` 通过。

### T-12：独立 `:game` 进程生命周期与模式 A/B 最小真机 Spike（M，不依赖完整 Minecraft）

- 前置：T-11。
- 设计：**先不接 JRE 和 Minecraft**——在 `:game` 写一个每秒渲染计时帧的原生测试 Surface（或简单 OpenGL clear/帧计数），带前台服务 `GameSessionService`（`START_NOT_STICKY`、`specialUse`）与本地 Binder 状态服务；主 UI 放一个空壳页和“模式 A 释放 UI”“模式 B 后台保留”“模拟强杀主进程”按钮。
- 测试用例与验收标准：
  1. **模式 A**：确认测试 Surface 正常出帧后销毁主 UI Activity（`finishAndRemoveTask`）→ 持续 10 分钟测试 Surface 仍出帧、悬浮控制层仍响应、前台通知仍在；从最近任务/桌面重新打开启动器，5 秒内重连并显示原 `:game` PID 与持续帧计数。
  2. **模式 A + 主进程被回收**：用 ADB `am kill <pkg>`（只杀缓存/后台主进程，或用 `kill -9 <mainPid>` 单独杀主进程 PID）→ `:game` 游戏进程 PID 不变、渲染不中断；再开 UI 能重新绑定。
  3. **模式 B**：主 UI 切后台 10 分钟后再回前台，可查看状态且监控数据连续；若主进程被系统回收，`:game` 依旧存活。
  4. **异常终止恢复**：`kill -9 <gamePid>` 模拟 native 崩溃/强杀 → 重开启动器显示“会话异常终止（信号 9）”，**不会**出现显示“运行中”的僵尸状态，也**不会**未经确认自动重开。
  5. **IPC 幂等**：连续双击/网络重试发送相同 `launchId` 的启动命令，只创建一个会话。
- 记录：`dumpsys activity services`、PID 列表、帧计数日志写入 `docs/runtime/SPIKE_PROCESS_LIFECYCLE_REPORT.md`。

### T-13：JRE 21 / JRE 25 在 Bionic 与 ZGC 能力真机 Spike（L）

- 前置：T-11、T-12 的进程基础设施（至少 `:tooljvm` / `:probe` 执行能力）。
- 测试样本：FCL `Android-OpenJDK-Build` 对应稳定 tag/CI 构建的 JRE 21 与 JRE 25（记录精确构建 URL、日期、SHA-256），以及本项目按固定 NDK 编译的测试 JRE（如资源允许）。
- 步骤：
  1. 验证 JRE 包解压、`release` 文件解析、`libjli.so`/`libjvm.so` ELF `DT_NEEDED` 闭包与 `dlopen` 依赖（包括 `libfreetype`、`libawt_headless` 等）；
  2. 通过 `JLI_Launch` 运行 Java 冒烟程序（打印 `java.home`、可用处理器数、默认页大小 `os.page.size` / `sun.misc` 或 JVM 属性、直接内存分配、多线程压力、简单 HTTPS 到 Mojang）；
  3. 运行本阶段已写好的 **GC 探针逻辑**（G1、Parallel、ZGC、按版本的 ZGC 候选参数），收集 `-Xlog:gc` 与退出码；
  4. 对探针通过的收集器做 10 分钟受控分配压测（模拟堆活对象集 + 固定分配速率），记录 GC pause、GC 频率、进程 RSS/PSS 增长和系统可用内存；
  5. 在 **16KB 页大小设备**（若有）用 `getconf PAGE_SIZE` 确认环境并重复测试。
- 通过/否决标准（决定默认配置，不是只记录日志）：
  - 运行时基础门槛：冒烟程序 20/20 成功退出，JRE 21 和 25 缺哪一个都不能谎称覆盖对应 MC 版本；
  - ZGC 可用门槛：探针退出码 0 + GC 日志确认 ZGC + 10 分钟压测无 native crash、无 OOM/LMK、相对 G1 的 P99 帧/停顿指标无严重恶化。任何一项失败则默认推荐 G1，并在 UI 标注该 JRE 的 ZGC 状态为“不支持或未通过稳定性验证”。
- 产出：`docs/jvm/SPIKE_JVM_ZGC_REPORT.md`（含原始 GC 日志归档路径与哈希）。

### T-14：Vulkan 能力探针与自定义驱动加载（Turnip/系统驱动）真机 Spike（L）

- 前置：T-11；设备指定：**D-B 联想 Pad Pro 13（Adreno 825）为 Turnip 自定义驱动主测机**；**D-A iQOO Z10 Turbo+（Immortalis-G925）跑系统 Vulkan 驱动对照与 Mali 边界（禁用 Turnip/AdrenoTools）**；D-C1/D-C2（Adreno 830）做新旗舰对照；D-D（Adreno 642L）实测 Turnip 支持度（不预设可用）。
- 实现范围（测试专用最小代码）：原生 `:probe`（**普通 App UID，非 `isolatedProcess`**）测试程序，分别测试：
  1. **系统驱动基线**：`vkCreateInstance` → `vkEnumeratePhysicalDevices` → 记录 `VkPhysicalDeviceProperties`（`apiVersion/vendorID/deviceID/driverVersion/deviceName`）→ `vkGetPhysicalDeviceFeatures2`（含核心 feature 链）与 `vkEnumerateDeviceExtensionProperties` → 枚举 `VK_KHR_surface` / `VK_KHR_android_surface` 与各 queue family `vkGetPhysicalDeviceSurfaceSupportKHR` → 在测试 Activity 的真实 `Surface` 上创建 `VkSurfaceKHR` 并检查 surface formats / present modes / `vkGetPhysicalDeviceSurfaceSupportKHR` 支持情况。
  2. **自定义 Turnip 对照**：分别测试“系统应用打包策略”（`extractNativeLibs=true` 与 `false`）+ FCL 式 namespace hook 或 libadrenotools，加载：a) FCL 预置的 4KB `libvulkan_freedreno.so`（作为对齐对照样本）；b) 用 **NDK r28+** 重新构建的 **16KB 对齐 Turnip**（`build_turnip` 明确 `-Dfreedreno-kmds=kgsl`）。记录 `DT_NEEDED` 在目标 namespace 是否全部解析成功。
  3. **验证实际生效而非只看句柄**：检查 `fcl_linkerhook_driver_state()`（或对应 hook 状态）+ 物理设备 `deviceName/vendorID/driverUUID` 与系统驱动对比不同；失败（崩溃/超时/黑屏/枚举 0 设备）只让 `:probe` 退出非零码，主进程正常弹出失败原因并自动切回系统驱动配置。
- 通过标准：
  - 输出完整扩展/Feature/Surface 差异 JSON 报告；
  - 对每种驱动组合给出明确的 `SUPPORTED / FAILED_ELF_ALIGNMENT / FAILED_NAMESPACE_DEPENDENCY / FAILED_DL_OPEN / FAILED_INSTANCE / CRASHED` 结论；
  - 明确选定主线 hook 方案（FCL 派生 vs libadrenotools）及 `extractNativeLibs` 最终打包决策，关闭风险 **R-07**；
  - 若测试 PanVK（可选，Mali 真机）：记录内核 `mali_kbase` 版本、Mesa 构建版本与结果，单独写“非通用”结论。
- 产出：`docs/drivers/SPIKE_DRIVER_VULKAN_REPORT.md`。

### T-15：游戏画面安全区域实时显示与输入映射真机 Spike（M）

- 前置：T-11；设备指定：**D-A**（AMOLED 圆角）、**D-D 真我 Q3s**（**左上挖孔屏**，四方向横竖屏旋转检验左上 F3 避开挖孔矩形）、**D-B**（13 寸平板大屏圆角/任务栏场景），辅以 D-C2（中置挖孔 185Hz）。
- 实现范围：测试 Activity 用与最终游戏一致的 Surface 容器（同时对比 `TextureView` 与 `SurfaceView`）绘制类 F3 左上角多行测试文字与彩色锚点框（左上一块 220×300dp 模拟调试文本区），四周显示可见角标，内嵌一个小网格可点击目标；应用 `SafeAreaCalculator` 计算出的内缩矩形，并实现触控逆变换。
- 必做验证（严格遵循总纲，**不以 F2 截图代替实时检查**）：
  1. 横屏与竖屏、挖孔在左与挖孔在上、系统状态栏沉浸与非沉浸切换下，检查 `WindowInsets.getRoundedCorner`（API 31+）返回的圆心/半径与真实屏幕物理圆角是否一致；
  2. **实时目视检查 + 屏幕外拍**：在圆角遮挡最严重的设备上用另一台设备拍照或人工逐项确认左上 6 行测试文字全部完整可读、无被圆角圆弧裁掉笔画的情况；
  3. `PixelCopy` 检查游戏渲染 Surface 内左上 F3 锚点坐标是否落在期望的安全矩形内（证明 F3 在游戏 framebuffer 内部确实偏移了，而不仅是外面套了个框）；
  4. 关闭边距保护、开启标准保护、开启用户附加边距三种状态对比可视面积与 F3 位置；
  5. 触控网格测试：点击测试 Surface 四角与中心目标，检查输入换算后坐标误差（要求 ≤2 物理像素，或换算到逻辑像素后误差可解释且无累积偏差）；
  6. 若测试机可跑简易 MC 测试实例，开启真实游戏 **F3** 截图并外拍确认（与 F2 游戏内截图同时保存对比，验证“F2 正常 ≠ 实时显示不被遮挡”）。
- 产出：`docs/graphics/SPIKE_SAFE_AREA_REPORT.md`（含边距 px/dp 参数、圆角半径来源、截图/外拍证据文件名清单）。

### T-16：下载源 Range 能力与镜像可靠性真机/网络基准（S）

- 前置：无（网络可达即可，部分可在本机先跑）。
- 动作：
  1. 用本阶段验证过的 Range 逻辑测试 Mojang 官方 `piston-meta` / `piston-data` / `libraries.minecraft.net` / `resources.download.minecraft.net` 的 Range、206、ETag/Last-Modified、TLS 表现；
  2. 测试选定的国内社区镜像（如 BMCLAPI 等公开接口，遵守其服务条款）与 GitHub Release 直连及候选加速镜像的连通成功率、峰值速度、限速阈值与响应头行为（不记录或绕过付费/防盗链限制）；
  3. 模拟弱网（`tc netem` 或网络代理限速/丢包）验证动态线程收敛（不越加线程越慢）与断点恢复正确性。
- 验收标准：输出源优先级默认推荐表（官方/镜像角色、哪些源只用于库与资产、哈希来源规则），弱网下恢复后最终 SHA-256 100% 与源哈希一致。
- 产出：`docs/runtime/DOWNLOAD_SOURCES_BENCHMARK.md`。

### T-17：ModLoader 无界面安装器进程隔离 Spike（M，与 T-13 复用 JRE 环境）

- 前置：T-13 跑通至少 JRE 17/21。
- 动作：在 `:tooljvm` 中调用 Forge（如 1.20.1）与 Fabric（如 1.21.1）官方安装器的无界面参数安装到独立测试实例目录，验证：
  - `--add-opens`、安装器自身 main class 与 libraries 解析；
  - 安装器进程运行期间**另一台测试实例的模拟 `:game` 进程不被杀死**（反向验证我们不采用 ZL2 全局强杀互斥模型）；
  - 故意在 Forge 安装任务运行期间对**同一实例目录**发起第二个安装/启动，验证实例文件锁正确阻塞并给出可读提示；
  - 断网/下载中断后重试，产物哈希与 classpath 完整，非关键可选项与关键 loader 文件区分正确。
- 产出：`docs/runtime/SPIKE_MODLOADER_INSTALLER_REPORT.md`。

### T-18：首批 UI 草图输入与设计 Token 定稿（S–M）

- 前置：发起人提供 UI 草图（照片/手绘扫描/Figma 导出/文字描述均可）或确认采用推荐默认页面集。
- 动作：把草图转成页面地图、组件清单、状态流与 Design Tokens（颜色、字号阶梯、8dp 基础间距、圆角、动效曲线与时长），明确每个页面对应调用的 `ControlApi` 接口与空态/错误态/加载态/“待修复”状态展示。液态玻璃只预留主题接口，不在第一版 UI 实现复杂折射。
- 验收标准：发起人确认基础页面结构与导航流；Token 表写入 `docs/ui/DESIGN_TOKENS.md`（新建 `docs/ui` 目录）。

### T-19：预编译依赖源码与许可证闭环（S）

- 前置：无，可与 T-11 并行。
- 动作：
  1. 定位并核对 `kopper-zink-release.aar` 的开源仓库、精确版本、许可证与构建脚本（目前 FCL/ZL2 内为预编译 AAR）；
  2. 核对 `NativeLibPlugin`、`FCLRendererPlugin`、`LWJGL-Pojav`/`LWJGL-Boat`/`ZL2 LWJGL patches` 的具体许可证与可独立使用边界；
  3. 补充调研活跃社区分支 `MojoLauncher`（如 `MojoLauncher/android-openjdk-build-17-25`）和 Amethyst 最新组件打包方式，确认是否有比 FCL 分支更新的 JRE 构建改进；
  4. 填写 `docs/security/THIRD_PARTY_LICENSE_POLICY.md` 的初始登记表与 `THIRD_PARTY_NOTICES` 模板。
- 验收标准：每个计划引入的 AAR/JAR/native 二进制都能回答“源码在哪、哪个 commit、什么许可证、我们怎么合规链接”。任何回答不了的开源二进制不得进入正式打包配置（测试对照样本除外，且不分发）。

### T-20：第一阶段退出门禁评审与第二阶段启动包（S）

- 前置：`06_KEY_DECISIONS_FOR_OWNER.md` 决策**已于 2026-12-26 完成确认**；T-12~T-17 完成（或由发起人书面确认哪些延后到第二阶段前两周内并行完成及理由）。T-21（DH 原生兼容）为 DH 功能对外宣称前的独立门禁，若第一阶段时间有限可与第二阶段首月并行，但未过门禁不得在 UI 宣称“DH 免补库已支持”。
- 评审清单：
  - 六项核心输出文档与所有架构 ADR 状态更新（把已确认的 Proposed-Owner 改为 Accepted 或新决策替代）；
  - 三条高风险假设 H1/H2/H3 有明确真机数据结论或明确的备选路线触发条件；
  - 第二阶段精确 Backlog（每个任务 ≤3 人日粒度、关联需求 ID、测试验收）与首个可玩 MVP 里程碑定义。
- 交付物：更新后的 `AI_CONTEXT/CURRENT_PROGRESS.md`（阶段切换记录）与 `docs/architecture/PHASE2_BACKLOG.md`。

### T-21：内置预装社区 DH 原生兼容插件与 DH 免手动补库真机 Spike（M–L）

- 前置：T-11（最小验证/测试实例运行环境）、T-13（JRE 17/21/25 运行环境）；平台基线 `minSdk = 30` / `arm64-v8a`；**不要求电脑、不要求 Root**。
- 设计依据：`docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`、ADR-0015（社区插件内置预装优先，`REQ-DH-01`～`06`）。
- 已完成的本机准备（2026-12-26）：
  - 锁定社区插件 `ZalithLauncher/NativeLibPlugin` 分支 `plugin/zstd-jni-dhcompat`、commit `0a3af836ef704f0e2275d0b1c167375dcd178e6a`（作者 movte，GitHub commit 签名验证有效）；AAR SHA-256 `b08dab9d...`、arm64 `.so` SHA-256 `142005e9...`（16KB 对齐、双 JNI 前缀、无 `libpthread.so.0`）。
  - 实现 `plugin-manager/builtin-plugins/dh-zstd-dhcompat.lock.json` 与 `tools/native-compat/prepare_preinstalled_bundle.py`（内置原生包模式 `INTERNAL_NATIVE_BUNDLE`，原子切换与失败保留旧版本），固定 commit URL 本机实测 HTTPS 下载哈希匹配；相关单元测试已纳入统一脚本。
- 剩余真机动作：
  1. 在启动器/测试宿主中接入 `prepare_bundle` 等价原生实现，把 AAR 内 arm64 `.so` 与 BSD-2 许可证解压到应用私有 `files/native-plugins/...`，自动注入 `-DZstdNativePath` 与 `java.library.path`（禁止 `-Dos.name` 全局覆盖）。
  2. 按 DH JAR 内是否存在 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so` 区分新版/旧版 DH；编写 `NativeCompatVerifier`（ELF 检查 + 隔离进程 zstd 往返 + JDBC 临时库读写）。旧版 DH 若内嵌 SQLite 无 Linux-Android 原生库，走自研兜底包或明确“不兼容此旧版 DH”的可读提示，不假装预装 zstd 就治好所有版本。
  3. 跑真机门禁 **T-DH-01～T-DH-05**：D-A（iQOO KSU + Operit）与 D-B（联想无 Root）本机完成，零手动复制库、零手动加 JVM 参数进入世界并二次读取 LOD 缓存；多渲染后端外拍核对画面并给出手机 LOD 省电预设建议。
- 通过标准：
  - 全新实例只装受支持 DH，用户零手动补库即可进世界并完成二次缓存读取；
  - 故意放入桌面 glibc `libzstd-jni` 或篡改预装 `.so` 时，加载前哈希/ELF 检查或启动自检拦截并回滚/提示，不发生无限重启循环；
  - 渲染矩阵按后端如实标记 `PASS` / `PASS_WITH_KNOWN_ISSUE` / `FAIL_RENDER`。
- 产出：`docs/jvm/SPIKE_DH_NATIVE_COMPAT_REPORT.md`、正式内置预装模块代码与许可证目录。

---

## 5.3 任务依赖顺序图（文字版）

```text
T-01~T-10（本次已完成） + 发起人 8 项决策已确认（2026-12-26）
        │
        ▼
T-11 工具链/CI（minSdk=30, arm64-v8a, exec 限制验证）
        ├─► T-12 进程生命周期 Spike（D-A/D-B/D-C1/D-C2 跨 ROM）─┐
        ├─► T-13 JRE/GC/ZGC Spike（D-A/D-B/D-D）──────────────┼─► T-17 安装器进程隔离 Spike ─┐
        │       └─► T-21 mc-native-compat 构建 + T-DH 真机门禁（D-B/D-A 主力，支持延后至 Phase 2 首月）│
        ├─► T-14 驱动/Vulkan Spike（D-B Turnip 主测，D-A Mali 边界）                              │
        ├─► T-15 圆角/左上挖孔安全区 Spike（D-A/D-D/D-B）───────┤                              ▼
        └─► T-16 下载源基准 ───────────────────────────────────┴─► T-18 UI Token 定稿 ──► T-20 阶段门禁评审
T-19 第三方源码/许可证闭环（可与 T-11 并行；Phase 2 引入二进制及 mc-native-compat 分发前必须完成）─► T-20
```

## 5.4 真机测试报告统一模板

每份 `SPIKE_*_REPORT.md` 必须包含：

1. 测试日期、执行人/AI、设备型号、SoC、`Build.FINGERPRINT`、Android SDK/API、安全补丁级别；
2. `adb shell getconf PAGE_SIZE`（页大小 4096 或 16384）、内存容量、当前电池优化模式；
3. 被测构建 commit/SHA-256、外部组件（JRE、Turnip、MC、Loader）精确版本与下载来源；
4. 步骤与预期值、实际原始日志/截图文件路径、每个用例 PASS/FAIL；
5. 结论标签（`[已验证-真机]` 仅在对应真机执行后打）与对架构决策的影响（是否需要新增 ADR）。
