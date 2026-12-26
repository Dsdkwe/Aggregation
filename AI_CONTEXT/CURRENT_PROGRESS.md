# 当前开发进度（CURRENT_PROGRESS）

最后更新：2026-12-26 第三轮（D-UI-01 已裁决 = **Flutter**，见 ADR-0020 Proposed；Flutter Liquid Glass 原型 `launcher-ui/prototype/` 与云端 CI 已本地提交，**尚未推送、CI 未运行**）

## 当前阶段与门禁

- 当前：**第一阶段 —— 项目调查、技术验证、架构设计**（总纲十阶段中的第 1 阶段）收尾与真机验证准备。
- 第一阶段完成条件：六项核心输出文档齐全（已完成）；模块职责与接口契约明确（已完成）；发起人确认关键决策（**已于 2026-12-26 回复 1～8 全部确认，见下节**）；核心风险有缓解/验证计划（已完成）；本阶段验证原型有自动化测试通过报告（已完成，`bash tests/run_phase1_tests.sh` 退出码 0）；真机验证项已形成可执行实验方案（已完成方案，**真机实验本身尚未执行，不标已完成**）。
- 本阶段**不**要求：生成完整 Android 正式业务代码、完整整合包安装器、正式驱动注入代码或真实超分算法；下一阶段真机验证只准备**最小测试 APK / Spike 工程**与构建脚本。

## 发起人已锁定的决定（2026-12-26）

- **GPL-3.0-only 全开源**；**`minSdk = 30`（Android 11+）**、仅 **`arm64-v8a`**。
- 安全区默认：自动圆角/挖孔 + F3 硬保护底线 + **纯黑黑边**；登录：**Microsoft OAuth + 离线账户**；插件安全：**执行代码/native 必签名+权限确认，封禁永不放行**。
- MVP 边界：发起人表示不清楚原术语，已给出大白话说明并按推荐默认执行（先把装游戏/Mod、DH 免手动补库、登录进世界、F3 保护、模式 A/B 稳定运行做好；超分/Root 调频/美化市场/Agent 延后）。
- 新增硬需求：**DH（Distant Horizons，地平线 LOD Mod）开箱即玩、无需手动补全库**（`REQ-DH-01`～`06`，设计文档 `docs/jvm/MOD_NATIVE_AND_DH_COMPATIBILITY.md`）。
- 真机设备池已确认（见 `docs/performance/DEVICE_TEST_MATRIX.md`）：iQOO Z10 Turbo+（天玑 9400+ / Immortalis-G925，安卓 16，**KernelSU Root + Operit 已安装**）、联想小新 Pad Pro 13（骁龙 8s Gen 4，**确认无 Root**，自报安卓 17 待实测）、一加 Ace 6 与荣耀 WIN RT（朋友设备，骁龙 8 Elite / Adreno 830，安卓 16，非 Root 本机自测导出 zip 分享）、真我 Q3s（实为骁龙 778G / Adreno 642L，安卓 12，左上挖孔）。
- **无电脑 + DH 预装社区插件确认（2026-12-26 二次答复，ADR-0015）**：发起人没有电脑；测试全部改由手机本机（Operit + Android 原生 Shell + 测试 APK 导出分享）和云端 CI 完成，API 30 底线走云端模拟器；DH 改为**内置预装社区 `zstd-jni-dhcompat` 插件原生负载**（`INTERNAL_NATIVE_BUNDLE`，锁定 commit `0a3af836...`，不安装共享密码外部 APK、不需 Root），自研重编译降为兜底；已交付完整工程 zip 下载。

## 已完成事项 `[已验证-本机]`（文档/源码核查）

- [x] 创建用户指定的目录树（`AI_CONTEXT/`、`docs/` 9 个指定子目录、`launcher-ui` 到 `agent-api` 10 个模块目录、`tests/`），并初始化本地 Git 仓库。
- [x] 下载并识别发起人提供的 `总纲.json`：实际为纯文本完整总纲（540 行），逐字保存于 `AI_CONTEXT/PROJECT_MASTER_PROMPT.md`。
- [x] 源码级调研并记录 commit 与许可证：Amethyst-Android、PojavLauncher、FCL、ZL2、libadrenotools、MobileGlues、AndroidLiquidGlass、VerifiedPluginLoad、FCL Android-OpenJDK-Build（含 17/21/25 分支脚本）。
- [x] 官方事实核查：Mojang 最新版本清单（26.4.1 需 Java 25、LWJGL 3.4.3-mojang-2.15.0）、Minecraft 26.2 官方实验性 Vulkan 说明、Mesa Zink 官方依赖文档、OpenJDK ZGC 官方版本说明、Android 16KB 页大小官方要求。
- [x] 本机环境核查：JDK 20、Gradle 9.8.2、Flutter 3.0.0、CMake/Ninja/Clang、OpenSSL 3.0.13；确认无 Android SDK / adb / NDK。
- [x] 本机实测 JDK 20 的 G1、Parallel、ZGC 参数日志与 `ZGenerational` 拒绝行为；本机静态解析 FCL 预置 Turnip 二进制确认其为 4KB `PT_LOAD` 对齐且依赖 `libcutils/libhardware` 等库。
- [x] 产出 `AI_CONTEXT` 全部 5 个文件、六项核心输出文档、十阶段路线图、分领域架构文档与各模块职责 README。
- [x] 在 `tests/phase1/` 实现并运行 6 组验证原型（安全区域几何、JVM GC 探针、ELF/16KB/依赖检查、Range 续传与待修复判定、插件 Manifest/Ed25519/权限门控、社区插件预装包与 Operit 脚本）`[已验证-本机]`：`bash tests/run_phase1_tests.sh` 退出码 **0**，Java **13 场景 / 58 断言**通过，Python `unittest` **54 个用例**通过（0 失败、0 错误、0 跳过），文档/README 完整性门禁通过。
- [x] 新增无电脑工具：`tools/operit/android_device_probe.sh`（POSIX sh，默认不调用 `su`、显式 `--probe-root` 才触发 Root 探测、输出 JSON）、`tools/native-compat/prepare_preinstalled_bundle.py` 与社区 dhcompat 锁定清单（固定 commit URL HTTPS 下载实测哈希匹配）。

## 未验证 / 未实现清单（严禁当作已完成）

| 项目 | 当前状态 | 阻塞条件 / 下一步验证 |
| --- | --- | --- |
| Android APK 构建 | 未开始 | 本机无 Android SDK、无 Gradle Android 项目；需先准备 SDK Platform/Build-Tools/NDK r28 |
| Flutter 原型编译 / 分析 / 测试 | **代码与 CI 已写，一次都没跑过** | 当前操作环境（Android + proot Ubuntu）**无 Flutter/Dart 工具链**；唯一验证通道 `.github/workflows/flutter-prototype-ci.yml` 因 PAT 无 Contents 写权限**未能推送、从未触发** |
| `:game` 独立进程 + 模式 A 释放 UI | `[待验证-真机]` | 需 Android 设备验证 Activity 销毁后游戏帧继续、悬浮窗继续、重开 UI 重连会话 |
| HotSpot JRE 25 在 Bionic 上的 ZGC | `[待验证-真机]` | 需要在 aarch64 Android 真机/16KB 模拟器上对本项目分发的 JRE 25 跑 `tests/phase1/jvm_probe` 相同逻辑的 native 探针，并做长时分配压测 |
| Turnip 自定义驱动实际加载 | `[待验证-真机]` | 静态 ELF 检查已过（且发现 4KB 对齐问题），但未在任何 Android 设备执行 `vkCreateInstance` 或 `vkCreateAndroidSurfaceKHR` |
| PanVK 在 Mali/Immortalis 上的加载 | 未验证、不承诺通用 | D-A（Immortalis-G925）上须先核对 `mali_kbase` 内核版本与 PanVK 支持列表，逐一真机验证；系统驱动优先 |
| DH 免手动补库与画面渲染 | 已完成根因/二进制证据分析与方案设计；**真机未验证** | 需准备 `mc-native-compat` 一方 NDK 交叉编译流水线（zstd 双符号 + SQLite `dh_1sqlite`），在 D-B / D-A 真机跑 T-DH-01～05 |
| 圆角屏实时 F3 无遮挡 | 几何 PoC 已过，真机未验证 | 需不同圆角半径手机横/竖屏实拍 + PixelCopy 对照，F2 截图不能作为唯一证据 |
| 超分 A/B 模式与帧生成 | 未实现（仅架构与接口契约） | 按计划第七阶段推进，先做分辨率缩放与空间超分 |
| 超频/调频、ADB/Root 授权链路 | 未实现 | 需真机与 Root/ADB 测试环境，且只验证安全回滚与温控保留 |

## 第二轮实地调研：Mali / PanVK 驱动生态（2026-12-26）

取证方式：已认证 GitHub REST API 逐仓库取 `repo` / `commits?per_page=1` / `contents` 六个许可证候选路径 / `releases` 资产，README 落盘 `/root/survey/`；本机部分用 KSU root shell 直读属性与 sysfs。固定 commit 与对照表见 `docs/architecture/02_OPEN_SOURCE_SURVEY.md` §2.5 上游基线清单。

`[已验证-上游源码]` 结论：
1. `PojavLauncherTeam/PojavLauncher` 经 API 直读确认 `archived=true`、默认分支 `v3_openjdk`，description 写明继任者为 `AngelAuraMC/Amethyst-Android`。原“社区事实”升级为 API 证据。
2. 许可证按内容而非 API SPDX 字段判定：`JimVulkan/mali-panvk` MIT（另有 AOSP 头与 `LICENSES/`）——**唯一源码可审计的一支**；`zenithblue-oss/panvk-kbase-android` 无单一 SPDX（`NOTICE.md` 明写不是单一 MIT，`LICENSES/` 含 Apache-2.0 / GPL-2.0 / Linux-syscall-note / MIT / bcn_layer-MIT，Arm `mali_kbase` UAPI 头为 GPL-2.0 WITH Linux-syscall-note）；`faux123/panvk-faux123-driver-rp4pro` 实测 `LICENSE` 为 MIT 文本（API SPDX 报 NOASSERTION 属识别失败）；`MrClone22/PanVK-Mali` 五个许可证候选路径全 404 且 README 自述“源码与补丁尚未发布” → **禁入发行链路**，仅可作本机实验对照；`K11MCH1/AdrenoToolsDrivers` 无 LICENSE 且打包高通提取驱动 → **禁止再分发**。
3. 作者侧风险自述：`zenithblue` 记录 kbase uAPI < 1.34 时 v11–v13 在内存吃满场景可致 GPU hang（本机 G925 落在 v13），规避开关 `PANVK_KBASE_TILER_IR=0`（重几何会变慢）；`JimVulkan` 支持表含 Immortalis-G925，作者在 Galaxy Tab S11（G925 + 天玑 9400+）实测 —— **同 GPU 同 SoC 族不等于本机结论**；其 sparse resources 未实现（D3D12 止步 feature level 11_0/11_1），构建需 NDK ≥ r29。

`[已验证-本机]`（iQOO V2507A）：`ro.hardware.vulkan=mali`、`ro.board.platform=mt6991`、`/sys/class/misc/mali0/device/gpuinfo` = `Mali-G925-Immortalis 12 cores r0p1 0x0D080300`、加载模块 `mali_kbase_mt6991_r49`（含 `mali_mgm_`/`mali_prot_alloc_`）、`/dev/dri` 不存在、`/sys/module/mali_kbase/version` 为空、dmesg 无 DDK/uAPI 版本行、`strings /vendor/lib64/libmali.so` 未取到 uAPI 信息。

`[待验证-真机]`（未完成，严禁当作已完成）：
- 本机 **kbase uAPI（UK）版本**：**已双路验证** `[已验证-本机]` —— sysfs `/sys/module/mali_kbase_mt6991_r49/version` = `r49p1-03bet0 (UK version 1.30)`；native 探针 `KBASE_IOCTL_VERSION_CHECK`（CSF 变体 nr 52）内核回写 `major=1 minor=30`，两路一致。**1.30 < 1.34 阈值**，本机 G925 = panvk v13，落在 zenithblue 记录的 GPU hang 风险带。探针源码已入仓库 `tools/kbase-probe/`，**非 root（`su 2000`）同样可跑**（`/dev/mali0` 为 0666）。
- 本机已存在 11 个第三方 `com.mio.plugin.renderer.*` 驱动插件 APK（含 G925 专用 PanVK：`PanVK-kbase beta.13-d4 / Mesa 26.3.0-devel`），包内只有 `assets/*.json`（ICD 清单）+ 一个 `.so`，无 LICENSE 文件 → 仅可作**实验对照与包形态参考**，不得分发。其中带 `PANVK_KBASE_TILER_IR` 缓解开关的只有 `zenithblue.panvk` 一个。
- `[已验证-本机]` zenithblue `panvk-kbase-v27.0.0`（Mesa 27.0.0-devel git-521d5e60aa，`libvulkan_panfrost.so` SHA-256 `96529f74…f63388`）**直载 smoke test 通过**：不经 Vulkan loader / AdrenoTools，`dlopen` 后 instance 1.4.370、设备 `Mali-G925-Immortalis MC12`（`vendorId=0x13b5`、`deviceId=0xd8300015`、`driverVersion=0x06863063`）、单 heap 8511 MB、`vkCreateDevice`/`vkCreateBuffer`/`vkAllocateMemory`/`vkBindBufferMemory` 全 `rc=0`；非 root 一致；`PANVK_KBASE_TILER_IR=0` 亦全 `rc=0`。仍未验：loader/AdrenoTools 包装路径、`vkCreateAndroidSurfaceKHR` 真窗口出图、长时高负载 GPU hang。
- **云端 CI 基线（T-11 第一段）**：新增 `.github/workflows/phase1-ci.yml`（push main / PR / 手动触发，ubuntu-latest + Temurin JDK 17，跑 `tests/run_phase1_tests.sh` 并以 `if: always()` 上传 `tests/phase1/reports/` artifact）；首次运行在提交 `a86a03f` 上 `completed / success`（run 51935643747）。本地同参数回归：`{"javaTestCases": 13, "javaAssertions": 58, "pythonTestsRun": 54, "allSuitesPassed": true, "suiteCount": 7}`，退出码 0。注：本工作流**不**做 Android APK 构建，T-11 的 SDK/NDK 缓存策略与 AVD 底线测试仍未完成；云端无本机样本（`TURNIP_SO` / `DH_COMPAT_AAR`），相关套件按设计记 skipped 而不是失败。
- PanVK 在 iQOO V2507A 上经 AdrenoTools/自定义驱动路径能否加载；PanProbe 49/49 能否在本机复现；Vulkan/GLCapabilities 真实初始化结果。
- FCL / ZL2 内 `kopper-zink-release.aar` 的精确源码 commit（T-19 门禁）。

策略（已写入 ADR-0016）：系统 Mali 驱动保持默认与**硬回退**；PanVK 自定义驱动一律走实验白名单；uAPI 已取得（1.30，落在 < 1.34 风险带），但 loader/窗口/长时压测仍未验，白名单之外的任何真机承诺继续禁止。

## 第一阶段验证命令与结果

```bash
cd /storage/emulated/0/MinecraftLauncher
bash tests/run_phase1_tests.sh
```

2026-12-26 本机实测结果：退出码 **0**，7 组检查全部 PASS（6 组测试套件 + 文档门禁）；安全区 13 场景 / 58 断言；GC 探针 12 用例；ELF 12 用例（含真实 Turnip 库）；下载 10 用例；插件 Ed25519/权限 11 用例；预装与 Operit 脚本 **9 用例**（合计 Python **54** 用例）。脚本在临时目录编译 Java、禁用 Python 字节码缓存，不会向仓库写入 `.class`/`__pycache__`。若在手机上运行且未提供外部 `TURNIP_SO` / `DH_COMPAT_AAR` 样本，对应外部样本测试会如实记为 `skipped` 而非失败或假装测过。

详细执行时间、用例数量与结果记录于 `docs/architecture/PHASE1_VERIFICATION_REPORT.md` 与 `tests/phase1/reports/phase1_test_report.json`（每次运行脚本自动刷新 JSON 与 Markdown 报告；可通过环境变量 `TURNIP_SO` 与 `PROBE_JAVA_BIN` 传入真机路径或外部二进制，报告记录对应输入路径与 SHA-256）。

## UI 技术基底裁决与「骨架」落地（2026-12-26，ADR-0017）`[已验证-上游源码]`
- **裁决**：发起人指示「ui 直接看 ZL2 的 github 链接，基本上在它上面做小修改就行」→ UI 基座改为 **fork `ZalithLauncher/ZalithLauncher2`**。附录 `docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` 第 1／8 节「采用 Flutter 实现」**作废**（ZL2 实测为 Kotlin + Jetpack Compose，无 Dart 代码：Kotlin 8.07 MB / Java 2.10 MB / C 1.35 MB，974 个 `.kt`）；附录其余条款全部保留。**此项需发起人复核签字**。
- **已完成**：
  - 创建 fork **`Dsdkwe/ZalithLauncher2`**（public，上游基准 `be191e5d7c318ce0d8bb99ece44e6d91d7dadd79`）。
  - 骨架提交 **`0d7a7eb`**：品牌改为 `Aggregation`（`launcher_name`/`app_name`/`short_name=AGG`/`url_home`）、版本 `0.1.0`（`version_code=1`）、`applicationId` 改为 **`com.dsdkwe.aggregation`**（`namespace` 仍为上游 `com.movtery.zalithlauncher`）、新增 `AGGREGATION_FORK.md`（GPL-3.0 + 不向上游提 PR）。
  - 云端出包路径打通：fork 自带 `push_ci.yml`（push/手动 → `build.yml`，`ubuntu-latest` 预装 Android SDK + JDK 21 + `sdkmanager --install ndk;27.0.12077973`），已 `workflow_dispatch` 触发 run `51939571625`。**本机无 Android SDK 不再是阻塞**（T-11 的「装 SDK/NDK」改由 fork CI 承担；T-11 的 Flutter 项作废）。
- **云端出包已实测通过** `[已验证-上游源码]`（fork CI run `51939571625`，2026-12-26 11:22 UTC `completed success`）：5 个架构 job（all／arm／arm64／x86／x86_64）全部 success，产出 5 个 artifact —— `debug apk (arm64)` 205.4 MB、`debug apk (all)` 389.5 MB、`debug apk (arm)` 196.9 MB、`debug apk (x86_64)` 211.4 MB、`debug apk (x86)` 186.5 MB（Release 上传步骤按条件 skipped，因本次只构建 Debug）。**结论：fork 在无自有 secrets 的情况下可以稳定产出 Debug APK**。artifact id 记录：arm64=`17908572746`、all=`17907869868`。
- **`applicationId` 变更安全性已代码核实** `[已验证-上游源码]`：`AndroidManifest.xml` 两处 provider authority 用占位符 `${packageName}.document.provider` / `${packageName}.provider`，非硬编码；`provider/FolderProvider.java:79` 用 `context.getPackageName()` 取包名；代码中不存在 `com.movtery.zalithlauncher.provider` / `.fileprovider` 之类写死 authority 的字符串（GitHub code search 复核）；唯一 `zalithlauncher.v2` 命中在测试文件 `JvmExclusiveProcessTest.kt`，不影响运行。→ 改 `applicationId` 不会破坏 provider/authority 链路，**实装验证仍待做**。
- **未验证／待办**：把 arm64 debug APK 真机安装并冷启动（provider、MMKV、JNI 加载是否正常）；全局/实例两套配置与继承模型；下载源「默认不内置」如何改造 ZL2；上游 CI 的 5 架构 matrix **已裁剪为仅 arm64**（见下条）。
- **对整体路线的影响**：Aggregation 本仓库保留架构文档／ADR／探针工具角色；实际 App 代码在 fork 内演进，两边通过 ADR 与文档对齐。

- **fork CI matrix 已裁剪为仅 arm64-v8a（2026-12-26）** `[已验证]`：commit `1df16e02`。.github/workflows/build.yml` 的 `strategy.matrix.arch` 由 `["all","arm","arm64","x86","x86_64"]` 改为 `["arm64"]`（带注释：需要其他 ABI 时在 matrix 临时加回）；`AGENTS.md` 追加「Aggregation fork 补充说明（非上游内容）」区块（永不向上游提 PR、applicationId=`com.dsdkwe.aggregation` 而 namespace 仍为上游、gradle.properties 品牌/版本勿改回、CI 仅 arm64、LEGAL_DOCS_TOKEN 缺失只 warn）。验证：`workflow_dispatch` 触发 run `51941793992` → `completed success`（1f）：**jobs 1（仅 `Build / build (arm64)`）**，artifact 1 个 `debug apk (arm64)` 215349309 字节 id `17909198288`。另记：fork 上 push 提交不会自动产生 workflow run，需 `POST /repos/Dsdkwe/ZalithLauncher2/actions/workflows/469080969/dispatches` 手工触发。
## 第二轮 PoC：设置来源原型 + UI 需求 v1.1（2026-12-26）
- `[已验证-本机]` 文档：`docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` 升 **v1.1**（12 条追加需求；§8 Flutter 条款标注 D-UI-01 待裁决）；`AI_CONTEXT/DECISIONS.md` 新增 **ADR-0018**（设置来源 + 三项参数各自合并规则）、**ADR-0019**（PAT 泄露事件与轮换步骤），ADR-0017 改为 **Proposed / 待发起人复核签字**（复核稿内签字栏**留空未代签**）；`AI_CONTEXT/PROJECT_KNOWLEDGE_BASE.md` 新增第 8 节。
- `[已验证-上游源码 + CI]` fork `Dsdkwe/ZalithLauncher2` 新建分支 **`poc/setting-origin`**，commit `39ec262b0eb6bcdc8b552eb38c97462f488c9be0`（5 文件：`InstanceArgMerger.kt`、`InstanceArgMergerTest.kt`、`Version.kt`、`GameSettings.kt`、`.github/workflows/poc-unit-test.yml`）；**`main` 未动**（仍为 `1df16e02`）。
- `[已验证-CI]` fork CI 结论（2026-12-26）：POC Unit Test run `51944058350`（commit `732aaf02`）= **completed success**（`BUILD SUCCESSFUL in 3m 35s`，12 个用例全过）；Build CI run `51944058343` = **completed success**。首轮 `51943387001` failure 仅是断言写法错误（`join()` 给整个含空格 token 加引号），已在 `732aaf02` 修正；首轮 Build CI `51943386995` 亦 success。
- `[仅静态检查]` 单测**未在本机跑**（本机无 Android SDK）；代码为纯函数 + 语义等价重构，**未改任何调用点**（行为零变化）。
- `[未验证]` 真机行为、三元下拉 UI、`mode` 字段持久化（需改 `VersionConfig` + Parcelable）均**未开始**。
- `[安全]` PAT 曾以明文写入 `/root` 下 9 个脚本与 curl 命令行 → 已脉络脱敏为 `ghp_REDACTED`、下载改 `-H @header`；token **视为已泄露**，待发起人手动 Revoke + 重签 fine-grained PAT。
- **待发起人**：① 裁决 **D-UI-01**（Kotlin+Compose / Flutter 二选一）；② ADR-0017 签字；③ PAT 吊销重签。

## 第三轮：D-UI-01 裁决 Flutter + Liquid Glass 原型 + 云端 CI（2026-12-26）
- **发起人裁决 D-UI-01（权威）**：**优先采用 Flutter 作为启动器 UI 技术栈**，附加三条硬约束——① 液态玻璃效果**不绑定业务逻辑**；② **Kotlin 保留**做系统侧（系统服务/权限/ADB/Root/Activity/Service/JNI 桥接）；③ 更新 D-UI-01 与 ADR-0017 并生成**待其确认**的决策记录，**不得伪造签字**。
- `[已验证-本机]` 文档：`AI_CONTEXT/DECISIONS.md` 新增 **ADR-0020**（D-UI-01 正式决策记录，状态 **Proposed / 待发起人书面签字**，签字栏留空）；**ADR-0017** 标题挂「已被 ADR-0020 部分取代」并新增「D-UI-01 裁决结果」段（原复选框/签字行原样保留、未代填）；**ADR-0019 补记**记录新 fine-grained PAT 的权限边界；`docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` 升 **v1.2**（§8 与条款 12 的待裁决冲突块改为已闭环）；`launcher-ui/README.md` 新增 `prototype/` 整节并更正工具链事实（**当前环境无 Flutter/Dart**，不存在「本机 Flutter 3.0.0」）。
- `[已验证-本机]` **Flutter Liquid Glass 原型** `launcher-ui/prototype/`：16 文件 / 约 1530 行，**零外部依赖**（仅 Flutter SDK + `flutter_lints`）；分层 `shaders/` + `lib/glass/` + `lib/theme/` + `lib/state/` + `lib/pages/` + `test/`；六项目标覆盖（横屏主界面、液态玻璃按钮与面板、玻璃底部导航、设置页、主题切换、`GlassQuality` 四级降级）。核心契约：`glass_refract.frag` 的 `uImageSize` / `uBackdrop` 由引擎填、Dart 侧不设；`GLES` 下 `uv.y = 1.0 - uv.y`；`GlassEngine.refraction()` 在非 Impeller / shader 未加载 / box 尺寸 ≤0 时返回 null，Widget 回退 blur+tint 不抛错（判据 `ui.ImageFilter.isShaderFilterSupported` 上游为 `=> _impellerEnabled`）。`android/` **不入库**。
- `[已验证-本机-仅 YAML 语法]` 新增 `.github/workflows/flutter-prototype-ci.yml`（两 job：`analyze-and-test`、`android-debug-apk`；路径过滤仅 `launcher-ui/prototype/**` 与本 workflow，不干扰既有 `phase1-ci.yml`）；`pubspec.yaml` 修一处缩进错误；两文件经 python `yaml.safe_load` 校验通过、`git check-ignore` 确认未被忽略。
- `[已验证-CI]` **push 已通（`eb7b03b..337c01b`），CI 首次运行 = 全绿**：`flutter-prototype-ci` run **`51948139328`**（commit `337c01b`）`completed success`，两个 job 全 success —— `analyze-and-test`（`flutter pub get` / `flutter analyze` / `flutter test` 全过）、`android-debug-apk`（`flutter create` 生成 android 脚手架 → **`impellerc` 成功编译 76 行 `.frag`** → debug APK 产出，artifact `ui-prototype-debug-apk` **40.18 MB**，保留至 2027-01-09）。同时 `phase1-ci` run `51948139322` 也 success。
- `[未验证]` **真机** Impeller 帧率 / 功耗 / 发热 / 降级观感**全未测**（APK 已下载到本机但**尚未装机**，装机由发起人执行）；`pickGlassQuality` 阈值是初值；`subosito/flutter-action@v2` 用 `channel: stable` 未锁版本（实际解析到的 Flutter/Dart 版本见 CI 日志 "Toolchain versions" 步骤）。
- `[已验证-本机产物]` **APK 已下载并校验**：`/storage/emulated/0/Download/ui-prototype-debug-apk.zip` = `42,128,319` 字节（与 artifact `size_in_bytes` **完全一致**），`unzip -t` 无错误；解出 `/storage/emulated/0/Download/ui-proto-apk/app-debug.apk` = `76,900,702` 字节，内含 **`assets/flutter_assets/shaders/glass_refract.frag`（9832 字节，impellerc 编译产物）** 与 `lib/arm64-v8a/libflutter.so`。⇒ shader 真的已经被打进 APK，不只是 CI 日志绿。
- **提交与推送（第三轮末更新）**：本地提交 `1170e24`（原型 + CI）、`7b582ca`（UI 文档）、`337c01b`（AI_CONTEXT 同步）；早先两次 `git push` 403（`Permission to Dsdkwe/Aggregation.git denied to Dsdkwe`）、REST `PUT contents` 403 `Resource not accessible by personal access token` ⇒ 当时判定「PAT 的 Contents 只有读」。**本轮重试 `git push origin main` 成功（`eb7b03b..337c01b`），`origin/main` 已与本地一致**（写权限由发起人侧解决）；CI 随即触发并全绿。
- **待发起人**：① **ADR-0020 与 ADR-0017 书面签字**（签字栏仍留空未代填）；② **真机装 APK 看液态玻璃实际观感与降级路径**（APK 由 CI artifact 提供，本机已开始下载）；③ 是否把 `subosito/flutter-action@v2` 的 `channel: stable` 写死为固定 `flutter-version`。

## 下一步最小可执行任务（按优先级，已适配“无电脑 + Operit”约束，ADR-0015）

1. **发起人在 iQOO 上用 Operit 接手本阶段工程快照**：按根目录 `OPERIT_QUICKSTART.md` 解压 zip、导入 Operit 工作区、粘贴内置提示词，跑基线脚本与 `tools/operit/android_device_probe.sh`（默认不调 `su`；经用户确认后加 `--probe-root`），把报告 zip 发回本对话。注意 PRoot 内 Java 结果只作逻辑参考。
2. **T-11 云端/沙箱构建工具链与 CI 基线（不需要发起人电脑）**：在沙箱或 GitHub Actions 安装现代 Android SDK（API 35/36、Build-Tools 35+、NDK r28+）与新版稳定 Flutter；锁定 `minSdk = 30`、仅 `arm64-v8a`；配置云端 API 30 模拟器底线测试。
   - 重点验证 **Android 10+ 从应用可写目录 `exec` 的 noexec 限制**：独立 `java` 可执行文件 vs `lib/<abi>/*.so` 命名执行 vs `JLI_Launch` 进程内自探针。
3. **最小真机验证 APK（T-12～T-15）**：开发 `DeviceProbe.apk`（原生 `:game` Activity + `:probe` 进程 + 简化 FGS），**以“手机端一键运行测试 + 导出脱敏报告 zip + 系统分享”为主回传通道**（不依赖 USB/电脑 ADB）。第一轮给 **D-A iQOO（KSU + Operit）** 与 **D-B 联想平板（无 Root）** 本机安装测试。
4. **DH 预装原生插件真机验证（T-21 / ADR-0015）**：把已落地的 `tools/native-compat/prepare_preinstalled_bundle.py` 与锁定清单接入测试实例启动链（内部原生包模式，释放 AAR 的 `.so` 与 BSD-2 许可证、自动注入 `-DZstdNativePath`）；同时实现按 DH JAR 内 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so` 条目存在性分流的 SQLite 策略，旧版 DH 无该条目时再启用自研兜底或明确提示版本限制。跑 T-DH-01～05。

## 如何续接上下文

任何新 AI 会话/新开发者接手时：先读 `AI_CONTEXT/PROJECT_MASTER_PROMPT.md`（原始需求）→ `DEVELOPMENT_RULES.md` → 本文件 → `DECISIONS.md` → `docs/architecture/03_TECHNICAL_ARCHITECTURE_DRAFT.md`，再执行 `bash tests/run_phase1_tests.sh` 确认基线未破坏。