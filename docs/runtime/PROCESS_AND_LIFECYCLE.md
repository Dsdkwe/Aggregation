# 进程模型与生命周期设计（模式 A / 模式 B）

状态：第一阶段架构契约（未构建 Android APK）。关联：`REQ-LC-01..06`、ADR-0002、ADR-0003。

## 1. 进程角色与边界

| 进程（`android:process`） | 常驻内容 | 寿命与权限原则 | 禁止事项 |
| --- | --- | --- | --- |
| 默认进程 `:launcher` | Flutter `MainActivity`、UI 状态订阅、下载/安装队列协调、可选 Agent API 服务 | 模式 A 下进入游戏稳定后可销毁主 Activity；进程可被系统回收而不影响游戏 | 不在主进程内启动游戏 JVM；不持有驱动 hook 状态 |
| `:game` | 游戏原生容器 Activity（SurfaceView/TextureView + GLFW/SDL 桥）、`GameSessionService`（同进程 FGS）、`RuntimeSessionController`、JVM 宿主、原生游戏内悬浮层 | 前台优先级；一次进程生命只运行一个游戏 JVM；退出后进程销毁重建 | 不跨会话复用已运行过 `JLI_Launch` 的进程；不依赖主 UI 存活才能渲染 |
| `:probe` | 一次性 Vulkan/驱动/GC/ELF 动态探针 | **普通 App UID**，`exported="false"`，由主进程或 `:game` 通过受控 Intent/绑定拉起，超时强杀 | **禁止 `isolatedProcess="true"`**：isolated UID 无法读取应用私有驱动 `.so` 且 SELinux 更严 |
| `:tooljvm` | Forge/Fabric/NeoForge/Quilt 无界面安装器 JVM | 与 `:game` 不强杀互斥；按实例目录获取 `FileChannel.lock`（跨进程 OS 文件锁） | 不在安装器进程内运行游戏；不对正在游戏的同一实例并发改写 |

> 为什么 `GameSessionService` 放在 `:game` 而不是主进程？若 FGS 在主进程而游戏在 `:game`，模式 A 销毁主 UI 后主进程仍须为一个空壳 FGS 保活，系统回收主进程还会误触发游戏会话的“假存活/假死亡”判断。FGS 与权威会话状态机同在 `:game`，进程生死与游戏会话严格一致。

## 2. 生命周期双模式（正交于 Activity 可见性）

模式 A/B 是**主 UI 资源策略**，不是两套游戏运行时：

```text
                  启动请求（幂等 launchId）
                            │
                            ▼
                    PREPARING（锁/快照/参数）
                            │ 启动 :game + FGS
                            ▼
                    JVM_BOOTING ──失败/超时──► FAILED（保留诊断与快照）
                            │ JLI_Launch 返回主线程运行
                            ▼
                    WINDOW_CREATED ──超时──► FAILED_TIMEOUT
                            │ 首帧信号 + 稳定观察窗（默认 30s）
                            ▼
        ┌────────────────── RUNNING ──────────────────┐
        │ 模式 A：主 UI finishAndRemoveTask          │ 模式 B：主 UI 退后台保留
        │ :game 渲染 + FGS + 会话管理 + 原生悬浮窗继续 │ UI 订阅 Binder 状态流
        └──────────────────┬──────────────────────────┘
                           │ 用户主动退出 / JVM 正常结束 / native crash / 系统强杀
                           ▼
              STOPPING / EXITED / CRASHED（落盘退出原因与日志尾部）
```

### 模式 A 规则
- 只有在 `FIRST_FRAME_RENDERED` 之后才执行 UI 释放（避免黑屏时把 UI 也关掉导致用户无从感知失败）。
- 默认调用 `finishAndRemoveTask()` 销毁主 UI Activity 并释放 Flutter 引擎渲染资源；不主动 `killProcess` 主进程（若主进程无其他任务，系统自行回收即可）。可在设置中开启“模式 A 同时结束主进程”作为极端省电选项。
- 重开启动器：主进程查询 `:game` 的 `IGameSessionService` 绑定或读取会话目录中未过期的心跳租约文件（含 `pid`、`startTime`、进程 `startTime`  jiffies 防 PID 复用误判），5 秒内完成重连。

### 模式 B 规则
- 主 Activity 退后台，停止不必要的 UI 动画与预览渲染；保留低频状态订阅（可配置采样周期 1s/5s）。
- 主进程被系统杀死时 `:game` 不受影响；重开 UI 后从 `:game` 拉取增量状态快照。

## 3. IPC 契约与可靠性

- 传输：本地 Binder/AIDL（同 UID 进程间）或 `LocalSocket`；所有请求带 `protocolVersion`、`sessionId`、`requestId` 和 8 字节随机会话 nonce。
- 校验：Binder 侧通过 `Binder.getCallingUid()` 校验与本 App UID 一致（不依赖包名自报）；非导出组件（`android:exported="false"`）+ 进程内 `Signature` 权限双重保护。
- **大数据不走 Binder 事务**：`LaunchPlan`（classpath、JVM 参数、Mod 列表、图形四轴配置）写入实例私有目录的不可变 JSON 文件 `<files>/sessions/<launchId>/launch-plan.json`（`.tmp` + `fsync` + rename），IPC 只传文件路径与 SHA-256，防 `TransactionTooLargeException`。
- **幂等**：`launchId` 由调用方生成 UUID；服务端以 `launchId` 去重，重复投递返回既有会话句柄，绝不启动第二个 JVM。
- **IPC 断开 ≠ 游戏退出**：主进程断连后 `:game` 继续运行；客户端重连先执行 `getSessionSnapshot()` 再订阅事件流（先快照后订阅，防漏掉状态迁移）。
- 停止语义：`requestGracefulStop()` → 先通知游戏内保存/关闭（若有）→ 超时（如 20s）后中断/结束 JVM → 仍不退出最后销毁 `:game` 进程；每次状态变化都返回真实退出码或信号（`WIFSIGNALED` 解码，如 `SIGKILL(9)`）。

## 4. 异常终止识别与崩溃证据包

Android 杀后台进程通常不给 Java 回调，因此不能只靠 `Service.onDestroy`：
1. `:game` 每 2s 原子更新 `<files>/sessions/<launchId>/heartbeat.json`（`pid`、进程启动 jiffies、`lastHeartbeatMs`、状态）。
2. 主进程重连时比对：`/proc/<pid>/stat` 第 22 项 starttime 是否一致、Binder 是否存活、`ApplicationExitInfo`（API 30+）记录的 `REASON_CRASH_NATIVE` / `REASON_SIGNALED` / `REASON_LOW_MEMORY` / `REASON_USER_REQUESTED`。
3. 若发现“上次标记 RUNNING 但进程已不存在”，状态置为 `TERMINATED_EXTERNALLY`，UI 显示“游戏已终止（可能为系统内存回收或 native 崩溃）”，**绝不**保留“运行中”僵尸状态，也**绝不**未经确认自动重进旧世界。
4. 崩溃诊断包（导出 ZIP）：`launch-plan.json`（脱敏账号 token）、最后 256KB `latest.log`、JVM fatal error log（`hs_err_pid*.log`，若生成）、驱动/图形快照、设备与页大小信息、退出码/tombstone 摘要。导出前扫描并替换 `accessToken`、`clientToken`、邮箱与 OAuth code。

## 5. 前台服务与 OEM 保活诚实边界

- FGS 在游戏 Activity 仍处于前台时立即启动（满足 Android 12+ 后台启动限制）；`startForeground` 类型在 API 34+ 声明 `specialUse`（并在 manifest 写明用途属性），目标上架应用商店前复核当时政策。
- 通知提供“返回游戏”和“停止游戏”（带防误触二次确认或长按）两个 action；`START_NOT_STICKY`——服务被系统杀掉后不自动拉起一个失去游戏画面上下文的空壳 JVM。
- 不承诺永久保活。国产 ROM 省电策略、锁屏 10/30 分钟存活率属于 T-12 真机必测项；引导用户加入电池优化白名单仅为可选优化，失败不阻断游戏运行。

## 6. 会话内服务协作

`RuntimeSessionController` 在 `:game` 内协调：
- `RuntimeManager`：持有当前会话状态机与 `LaunchPlan` 快照；
- `jvm-engine`：通过 JNI 封装 `JLI_Launch`（参考上游清理信号处理器经验，需 T-13 真机验证 Java 25 信号链）；
- `graphics-engine` / `driver-manager`：启动前已完成 `:probe` 验证与驱动快照写入；`:game` 早期 native 代码回传 `driverLoadState` 与实际后端；
- `system-access`：若实例开启了已授权的调频配置，注册会话退出/进程死亡恢复钩子（看门狗文件兜底）；
- 原生悬浮层：直接挂在游戏窗口 decorView 或独立子 View 上，不依赖 Flutter 通道渲染。
