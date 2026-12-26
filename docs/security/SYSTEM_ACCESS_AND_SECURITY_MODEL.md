# System Access Layer 与系统安全模型

状态：架构契约，未在真机执行 ADB/Root 调频。关联 `REQ-SYS-01..04`、总纲第十节、风险 R-14。

## 1. 三种授权通道独立存在、互不为前置

| 通道 | 检测方式 | 授权交互 | 关闭/撤销 | 默认可做 | 不可做 |
| --- | --- | --- | --- | --- | --- |
| **普通权限 `Normal`** | 无需检测，始终存在 | 无特殊弹窗（系统权限按 Android 标准流程） | 关闭设置中的采集开关 | **Vulkan 游戏与探针、图形增强（超分/帧生成算法）、基础性能监控**（FPS、帧时间、Java 堆、进程 RSS/PSS、`/proc/meminfo`、电池温度与系统电量 API）、可读 sysfs 节点 | 写受限 cpufreq/devfreq 节点、读取受限进程/内核节点 |
| **ADB 授权 `Adb`** | 检查配对/连接状态与 shell UID（2000）能力；支持本机无线调试配对桥或电脑 ADB 桥接（具体选型 T-11/T-19 核许可证） | 用户明确发起配对/连接，显示当前 ADB 身份与到期状态 | 一键断开桥接、清除会话凭证；系统侧撤销调试授权后自动失效 | 读取普通 UID 读不到的 sysfs/频率节点；在用户确认后写白名单内 cpufreq governor/min/max | 不得借此绕过 Android 应用沙箱读取账号凭据、不得静默拉起常驻 root shell、不得修改温控 |
| **Root 授权 `Root`** | 用户主动触发 `su -c id` 检测退出码与 uid=0；无则显示“未获取 Root（不影响游戏运行）” | 明确按钮触发 Magisk/KernelSU/APatch 系统弹窗；记录授权状态 | 一键关闭本启动器的 Root 通道（之后所有命令改走普通/ADB 通道，不再调用 `su`） | 与 ADB 类似但受 SELinux/Root 实现约束；执行前仍需完整七步门禁 | 绕过热保护、改 boot/vendor 分区持久超频、破坏 SafetyNet/Play Integrity 绕过声明（项目不承诺此用途） |

底线：**普通权限下游戏、Vulkan、图形增强与基础监控 100% 必须可用**。ADB/Root 只扩展读取深度与有限的调度/频率调整能力，不是图形功能解锁钥匙。

## 2. sysfs 动态发现（禁止写死节点路径）

`SysfsDiscovery` 与厂商后端规则（`QualcommBackend`、`MediaTekBackend`、`SamsungBackend`、`GoogleTensorBackend`、`GenericBackend`）配合：

- **CPU cpufreq policy**：遍历 `/sys/devices/system/cpu/cpufreq/policy*`（用 `DirectoryStream`/`File.listFiles` 匹配正则 `policy\d+`），读取：
  - `related_cpus` 或 `affected_cpus`（解析空格分隔整数列表）；
  - `cpuinfo_min_freq`、`cpuinfo_max_freq`、`scaling_min_freq`、`scaling_max_freq`、`scaling_cur_freq`、`scaling_governor`、`scaling_available_governors`、`scaling_available_frequencies`。
  - 不能把 `policy0` 当作“小核”、把 `policy6` 当作“大核”写死——异构大小核拓扑因 SoC 而异，通过 `cpuinfo_max_freq` 排序或 `cpu_capacity`（若可读）聚类大小核，且部分核离线时文件会短暂 ENOENT，读取异常返回 `Optional.empty()` 而非抛崩溃。
- **热区温度**：遍历 `/sys/class/thermal/thermal_zone*` 读 `type`（如 `cpu-therm`、`soc-thermal`、`battery`、`gpu-therm`），按 `type` 关键词匹配，禁止假定 `thermal_zone0` 一定是 CPU。温度值单位通常是毫摄氏度，做合理性校验（如 `<0` 或 `>150000` 视为异常读数并标不可用）。
- **GPU 频率与负载**：优先 `/sys/class/devfreq/` 下匹配 GPU 特征目录（按 `name` 文件含 `gpu`/`kgsl`/`mali`/`panthor` 等，或厂商特定路径规则库）；不可读时标 `UNAVAILABLE`。
- **ZRAM / Swap / 内存压力 / OOM / 调度**：
  - `/proc/meminfo`（`SwapTotal`、`SwapFree`、`MemAvailable`）；`/sys/block/zram0/mm_stat`（若存在且可读，解析 swap 压缩统计）；
  - `/proc/pressure/memory`（PSI `some avg10=...` 与 `full avg10=...`，内核未启用 PSI 或 SELinux 拒绝时容忍）；
  - `/proc/<gamePid>/oom_score_adj`（普通权限读自己进程可读）、`/proc/<pid>/stat` 线程与进程状态（解析时**注意 comm 字段可含空格和括号**：从最后一个 `)` 后分割字段，不能简单按空格 split 固定下标）。

## 3. 调频安全七步门禁（每次写操作强制走事务）

`FrequencyController.applyProfile(profile)` 是一个**事务对象** `FrequencyTransaction`，绝不暴露“裸写 sysfs”公共函数给上层 UI 或插件：

1. **检查节点存在性**：`Files.exists` 且是常规可写控制文件，拒绝符号链接指向非预期目录（canonical path 必须落在已发现的 `/sys/devices/system/cpu/cpufreq/` 或 `/sys/class/devfreq/` 白名单前缀内）。
2. **检查权限与通道仍有效**：`canWrite` 检查 + 用 ADB/Root 时确认会话授权 token 未过期、通道开关仍为开启；拒绝在无权限时循环重试弹 su。
3. **检查目标值合法范围**：
   - governor 必须在 `scaling_available_governors` 列出的集合内（白名单值匹配，如 `performance`/`schedutil`/`ondemand` 视设备支持而定）；
   - 频率值必须为整数且在 `[cpuinfo_min_freq, cpuinfo_max_freq]` 内；若 `scaling_available_frequencies` 非空，优先要求目标值是列表中的档位（或落在 min..max 且内核支持任意值的 governor 允许，保守默认只允许列表档位）；min > max 直接拒绝。
4. **首次修改前原子保存原值快照**：持久化 `sysfs-restore-journal.json`（包含 `deviceFingerprint`、通道类型、`entries: [{path, originalValue, expectedAppliedValue}]`、创建时间、会话 `sessionId`）。用 `.tmp` + `fsync` + rename 原子写；**所有待写节点的原值全部落盘成功后才写第一个 sysfs 节点**。
5. **退出游戏按原值精确恢复并校验**：正常退出、`onTaskRemoved`（若回调）、会话结束信号触发 `restoreAll()`：对每个节点写回 `originalValue`，回读后比对是否一致；恢复失败记录重试（如最多 3 次，间隔 1s）并在 UI 高亮提醒。
6. **异常退出回滚（SIGKILL / 断电后重启）**：因为 `kill -9` 无法执行 Java 回调，做两层兜底：
   - 启动器每次启动（主进程初始化与 `system-access` 初始化时）检查 `sysfs-restore-journal.json` 是否存在未完成标记：若存在且对应 `sessionId` 的 `:game` 进程已死亡，则通过仍授权的 ADB/Root 通道立即按快照恢复原值（快照绑定 `Build.FINGERPRINT` 且校验内核启动时间 `btime`：如果手机整台重启过，内核 cpufreq 已复位为默认值，跳过盲目写入但仍归档旧快照）；
   - ADB/Root 可用时可选轻量守护脚本陷阱（`trap` EXIT/TERM/INT；明确说明 `SIGKILL` 不可捕获，所以**持久 journal 启动回滚才是最终防线**，不吹嘘 shell trap 能防 SIGKILL）。
7. **尊重并保留厂商温控（绝对红线）**：
   - 代码层面建立 `FORBIDDEN_PATH_PATTERNS`：路径或节点名含 `thermal`、`tz`、`trip_point`、`temp_target`、`thermal_daemon`、`mitigation`、`pmic-therm` 等一律硬拒绝（抛 `ThermalBypassForbiddenException`），且该拦截器在底层 `FileWriter`/`CommandExecutor` 写函数内部实现，UI/插件/Agent 都绕不过；
   - **禁止**停止/禁用 thermal HAL 或 `thermal-engine` 服务、**禁止**写 `/proc/sys/kernel/...` 关闭内核热保护、**禁止**修改 `trip_point_*_temp`；
   - 即使 `performance` governor 会被内核 thermal throttling 压制也属正常安全行为，不尝试覆盖。插件申请 `system:modify_perf` 时 UI 明示“不会改变厂商温控保护”。

## 4. 命令执行安全（防 Shell 注入）

- 普通模式：优先用 Java NIO `Files` 直接读写（受 SELinux 与文件权限约束），不走 shell。
- ADB/Root 模式：命令通过**参数模板枚举**生成，不接受自由字符串：
  - 参数类型白名单：governor 取 `^[a-z0-9_]+$` 且在可用 governor 集合内；频率取整数 `Long` 且在合法范围；路径取已由 `SysfsDiscovery` 发现的 canonical path（校验匹配 `^/sys/(devices/system/cpu/cpufreq|class/devfreq)/[A-Za-z0-9._/-]+$` 且不含空格、`;`、`$`、反引号、换行）；
  - 禁止把 UI 输入、Manifest 字符串或 Agent 请求文本直接拼进 `sh -c "..."`。Root 命令逐条记录审计日志（不记录与 root 无关的账号 token）。

## 5. 验收测试要点（T-11 后真机执行）
- 模拟写一半被 `kill -9`：验证下次启动 journal 回滚后所有节点原值逐字节恢复；
- 伪造 `thermal_zone0/trip_point_0_temp` 写请求：在底层执行器断言被拒绝且目标文件 mtime 不变；
- 普通权限下关闭 ADB 与 Root 开关：验证游戏启动、Vulkan 探测、超分算法入口、FPS/内存监控全部正常，仅调频按钮显示“需要 ADB/Root 授权（可选）”。
