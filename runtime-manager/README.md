# `runtime-manager` — 会话生命周期、进程编排与原生游戏容器

当前状态：第一阶段契约文档已完成（`docs/runtime/`），未生成 Android 模块代码。

## 核心职责
- 维护 `:launcher`、`:game`（游戏 Activity + 同进程 `GameSessionService` FGS + `RuntimeSessionController`）、`:probe`（普通 App UID、非 isolated）、`:tooljvm`（ModLoader 无界面安装器）四种进程拓扑。
- 模式 A（首帧稳定后释放主 UI）与模式 B（后台保留主 UI 监控）的切换；重开启动器时重连既有 `:game` 会话（PID + 进程启动 jiffies 校验防 PID 复用）。
- `LaunchPlan` 不可变 JSON 落盘 + IPC 传路径与 SHA-256（避免 Binder `TransactionTooLargeException`）；`launchId` 幂等去重；会话状态机、心跳租约与崩溃证据包（导出前脱敏 Token）。
- 原生游戏内悬浮窗宿主（性能 HUD、快捷设置）与原生输入管线入口（复用上游成熟触控/键鼠映射，输入事件不走 Flutter MethodChannel），以及 Bongo Cat / 指针插件的覆盖层挂载点。
- 实例文件锁（`FileChannel.lock`）：同一实例同时只能有一个安装/改写或启动写配置事务，安装器进程与游戏进程之间不做全局强杀互斥。

## 对外契约（草案接口）
- `startSession(launchRequest, launchId): SessionHandle`
- `attachSession(sessionId): SessionSnapshot + Flow<SessionEvent>`
- `setUiMode(mode: UI_RELEASE | BACKGROUND_RETAINED)`（注意：模式切换只改变 UI 策略，不影响 `:game` 存活）
- `requestGracefulStop(sessionId)` / `requestEmergencyStop(sessionId)`
- 游戏内原生覆盖层注册接口（供插件 SPI 调用，经 `plugin-manager` 权限门禁）

## 非职责与边界
- 不直接决定 GC/JVM 参数细节（委托 `jvm-engine`）；不决定具体图形后端候选排序（委托 `graphics-engine`）；不解析驱动 ELF（委托 `driver-manager`）。
- **绝不承诺 Service 永久保活**：进程被 OEM 杀死时记录并上报真实终止状态，默认不自动重进旧世界。
- 详细设计：[`docs/runtime/PROCESS_AND_LIFECYCLE.md`](../docs/runtime/PROCESS_AND_LIFECYCLE.md)、[`docs/runtime/OVERLAY_AND_INPUT_EXTENSIONS.md`](../docs/runtime/OVERLAY_AND_INPUT_EXTENSIONS.md)。
