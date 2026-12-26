# `system-access` — System Access Layer（普通 / ADB / Root）

当前状态：仅设计契约，未实现真机 ADB/Root 通道（计划第六阶段）。

## 职责
- 提供三个**独立检测、独立授权、独立关闭/撤销**的通道：普通权限（默认，永远可用）、ADB 通道、Root 通道（仅用户显式触发 `su` 后启用，关闭后不再请求）。
- **普通权限保证**：Vulkan 游戏运行、超分/帧生成算法与基础性能监控（FPS、帧时间、堆、RSS、电池温度/估算电流等）在没有任何 ADB/Root 时完整可用。
- 硬件监控与 `TelemetryProvider`：动态发现 `/sys/devices/system/cpu/cpufreq/policy*`（读 `related_cpus`/`affected_cpus` 与频率范围）、`thermal_zone*/type`、devfreq GPU 节点、`/proc/meminfo`、ZRAM、`/proc/pressure/memory`、进程 `/proc/<pid>/stat`（正确处理含空格/括号的 comm 字段）。
- SoC 后端适配：`QualcommBackend`、`MediaTekBackend`、`SamsungBackend`、`GoogleTensorBackend`、`GenericBackend`。
- 调频事务七步门禁：节点存在 → 通道与写权限 → 参数范围校验 → 首次写前原子持久化原值快照 → 退出精确恢复并回读校验 → SIGKILL/异常退出后下次启动 journal 回滚（结合设备指纹与 kernel btime 判断）→ **绝对尊重并保留厂商温控**。

## 硬红线
- **严禁写死单一 sysfs 路径**（如固定 `thermal_zone0`）；**严禁**把 UI/插件/Agent 字符串拼进 `sh -c`（参数枚举白名单）。
- 底层写执行器硬编码拒绝路径含 `thermal`、`trip_point`、`thermal_daemon` 等敏感目标；不停止 thermal 服务、不绕过热保护（与 `libadrenotools_set_turbo` 官方热约束声明一致）。
- 详细设计：[`docs/security/SYSTEM_ACCESS_AND_SECURITY_MODEL.md`](../docs/security/SYSTEM_ACCESS_AND_SECURITY_MODEL.md)、`REQ-SYS-01..04`。
