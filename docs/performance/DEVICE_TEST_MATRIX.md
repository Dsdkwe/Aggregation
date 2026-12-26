# 真机测试设备池与验证分工矩阵（发起人 2026-12-26 提供）

本文件记录发起人确认可用的测试设备池，是所有真机验证任务（T-11～T-20、T-DH-*、模组矩阵）分配设备的依据。

- 标注 `[用户自报]` 的字段（如当前系统版本、Root 状态）以用户提供为准；首次运行真机探针 APK/脚本时必须用 `android.os.Build`、`getprop ro.build.version.release`、`ro.build.version.sdk`、`getpagesize`、Vulkan 物理设备枚举结果回填实测值（例如平板出厂为 Android 16，用户自报 `anz17` 即 Android 17，需以探针实测为准）。
- **重要约束（2026-12-26 发起人更新：没有电脑）**：**全流程不得依赖电脑或 USB ADB**。D-A（iQOO `V2507A`）Root 框架已确认为 **KernelSU（KSU）**，已安装 **Operit**，真机编排通过“Operit Ubuntu PRoot 逻辑测试 + Android 原生 Shell（`/system/bin/sh` / `su`）+ 后续最小测试 APK”完成（详见根目录 `OPERIT_QUICKSTART.md`；**PRoot 内 glibc Java 结果不算 Bionic ZGC 证据**）。D-B（联想平板）**已确认无 Root**。D-C1/D-C2 朋友设备不 root、不解 BL，全部通过**非 Root `DeviceProbe.apk` 本机一键自测 + 导出 zip + 微信/QQ 分享**回传。API 30 底线由 GitHub Actions 云端模拟器承担，不需要用户电脑。

---

## 1. 设备清单（共 6 台物理设备、5 种机型、5 个品牌定制 ROM）

| 编号 | 设备型号与身份 | SoC / CPU | GPU（阵营） | RAM | 屏幕特征 | 系统与权限 | 可触达性 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **D-A** | **iQOO Z10 Turbo+**（型号 `V2507A`，vivo 官方参数页核实型号对应天玑 9400+ 与 Immortalis-G925） | 联发科 **天玑 9400+**（Dimensity 9400+） | **Arm Immortalis-G925**（用户口述“mailG925”，即 Mali/Immortalis 家族；驱动为 Arm 官方驱动，**不能用 Turnip**） | 官方档位 12GB / 16GB LPDDR5X Ultra（具体档位待探针回填） | 6.78" AMOLED，2800×1260，144Hz，AMOLED 圆角与挖孔 | **Android 16（OriginOS）+ KernelSU Root**（发起人已确认 KSU），已安装 **Operit** | **发起人本人持有、无电脑** → 全程 **Operit 本机执行**（Android 原生 Shell + KSU `su` 按需授权 + 测试 APK 自测分享报告） |
| **D-B** | **联想小新 Pad Pro 13**（认证型号 `TB376FC`） | 高通 **第四代骁龙 8s（骁龙 8s Gen 4）** | 高通 **Adreno 825**（最终以 Vulkan `deviceName`/驱动字符串实测为准） | 8GB 或 12GB（待探针读取） | **13.0" 超大屏**，3504×2190（3.5K），144Hz，LCD | 用户自报 **Android 17**（`anz17`；探针实测确认）；**发起人已确认无 Root** | **发起人本人持有、无电脑** → 普通权限测试 APK 本机自测、导出 zip 分享回传（或局域网互传到 D-A） |
| **D-C1** | **一加 Ace 6**（朋友设备） | 高通 **骁龙 8 Elite（8 至尊版，即用户“骁龙8e”）** | 高通 **Adreno 830** | 待探针读取（官方多档） | 直屏，具体挖孔/圆角参数待探针读取 `WindowInsets` | 用户自报 **Android 16（ColorOS）**，按无 Root 处理 | 朋友持有：用**非 Root 测试包 + 一键回传脚本**，或约时间现场测 |
| **D-C2** | **荣耀 WIN RT**（朋友设备） | 高通 **骁龙 8 Elite（8 至尊版）** | 高通 **Adreno 830** | 12GB / 16GB LPDDR5X（公开档位） | 6.83" OLED，2800×1272，**185Hz** 高刷，中置挖孔（ZOL 规格页） | 用户自报 **Android 16**（MagicOS 10，与官方资料一致），按无 Root 处理 | 朋友持有：同 D-C1，非 Root 一键回传 |
| **D-D** | **真我 realme Q3s**（用户写“骁龙755”，官网与官方商城核实实为 **骁龙 778G**） | 高通 **骁龙 778G**（SM7325） | 高通 **Adreno 642L**（6 系架构编号待验证：Turnip 对 642L 的支持程度**不预设可用，必须实测**） | 6GB / 8GB LPDDR4X | 6.6" LCD，2412×1080，144Hz，**左上角挖孔**（官方规格/参数页显示左上开孔） | 用户自报 **Android 12**（出厂 Android 11，realme UI），按无 Root 普通权限处理 | 发起人持有（未特别指明归属，默认本人可调测；若非本人设备同 D-C1 方式） |

---

## 2. 为什么这组设备对我们特别有价值（测试覆盖维度）

1. **GPU 双阵营齐备**：既有 3 台高通 Adreno（旗舰 Adreno 830 ×2、次旗舰 Adreno 825 ×1、中端老 Adreno 642L ×1），又有 1 台 **Arm Immortalis-G925**。这直接支撑总纲“Mali 不用 AdrenoTools 通用方案、驱动后端必须按厂商隔离”的设计——AdrenoTools/Turnip 逻辑**绝不能**在 D-A 上盲试。
2. **五家国产 ROM 后台杀进程策略同台对比**：
   - vivo/iQOO **OriginOS**（D-A）
   - 联想 **ZUI**（D-B）
   - OPPO/一加 **ColorOS**（D-C1）
   - 荣耀 **MagicOS**（D-C2）
   - 真我 **realme UI**（D-D）
   - 这五家对前台服务、`START_NOT_STICKY`、后台自启动、电池白名单的策略差异很大，正好用来压力测试模式 A（关闭主 UI 后游戏 + Runtime Manager + 悬浮窗存活）与模式 B，保证我们的架构“不靠幻想 Service 永久保活”。
3. **圆角、挖孔位置与 F3 保护多场景**：
   - D-A 圆角 AMOLED + 挖孔（左上 F3 圆角内缩主测机之一）。
   - **D-D 真我 Q3s 是左上角挖孔屏**！横屏旋转后挖孔位置会变化，而 F3 固定在游戏 framebuffer 左上角——它是检验 `WindowInsets.cutout` 与圆角圆几何同时生效、且证明“只看圆角不看挖孔会翻车”的最佳实物设备。
   - D-B 13 英寸 3.5K 平板大屏：验证平板横竖屏、键盘鼠标输入、大屏高分辨率下渲染分辨率缩放/空间超分的真实收益。
   - D-C2 185Hz OLED：检验高刷新率下帧时间统计、真实模拟 FPS 与插帧 FPS 分离（插到 185 时真实逻辑帧是多少必须分清）。
4. **权限三轨（普通 / ADB / Root）**：D-A 负责 Root 授权轨（调频七步门禁、保存原值、异常回滚、禁止绕温控）；其余无 Root 设备负责普通权限与 ADB 授权轨对比，证明无 Root 也能正常运行 Vulkan 和基础监控。

---

## 3. 关键验证任务 → 设备分配表

| 任务 / 验证主题 | 首选设备 | 辅助 / 对照设备 | 特别验收点 |
| --- | --- | --- | --- |
| **T-12** 模式 A/B 与悬浮窗跨 ROM 存活 | D-A（iQOO）、D-B（联想平板） | D-C1（ColorOS）、D-C2（MagicOS）经一键脚本 | 模式 A 下销毁 `:launcher` Activity 后 `:game` 与悬浮窗继续；主 UI 重开能重新接管；若被 ROM 杀掉则如实显示原因与引导电池白名单 |
| **T-13** JRE 8/17/21/25 + GC/ZGC 二进制探针与压测 | D-A（Root 便于读 cgroup/内存细节）、D-B | D-D（6/8GB 小内存预算验证） | Bionic 下 ZGC 探针与 1～2 小时压测；D-D 上验证 `Xmx` 合理但总 RSS 触发 LMK 的保护逻辑 |
| **T-14** Vulkan 能力 / Turnip / 驱动加载与回滚 | **D-B**（Adreno 825，首选 Turnip 绑定主测）、**D-A**（Immortalis-G925 系统 Vulkan + Mali 驱动边界） | D-C1/D-C2（Adreno 830 Turnip 新版本特性对照）、D-D（Adreno 642L Turnip 支持度探测） | Turnip `PT_LOAD` 16KB 对齐重编版与 4KB 旧版对照（呼应 FCL 预置库实测为 4KB 的发现）；`vendorID/deviceID/driverUUID` 实测匹配；失败自动回滚系统驱动 |
| **16KB 页大小** | D-A（Android 16 设备查 `getconf PAGE_SIZE` / `os.pagesize`，Root 读 `/proc` 内核配置） | D-C2（Android 16 新内核设备） | 记录每台真机页大小是 4096 还是 16384；所有自研 `.so` 与 `mc-native-compat` 必须双页大小兼容 |
| **T-15** 安全区实时显示 F3 保护 | D-A（圆角）、**D-D**（左上挖孔旋转四方向）、D-B（平板大屏） | D-C2（中置挖孔+极窄黑边参考） | **真机外拍 + 实时显示目视 + `PixelCopy`** 三重核对（不拿 F2 截图代替）；左上挖孔在横屏旋转后也不遮 F3；触控映射往返一致 |
| **T-SYS** ADB / Root 调频门禁与热保护 | **D-A（唯一已 Root 设备）** | D-B / D-C1 验证 ADB 与普通权限开关独立 | 普通模式下调频开关禁用但图形增强可开；Root 修改前先存原值、失败/退出必恢复、绝不绕过厂商温控；先确认 Root 管理器类型（Magisk/KernelSU/APatch） |
| **T-DH** DH 免手动补库与 LOD 实测 | D-B（Adreno 825，主力性能与 Turnip/Zink 组合）+ D-A（Immortalis-G925 对照） | D-C1 / D-C2（旗舰 Adreno 830 高 LOD 视距基准）、D-D（中端 Adreno 642L 省电预设下限） | 不手动放任何 `.so` 直接进世界；LOD 缓存二次读取正常；各 GL/Vulkan 后端渲染画面外拍核对；默认 LOD 视距手机预设帧时间可接受 |
| 模组兼容矩阵（总纲第 15 节） | D-B、D-A 双主力 | D-C1/D-C2 旗舰极限组合，D-D 低内存底线 | Forge/NeoForge/Fabric/Quilt × MC 版本矩阵记录 `PASS` / `PASS_WITH_KNOWN_ISSUE` / `FAIL_*`，严禁拿纯净版冒充模组兼容 |
| **minSdk = 30（Android 11）下限验证** | **API 30 `arm64-v8a` 模拟器（Android Emulator on CI/开发机）** | 若真我 Q3s 未升级前或有其它 Android 11 备用机更佳（**不要求用户刷机降级**） | 当前物理机池系统均在 Android 12～17，因此 API 30 底线主要靠官方 API 30 模拟器做冒烟门禁，实机池重点覆盖 Android 12/16/17 |

---

## 4. 朋友设备（D-C1 / D-C2）的低打扰测试方式（规划，尚未实现）

1. 提供体积精简的 **`DeviceProbe` 测试 APK（debug 签名、普通权限）**，安装后点一次“运行全部验证并导出报告”即可；不需要 Root，不索取通讯录/相册等无关权限。
2. 验证项分级：
   - **30 秒快速档**：设备信息、页大小、Vulkan 扩展/Features、可用 GPU 驱动探测、一次安全的短 JVM GC 探针（需配合解包运行时或外接 ADB 运行时，设计时明确 APK 沙箱内 exec 限制——**Android 10+ 对 `targetSdk≥29` 应用从应用私有 `data` 目录 exec 可执行文件有 W^X/noexec 限制，需通过 `android:extractNativeLibs` 原生库包装或官方 targetSdk 行为真机确认**，这一点列入 T-11 验证项）。
   - **5～10 分钟游戏档**：由发起人先在自己设备上把验证实例打包成测试包或提供受控下载，朋友一键下载安装并运行，自动采集 FPS/1% Low/温度/内存/崩溃原因并导出脱敏 zip 发回。
3. **无 Root 跨进程 exec 关键提醒**：Android 10（API 29）起收紧了应用直接从可写 `data` 目录执行二进制（`execve`）的策略。运行 JRE `bin/java` 的方式（`libjli` 进程内 `JLI_Launch` 对比独立可执行 `java` 子进程，或将 launcher 二进制打包进 `lib/<abi>/libjava_exec.so` 随 APK 原生库目录安装）必须在 T-11/T-13 真机第一优先级验证，不能照搬桌面 Linux 的 `<java> -version` 子进程假设。本阶段 PC 上的 `jvm_gc_probe.py` 已验证参数与日志判据，Android 上通过 `JLI_Launch` 自探针或合法可执行路径做等价验证。

---

## 5. 非阻塞待回填信息与微软账号测试授权

发起人已于 2026-12-26 二次回复确认：**没有电脑、iQOO Root 为 KernelSU（KSU）、联想平板无 Root、iQOO 已装 Operit**。剩余非阻塞信息以后由探针自动回填（或顺手告知）：
1. 两台主力机的具体内存档位（iQOO 12/16GB、联想 8/12GB）——`android_device_probe.sh` 会自动读取 `/proc/meminfo` 的 `MemTotal`/`MemAvailable`。
2. 联想平板的精确系统版本（自报安卓 17，以 `getprop ro.build.version.release` 实测为准）。
3. **微软正版 Minecraft 账号测试授权方式**：测试时由你本人在测试机上交互完成微软登录（密码只输入给微软官方页面，启动器只拿 OAuth Token，不需要把账号密码发给任何人，也不需要发给 Operit）。离线账号可随时用于第一轮冒烟测试。
4. 若要在 Operit 中运行本项目的 Python/Java 基线测试但环境缺包，由 Operit 列出 `apt install python3 openjdk-17-jdk-headless openssl` 等清单，**经你点确认后再安装**，不自动静默改你的手机环境。
