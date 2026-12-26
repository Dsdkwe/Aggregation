# 性能指标与兼容性测试矩阵规范

关联 `REQ-TST-01/02`、`NFR-03..07`。任何优化默认配置的合并必须附本规范产出的数据。

## 1. 核心指标精确定义

### 时间与启动链路
统一使用单调时钟 `CLOCK_MONOTONIC`（`System.nanoTime()`），禁止用 wall-clock（用户改时区/NTP 校时会污染结果）。

| 指标 | 起点 → 终点 | 说明 |
| --- | --- | --- |
| 进程创建→`JLI_Launch` | `Process` fork/`ActivityThread` 初始化标记 → JNI 调用 `JLI_Launch` 前 | 与 `:game` 冷启动区分（`am force-stop` 后冷启 vs 已有进程不可复用 JVM，所以每次游戏启动均为新进程） |
| JVM 启动→窗口创建 | `JLI_Launch` 调用点 → `SurfaceView.surfaceCreated` / GLFW window make current 回调 | 反映 JRE 解压后首次类加载、LWJGL/GLFW 初始化 |
| 窗口创建→首帧渲染 | 窗口回调 → 游戏主循环首次 swap/present 完成信号 | 排除纯黑 splash 假首帧，建议结合 framebuffer `PixelCopy`/日志确认非纯色画面 |
| 启动总时间（分段报告） | 点击启动 → 可交互标题界面（或进入世界首个可交互帧） | 必须同时给出上面各分段，不只给一个总秒数；区分**冷缓存**（清 OS page cache 需 root/重启，普通模式注明文件缓存状态）与**热缓存**（至少跑 3 次） |
| 世界加载时间 | 调用进入世界/点击单人世界确认 → 首个玩家可输入且区块渲染完成的帧 | 出生点新区块生成单独记录，不与已探索世界加载混算；固定种子与坐标 |

### 帧率、帧时间与 1% Low
- 采集：原生渲染帧结束（swap/present 调用返回或 frame present timestamp，口径固定并记录）。每帧记录 `frameTimeMs[i]`，写入 CSV 原始序列（禁止只存平均值导致无法复算）。
- **平均 FPS** = `帧数 N / 统计总时长(秒)`（等价 `1000 / 平均帧时间(ms)`，帧时间按 ms）。
- **1% Low FPS**：将所有真实帧时长降序排序，取**最慢 ceil(1% × N) 帧**（至少 1 帧）的帧时长的平均值 `avgSlowest1pctMs`，`1% Low FPS = 1000 / avgSlowest1pctMs`。
  - 同时报告帧时间 **P50 / P95 / P99 / P99.9**（排序后分位数索引 `floor(p*(N-1))`）以及 `> 33.3ms`、`> 50ms` 尖峰帧计数。
  - 帧生成开启时，真实渲染帧序列与输出显示帧序列分开计算；插帧输出帧的 1% Low 只作为“显示间隔平滑度参考”。

### JVM 与内存
- GC Pause：从 `GarbageCollectorMXBean.getLastGcInfo()`（API 兼容 JDK 实现可用时）或 `-Xlog:gc` 解析每次停顿；报告总次数、每分钟 GC 频率、均值、P99 与最大单次 pause ms（分 Young/Old 或 G1 young/mixed/full 分类）。
- 堆内存：`MemoryMXBean.getHeapMemoryUsage()` 的 used / committed / max（采样 1Hz），报告 used 峰值与 Full GC 后驻留堆（live set 趋势，用于判断内存泄漏）。
- 原生与总内存：`/proc/self/status` 的 `VmRSS`、`VmHWM`（峰值 RSS）、`/proc/self/smaps_rollup` 的 `Pss`/`Rss`/`Private_Dirty`（若可读），Android `Debug.getNativeHeapAllocatedSize()`，以及进程 PSS 与系统 `MemAvailable` 对照。**Java 堆 + native + 图形缓冲一起看**，防只看 Xmx 漏掉 LMK OOM。

### CPU / GPU / 温度 / 功耗
- CPU 负载：解析 `/proc/<pid>/stat` utime+stime 与 `/proc/stat` 总 jiffies 差值（分母除以逻辑核数得到“整机归一化 CPU%”，同时保留单核归一化值并注明口径），采样周期 ≥1s。
- GPU 负载：读取 sysfs GPU busy/devfreq load（**动态发现路径、按厂商后端规则**，不可读则标 `N/A` 不伪造 0）；同时记录 GPU 当前频率（若可读）与帧时间相关性。
- 温度：电池温度（系统 API，`°C`）+ `/sys/class/thermal/thermal_zone*/type` 匹配的 SoC/GPU 热区温度（只读）；每次测试记录起始温度与环境温度，防冷机 5 分钟跑分作弊。
- 功耗：电池电压与瞬时电流（`BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE` 或 sysfs `current_now`/`voltage_now` 若可读）计算功率 `P(W) = I(A) × V(V)`；手机充放电 IC 瞬时噪声大，采用 ≥30s 滑动平均并在报告中标注“电池端估算功率（不含屏幕背光差异/充电状态需注明）”。充电状态变化时数据作废或单独标注。

### 长时间运行稳定性（Soak）
- 默认门槛：连续运行 **≥2 小时**（进入固定世界/自动巡回路线模组场景），记录每 5s 的 RSS/PSS、Java heap used、温度、GPU/CPU 频率与 FPS。
- 判定：线性内存增长斜率（用最小二乘拟合后 90 分钟 PSS MB/h）不超过预设阈值（建议 <50 MB/h 且无阶梯式泄漏）、无 OOM/`SIGKILL`、无 ANR/致命崩溃、1% Low 在后 30 分钟相对前 30 分钟衰减可解释（归因于温度降频曲线，并附频率曲线）。

## 2. 基准执行协议（防偶然性）
- 测试前：固定亮度（如 50% 或 200nit）、关闭系统自动亮度、记录电池电量与充电状态（默认不插线测试或全程插线测试，二选一固定）、固定室温与散热条件（带散热背夹需注明，禁止与裸机直接横比）、设备不处于低电量模式。
- 预热：同一跑图脚本跑 1 次预热后正式测 **≥3 次，报告中位数（median）与离散范围**，保留每次原始 CSV/JSON 和日志哈希。
- 固定基准路线：单人世界固定 seed、固定坐标与朝向、固定视角移动脚本（如平飞 60s 经过新生成区块 + 60s 固定视角站立渲染 + 30s 视角旋转），区块生成速度 = 新生成区块数 / 区块生成时间（配合服务端 `mspt` 判断瓶颈在 CPU 生成还是渲染）。
- 所有对比配置除被测变量外完全一致（同 MC jar SHA-256、同 loader 版本、同 Mod 列表及每个 jar SHA-256、同 JVM flags、同视距/模拟距离/分辨率/缩放）。

## 3. 兼容性测试矩阵（禁止只测纯净版）

### 维度 A：Minecraft 与 Java
- `1.12.2`（Java 8，老 Forge/LaunchWrapper 代表）
- `1.16.5`（Java 8/11，经典 Mod 生态）
- `1.20.1`（Java 17，Forge/NeoForge/Fabric 主流）
- `1.21.1`（Java 21，现代 Fabric/NeoForge）
- 最新正式版（当前核查为 `26.4.1`，Java 25；同时验证 26.2+ 官方 Vulkan 后端版本）

### 维度 B：Loader 组合与典型 Mod
每个组合用**版本精确匹配、合法获取**的 Mod 包，记录精确文件名与 SHA-256：

| 组合 ID | MC / Loader | 代表 Mod 组合 | 重点验证能力 | 已知高风险点 |
| --- | --- | --- | --- | --- |
| V-01 Vanilla | 1.20.1 / 1.21.1 / 最新版 纯净 | 无 | 基础 JRE 选择、窗口、输入、F3 安全区 | 基线对照组 |
| V-02 Legacy Forge | 1.12.2 Forge | 经典 Forge 小集成包（选取 5–10 个活跃维护的开源 Mod） | Java 8、LaunchWrapper、`--add-opens` 旧行为、老 LWJGL 2 | Java 版本错配、gl4es/MobileGlues 老 GL 兼容 |
| V-03 Modern Forge | 1.20.1 Forge | Embeddium（或对应渲染优化）+ 常用内容 Mod 3–5 个 | Forge 模块/服务加载、Mixin、OpenGL 后端 | Forge early window 与非 OpenGL 后端冲突（官方 Vulkan） |
| V-04 NeoForge Modern | 1.20.1 / 1.21.1 NeoForge | Sodium 系兼容版本或 Embeddium + Create（Flywheel） | NeoForge ModuleLayer、渲染器替换 | 四轴中 `rendererImplementation` 与 `OpenGlBackend` 冲突 |
| V-05 Fabric + Sodium/Iris | 1.20.1 / 1.21.1 Fabric | Sodium + Lithium + Fabric API；Iris + 一款开源光影 | Mixin 兼容、光影 GL/Vulkan 着色器编译、帧率基准 | `gl_ClipDistance`、自定义 framebuffer 与 A 模式超分切点冲突 |
| V-06 Quilt | 稳定代表 MC 版本 Quilt | QSL + 2–3 个 Quilt 代表 Mod | Quilt Loader 解析与启动、Mixin | 启动器 Loader 元数据规则遗漏（不可只用 Fabric 规则套） |
| V-07 Heavy Physics | 1.20.1 Forge/Fabric | Valkyrien Skies 2 + 对应 Kotlin 前置（及对应 Create 联动） | 物理线程调度、内存压力、native 库与长时间 soak | 高 CPU 占用触发温控、JVM 线程与 native 内存膨胀 |
| V-08 Editor Native | 受支持 MC 版本 | Axiom（**用户自行从官方渠道下载，测试不随仓库分发**） | jar 内桌面 glibc native `.so` 检测（`libc.so.6` 等 ELF 扫描）、bionic native 兼容补丁机制 | 无 Android bionic native 时明确报 `FAIL_NATIVE_UNSUPPORTED` 而非崩溃黑屏无解释 |
| V-09 Compression | 客户端 + 本地服务端双端 | ZSTD 网络压缩类 Mod（核对具体项目许可证，如含 AGPL 提示） | `zstd-jni` native ABI 检测、bionic 兼容库替换、压缩协议与服务端握手 | `UnsatisfiedLinkError`、与 Krypton 等网络优化 Mod 冲突 |

### 每个组合的判定标签
- `PASS`：启动、进入世界、运行 ≥15 分钟、核心 Mod 功能冒烟步骤通过，无未预期崩溃；
- `PASS_WITH_KNOWN_ISSUE`：可玩但有已记录问题（须列出问题与 workaround，UI 对命中用户显示提示）；
- `FAIL_RENDER`：黑屏/花屏/材质严重错误/shader 编译失败；
- `FAIL_CRASH`：JVM/native 崩溃或异常退出；
- `FAIL_MODLOADER`：Loader/Mixin/模块解析失败；
- `FAIL_NATIVE_UNSUPPORTED`：Mod 自带 glibc native 无法加载且无兼容补丁；
- `NOT_RUN`：未执行（**不能当成 PASS**）。

## 4. 报告最小字段
JSON + Markdown 双输出：`device`（型号、SoC、`Build.FINGERPRINT`、RAM、`getconf PAGE_SIZE`）、`thermal`（室温、起始/结束电池与 SoC 温度）、`runtime`（JRE 版本与 build、SHA-256、全部 JVM flags、GC 探针结果）、`graphics`（四轴全部值、实际生效后端、驱动版本/`driverUUID`、屏幕分辨率/渲染缩放/安全区内缩 px）、`mods`（列表+SHA-256）、`results`（本文全部指标）、`rawFilesSha256`（帧时间 CSV、GC 日志、logcat 摘要的 SHA-256，防事后篡改）。
