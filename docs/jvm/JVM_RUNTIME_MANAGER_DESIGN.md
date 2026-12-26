# JVM Runtime Manager 设计（9 个子管理器）

状态：第一阶段设计契约；GC 探针与安全参数合并逻辑已在 `tests/phase1/jvm_probe` 做本机 PoC，Android/Bionic 运行时表现均为 `[待验证-真机]`。关联 `REQ-JVM-01..11`、ADR-0004。

## 1. 运行时版本与分发模型

| 运行时 | 对应典型 MC 版本 | 关键约束 |
| --- | --- | --- |
| JRE 8（可选 32/64 位，64 位优先） | MC 1.7.10–1.16.5（部分老 Forge 依赖 Java 8 与旧模块访问行为） | 老 Forge LaunchWrapper 与 Java 17+ 强封装冲突；不能强行用 Java 21 跑老包 |
| JRE 17 | MC 1.18–1.20.4 及部分 1.21 分支（以版本 JSON `javaVersion` 为准） | Forge 1.20.1 常用目标 |
| JRE 21 | MC 1.20.5–1.21.x 及版本 JSON 指定 Java 21 的版本 | ZGC 分代在该版本参数为 `-XX:+UseZGC -XX:+ZGenerational`（须探针实测） |
| JRE 25 | MC 26.x（官方 26.4.1 要求 `java-runtime-epsilon` / Java 25） | JDK 23 起分代 ZGC 默认开启（JEP 474），JDK 24 移除非分代 ZGC（JEP 490），禁止再传 `-XX:+ZGenerational` |

- 运行时元数据：`runtimeId`、精确 `javaBin` 路径、`release` 文件解析（`JAVA_VERSION`、`IMPLEMENTOR`、`OS_ARCH`）、`lib/server/libjvm.so` 与 `lib/libjli.so` 的 SHA-256、来源 URL 与包 SHA-256。
- 默认按官方版本 JSON `javaVersion.majorVersion` 选最低满足版本；实例覆盖更高/更低版本时经 `JVMCompatibilityChecker` 评估（老 Forge 降级/升级需单独规则库）。
- 运行时存放于应用内部私有目录 `<files>/runtimes/<runtimeId>/`（可执行位、SELinux `app_data_file` 可执行域；不走 `/sdcard`）。解压拒绝 ZIP Slip 与符号链接逃逸，校验磁盘可用空间。

## 2. 九个子管理器职责与核心接口

### 2.1 Runtime Manager
职责：JRE 发现、下载/导入、哈希与 ELF 校验、实例 JRE 绑定、默认运行时推荐。
- `inspectRuntime(dir): RuntimeDescriptor`（解析 `release`、ELF machine/ABI、`libjli` 存在性）。
- `selectDefault(instance): RuntimeChoice`（先精确匹配 major，再检查 `JVMCompatibilityChecker` 的 loader 约束）。
- `probeBinary(javaBin): JvmCapabilities`：委托 GC/JIT 能力探针，结果缓存键 = `javaBin SHA-256 + libjvm.so SHA-256 + 设备内核版本 + 页大小`。

### 2.2 Memory Manager
原则：`Xmx` 不是进程内存上限。总内存预算需同时覆盖 Java 堆、Metaspace、线程栈、JIT code cache、LWJGL direct buffer、GL/Vulkan 纹理与 swapchain、驱动私有分配、GRALLOC 与后处理缓冲。

预算模型（第一阶段保守初值，参数须经 T-13 压测修订）：
```text
deviceBudgetBytes = min( cgroupMemoryMax * 0.90（若 cgroup 上限可读且小于物理 RAM）,
                         MemAvailable * 0.75 + currentProcessRss * 0.5 )  // 估算口径需在真机校准
nativeReserveBytes = baseNativeReserve (默认 1024 MiB)
                   + graphicsReserve (默认 768 MiB，高分材质/光影上调)
                   + threadStackReserve (maxThreadsEstimate * 1 MiB)
                   + enhancementReserve (开启超分/插帧时 +256..1024 MiB)
heapMaxRecommended = clamp(deviceBudgetBytes - nativeReserveBytes, 512 MiB, 8192 MiB)
```
- 输入源：`/proc/meminfo` 的 `MemAvailable`、`ActivityManager.getMemoryInfo()`（`availMem`、`lowMemory`、`threshold`）、`/sys/fs/cgroup/memory.max` 与 `memory.current`（v2；v1 兼容路径可读时）、进程自身 RSS/PSS。
- 当 `Xmx_user > heapMaxRecommended`：不静默改用户的显式 `-Xmx`，但给出红色超配警告与推荐值；`AUTO` 模式直接用推荐值，并给 `-XX:MaxDirectMemorySize` 一个保守上限（如 `max(256M, Xmx/4)`，需验证老 Mod direct buffer 需求）。
- 运行期：进程 PSS/RSS 持续增长且 `MemAvailable` 低于阈值时发出预警事件，建议降低视距/材质或重启会话；不在游戏内盲目 `System.gc()`（造成卡顿且回收不了 native 纹理）。

### 2.3 GC Manager（能力探针驱动）

候选策略（参数列表必须作为 `List<String>` 逐项传给子进程，严禁 shell 字符串拼接）：

| 目标收集器 | 候选 JVM 参数（按优先级尝试） | 预期 `-Xlog:gc:stdout` 标识（JDK 统一日志） |
| --- | --- | --- |
| G1 | `-XX:+UseG1GC` | `Using G1` |
| Parallel | `-XX:+UseParallelGC` | `Using Parallel` |
| ZGC（非分代/版本默认） | `-XX:+UseZGC` | `Using The Z Garbage Collector` |
| 分代 ZGC（JDK 21） | `-XX:+UseZGC -XX:+ZGenerational` | `Using The Z Garbage Collector` + 分代日志特征（JDK 21 输出 `Using Generational ZGC` 或 GC 行含 Young/Old generation，探针记录原始行） |
| 分代 ZGC（JDK 23+ 默认分代） | `-XX:+UseZGC`（可加 `-XX:+UseZGC -XX:-ZGenerational` 做反向拒绝检查，JDK 24+ 应拒绝 `-ZGenerational`） | 同上 |

探针协议（已在 `tests/phase1/jvm_probe/jvm_gc_probe.py` 实现）：
1. 运行 `<java> <candidateFlags...> -Xms64m -Xmx128m -Xlog:gc:stdout -version`，超时默认 15s，独立工作目录；
2. 判定 **PASS** 必须同时满足：进程退出码 `0`、stdout/stderr 含收集器正向标识、无 `Unrecognized VM option` / `Error occurred during initialization of VM` / `SIGSEGV` 等致命错误；
3. 分代 ZGC 还要确认分代模式未被忽略（JDK 21 输出分代标识，或在 JDK 25 上检查 `-XX:+ZGenerational` 是否报无效选项——JDK 24+ 已删除该选项，传了会失败，因此**候选参数按运行时版本生成，不能一套 flag 打天下**）；
4. 探针只证明“能初始化”，UI 标记为“可用（已通过启动探针）”；只有通过 T-13 的 10 分钟分配压测后才标记“已通过稳定性基准”。未通过项在 UI 置灰并展示真实错误摘要，**绝不只加参数假装可用**。

GC 运行期保守参数（仅对显式启用的收集器追加）：G1 默认 `AUTO` 不添加花哨 flag；ZGC 如启用则设 `SoftMaxHeapSize` 与保守并发线程上限，防并发 GC 线程与游戏渲染线程争用 CPU。

### 2.4 JIT Manager
- 默认保持 `TieredCompilation`（HotSpot 默认开启，分层编译对 MC 模组启动与峰值兼顾最好）。
- 编译线程数（`CICompilerCount` / `CICompilerCountPerCPU`）：仅在基准证明默认值瓶颈时调整；上限钳制为 `min(4, 大核数)`，禁止把后台编译线程拉满所有核导致帧抖动。
- `ReservedCodeCacheSize`：默认不改；大型整合包出现代码缓存满告警时建议 `240m`/`384m` 并经 A/B 验证。
- JIT 预热研究（WARMUP / AppCDS / CRaC 不适用移动端结论）：优先评估 **AppCDS archive**（针对标准 bootstrap/platform 与 classpath 中加载的类，键为 `libjvm.so SHA-256 + 完整 classpath 顺序 SHA-256 + vmArgs 中影响 CDS 的标志`）；明确 **Forge LaunchWrapper、Fabric Knot 等自定义 ClassLoader 加载的类默认不进 AppCDS**，因此主要收益在 JDK 平台类与启动库类，宣传不得夸大。

### 2.5 Thread Scheduler
- 默认**不修改**系统 `nice` 或 CPU 亲和性（普通 App UID 没有权限修改其他进程/大部分 cgroup cpuset，盲目设置只会产生警告日志或失败）。
- Java 层只管理启动器自己创建的后台守护线程（监控采样、日志压缩、网络下载回调）为低优先级 `Thread.MIN_PRIORITY`/`NORM-1`，绝不触碰游戏主线程、LWJGL Render 线程或 GC/JIT 内部线程优先级。
- Root/ADB 通道如需绑核或调度优化，必须走 `system-access` 七步门禁并在 T 基准证明正收益后才开放（默认关闭）。

### 2.6 Class Loader（领域协调器，非重写 `java.lang.ClassLoader`）
- 负责生成正确的 classpath 列表与模块路径参数（`--module-path`、`--add-modules`、`--add-opens`、`--add-exports`），顺序严格按版本 JSON 与 Loader profile（Forge `LaunchWrapper`、Fabric `KnotClassLoader`、NeoForge `ModuleLayer`）。
- classpath 字符串可能很长，注意 Linux/Android `ARG_MAX`（通常 ≥2MB，但个别 ROM 较小）：超长时采用 argument file（Java 9+ `@argfile`）或 manifest classpath JAR 方案，并测试对自定义 Loader 的兼容性。
- `--add-opens` 规则库按 `(mcVersion, loaderType, javaMajor)` 管理；用户手工参数里非法 `--add-opens` 目标模块由 `CompatibilityChecker` 报错并给出建议。

### 2.7 Runtime Lifecycle Manager
在 `:game` 内驱动细粒度状态机并计时（单调时钟 `System.nanoTime`/`CLOCK_MONOTONIC`）：
`PREPARING_ENV`（文件锁、native lib 路径、环境变量、驱动快照确认）→ `PRELOAD_NATIVE` → `JLI_LAUNCH` → `WINDOW_CREATED`（GLFW/SDL 首次创建 Surface）→ `FIRST_FRAME` → `TITLE_SCREEN` → `IN_GAME`；任一状态有超时阈值与 watchdog 事件，退出时记录 `jliExitCode` 与信号。

### 2.8 Runtime Monitor
- 低开销进程内采集：优先 `com.sun.management.GarbageCollectorMXBean`（获取 collectionCount/collectionTime）与 `MemoryMXBean`（heap used/committed/max、nonHeap）、`ThreadMXBean.getThreadCount()`。采样频率默认 1Hz，避免开启高频 JMX 远程 agent（不开启 `-Dcom.sun.management.jmxremote.port` 监听端口）。
- 诊断模式可开启 `-XX:NativeMemoryTracking=summary`（明确告知有少量性能开销），普通模式关闭。
- 输出统一 `JvmTelemetrySnapshot` 给监控面板与性能报告（见 `docs/performance/PERFORMANCE_METRICS_SPEC.md`）。

### 2.9 JVM Compatibility Checker
启动前输出 `List<Finding>`（`SEVERITY = INFO / WARN / BLOCKER`）：
- **BLOCKER**：JRE major 小于官方最低要求（除规则库明确支持的老 Forge 特例）；32 位 JRE 尝试加载 64 位 native；同时传 `-XX:+UseG1GC` 与 `-XX:+UseZGC`；多个冲突的 `-Xmx`；老 Forge 在 Java 17+ 缺必要 `--add-opens` 且无法自动补齐；ZGC 未经探针验证却被强制开启（强制模式下默认仍拦截 ZGC 未验证项，除非用户在明确标注“风险自负实验”开关中确认）。
- **自动修复（带备份与可查看 diff）**：合并重复 `-Xmx`/`-Xms`（取最后一个或预算上限并记录）；去除用户重复粘贴的 GC 开关；为已知老 Forge 组合补齐经验证的 `--add-opens`（参考 FCL `Tools.java` 列表，按版本精确生效，不无脑全开）；扫描 Mod jar 内嵌 `*.so` 的 ELF `DT_NEEDED` 是否含 `libc.so.6`/`libm.so.6`/`ld-linux` 等 glibc 特征以提前预警 Bionic `UnsatisfiedLinkError`（风险 R-11）。

## 3. `LaunchPlan` 中 JVM 片段契约

```json
{
  "javaBin": "/data/user/0/<pkg>/files/runtimes/jre25-aarch64/bin/java",
  "jreSha256": "…",
  "vmArgs": ["-Xms2G", "-Xmx4G", "-XX:+UseG1GC"],
  "argFilePath": null,
  "mainClass": "net.minecraft.client.main.Main",
  "gameArgs": ["--username", "<redacted>"],
  "classpathSha256": "…",
  "env": { "LD_LIBRARY_PATH": "<internal native dirs only>" },
  "compatibilityFindings": []
}
```
注意：Windows 式 `LD_LIBRARY_PATH` 与 bionic loader 命名空间、上游 `JREUtils` 内部路径注入必须在 T-13/T-17 实测确认；启动器自有环境变量不覆盖 Android 系统必需 linker 变量。
