# `jvm-engine` — JVM Runtime Manager（9 个子管理器）

当前状态：第一阶段设计契约 + GC 探针本机 PoC（`tests/phase1/jvm_probe`，在本机 JDK 20 验证 G1/Parallel/ZGC 与 `-XX:+ZGenerational` 拒绝）。Android Bionic 上的 HotSpot JRE 8/17/21/25 与 ZGC 为 `[待验证-真机]`。

## 九个子管理器（必须全部保留）
1. **Runtime Manager**：JRE 8/17/21/25 导入、校验、`release` 与 ELF ABI 识别、实例默认/覆盖 JRE 绑定、缓存能力探针结果。
2. **Memory Manager**：综合 `MemAvailable`、Android `ActivityManager.MemoryInfo`、cgroup `memory.max/current` 与 native/图形保留区计算 `heapMaxRecommended` 与 `MaxDirectMemorySize` 建议；超配预警而非只看 Xmx。
3. **GC Manager**：G1 / Parallel / ZGC / 分代 ZGC 候选参数生成与**二进制探针实测**（列表传参 + `-Xlog:gc:stdout -version` + 退出码 0 + 收集器标识校验 + 超时）。ZGC 探针未过则 UI 禁用；JDK 21 与 JDK 23/24/25 分代 ZGC 参数严格按版本区分。
4. **JIT Manager**：分层编译保护、编译线程预算保守钳制、代码缓存按需调整（必须附基准）、AppCDS 索引规划（按 `libjvm SHA-256 + classpath SHA-256` 失效，标明自定义 ClassLoader 类限制）。
5. **Thread Scheduler**：仅管理启动器自身后台守护 Java 线程优先级；默认不改系统 `nice` 或游戏/GC/JIT 线程优先级。
6. **Class Loader**：领域 classpath/模块路径/`--add-opens` 参数规划（不重写 `java.lang.ClassLoader`），保护 Forge LaunchWrapper / Fabric Knot / NeoForge ModuleLayer 加载规则与超长参数 `@argfile` 方案。
7. **Runtime Lifecycle Manager**：环境准备→native 预载→JLI_Launch→窗口→首帧→标题→游戏内各阶段状态与超时管理。
8. **Runtime Monitor**：低开销 MXBean 采集堆/GC/线程 + 进程 RSS/PSS（不开远程 JMX 端口）。
9. **JVM Compatibility Checker**：JRE 与 MC/Loader 匹配、参数冲突合并与白黑名单、老 Forge `--add-opens` 规则补齐、Mod jar 内 glibc `.so`（`DT_NEEDED` 含 `libc.so.6`）静态识别预警。

## 边界与依赖
- 被 `runtime-manager` 调用，产出 `JavaLaunchSpec`；不直接启动 Android Activity。
- 动态探针进程由 `runtime-manager` 的 `:probe`/`:tooljvm` 基础设施提供普通 App UID 环境。
- 设计详见：[`docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md`](../docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md)、`REQ-JVM-01..11`。
