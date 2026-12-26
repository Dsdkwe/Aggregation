# 十阶段路线图与验收门禁（Phased Roadmap）

依据总纲第十六节。核心原则：**阶段门禁未满足，不把后续复杂功能标记为正式开发完成**；允许在不影响前置门禁的前提下做只读调研或隔离 spike。

| 阶段 | 主题 | 核心交付物 | 测试标准与完成条件（Exit Gate） |
| --- | --- | --- | --- |
| **第一阶段** | 项目调查、技术验证、架构设计 | 六项核心输出文档；模块边界与 ADR；工具链基线；`:game` 生命周期、JRE/GC/ZGC、驱动/Vulkan、安全区、下载、安装器真机 Spike 报告；发起人关键决策确认 | 六项文档齐；`tests/run_phase1_tests.sh` 通过；T-12~T-15 在至少 1 台真实 Android 设备上完成并有原始日志；H1/H2/H3 假设有结论；发起人确认 MVP 范围与许可证；无“未验证写成已实现”项 |
| **第二阶段** | 启动器基础功能和运行时重构 | Flutter 新版基础 UI（实例/设置/下载/驱动占位）；独立 `:game` 进程宿主与 `GameSessionService`；Binder IPC 与 `LaunchPlan` 防腐层；JRE 8/17/21/25 按需下载与管理；合规复用/接入 FCLCore 下载与版本解析；Forge/Fabric/NeoForge/Quilt 安装器接入 `:tooljvm`；模式 A/B 与异常恢复 | 真机完成“正版登录→下载 1.20.1 与最新版→安装 Fabric 与 Forge→进主菜单→进入单人世界→退出/重开”全链路；连续 20 次启停无僵尸 JVM；模式 A 销毁主 UI 10 分钟游戏继续且重开 UI 能重连；整合包“非关键缺失=待修复、关键缺失=阻断”测试全过；F3 安全边距真机实时目视通过；基础 APK 与第三方许可证扫描通过 |
| **第三阶段** | JVM Runtime Manager | 9 个子管理器全部落地（Runtime/Memory/GC/JIT/ThreadScheduler/ClassLoader/Lifecycle/Monitor/CompatibilityChecker）；能力探针服务化；堆内存预算与 OOM 风险预警；参数冲突检查与兼容护栏；低风险类加载优化与 CDS 实验开关 | G1/Parallel 全运行时稳定；ZGC 仅在探针通过的设备/JRE 显示；压测显示默认预算下堆外 OOM/LMK 杀进程率不高于基线；Forge/Fabric/NeoForge/Quilt 回归矩阵无因参数注入新增的启动失败；每项默认优化附前后基准报告（启动时间、P99 帧、RSS） |
| **第四阶段** | Graphics Runtime Manager 与 Vulkan | 四轴图形模型完整实现；每实例图形配置；四模式（Native OpenGL、官方 Native Vulkan Passthrough、GL→Vulkan Zink、可插拔 Driver Backend）路由；四策略（AUTO/Vulkan 优先/OpenGL 优先/强制）与回退链；VulkanEngine 十个组件（探测平面与自有呈现平面清晰分层） | 能力检测覆盖扩展、Features、Surface 支持与真实初始化（不看版本号猜）；官方 Vulkan 后端在支持机型与不支持机型分别正确走通/回退 OpenGL，并显示实际后端；FCL 早期窗口/gralloc 冲突规则生效；至少 3 类 OpenGL 后端在 MC 多版本矩阵冒烟通过；回退原因 UI 可见且快照可还原 |
| **第五阶段** | 驱动管理和兼容性检测 | Driver Manager 完整流程：导入、版本、ABI/16KB/ELF 依赖、SHA-256、实例绑定、自动识别、启动前快照、隔离探针实际加载验证、失败回滚；内置系统驱动 + Turnip；开放内部 Driver Backend SPI（第三方 SPI 文档草案） | 驱动绑定/回滚故障注入测试 100% 通过（模拟 dlopen 失败、0 物理设备、崩溃、超时、首次启动失败自动切回系统驱动）；在 4KB 与 16KB 设备分别验证对齐拦截逻辑；`driverUUID/vendorID` 实际驱动核验通过；Mali/PanVK 只做明确白名单实验入口，UI 无通用承诺；内部 SPI 契约测试通过 |
| **第六阶段** | 性能监控、ADB、Root | System Access Layer（普通/ADB/Root 独立授权开关）；Qualcomm/MediaTek/Samsung/Tensor/Generic 后端；sysfs 动态发现与 PSI/RAM/ZRAM/GPU/温度监控；调频七步门禁、原值快照、退出/异常回滚；安全模式恢复 | 无 ADB/无 Root 下 Vulkan、基础图形增强路径与核心 FPS/帧时间/内存监控可用；sysfs 遍历不硬编码路径（模拟多 policy/多 thermal_zone 单测）；模拟 `kill -9` 后调频原值恢复验证通过；任何绕过温控尝试均被代码拒绝并有审计；调频异常不影响设备重启后系统设置 |
| **第七阶段** | 超分和帧生成 A/B 双模式 | `UpscaleEngine` 与 `FrameGenEngine` 独立接口；A 模式管线适配 SPI 与首批管线适配器；B 模式进程内离屏/捕获级增强路径；分辨率缩放→空间超分→（验证后）时间超分→帧生成阶梯交付 | 先空间后时间逐项过门禁；渲染 FPS 与显示输出 FPS 分列且真实；输入延迟、功耗、温度、帧时间与伪影有实测对照；无运动矢量时禁用运动矢量插帧标称；B 模式明确权限/兼容性提示且开启失败可秒关回直接显示；超分/帧生成均不依赖 ADB/Root 普通模式即可工作 |
| **第八阶段** | 插件市场和扩展功能 | GitHub 插件市场索引与客户端；完整 Manifest、Ed25519、SHA-256、权限确认、VPL（APK native）集成、依赖检查、更新/卸载/故障回滚；驱动/渲染/超分/帧生成/LWJGL 补丁/Mod 兼容扩展类型；Bongo Cat 与鼠标指针插件（含 CUR/ANI 有界解析器） | 无签名/篡改/越权插件 100% 拒绝；APK native 插件加载前复查通过；插件安装新版本崩溃后自动回滚旧版；Bongo Cat 事件监听不影响游戏输入延迟（A/B 输入延迟差在误差内）且可独立开关；指针插件明确区分系统 `PointerIcon` 与游戏内部光标；Axiom 等专有模组零重分发 |
| **第九阶段** | AI Agent | 本地 HTTP/WebSocket 服务与全部规定端点；仅 localhost、随机 Token、按 Agent 独立 scope、危险操作 UI 确认、随时撤销/断连、审计日志、无任意文件访问 | 非 loopback 连接失败；Token 随机性/权限测试通过；跨 Agent 越权访问拒绝；无用户确认时 launch/select driver/install plugin 全部不执行（超时返回 pending/rejected）；恶意构造路径/实例 ID 无法越出实例根目录；日志与 WebSocket 推送不含明文 Token |
| **第十阶段** | 全面测试、稳定性优化和 UI 视觉升级 | 全量兼容性矩阵报告（MC 多版本 × Forge/Fabric/NeoForge/Quilt × 代表 Mod 组合）；≥2h 长稳 soak 与功耗/热曲线基线；UI 视觉打磨、无障碍与多语言完善；可选液态玻璃主题（性能分档自动降级） | `REQ-TST-01/02` 全指标采集完整；测试矩阵无未解释 P0/P1 回归；长时 soak 无内存单调泄漏失控与崩溃潮；玻璃主题在基准低端机开启后 UI P95 帧耗时超预算时自动降级且交互逻辑不变；发布包通过全部许可证/NOTICE/商标/§7 检查 |

---

## 里程碑时间编排建议（非承诺日期，按验证驱动）

不要给未经真机验证的项目承诺固定周数。采用“门禁里程碑”方式：

- **M0（架构基线）** = 第一阶段文档与 PoC 完成（本次已交付大部分，待你决策 + 真机 Spike）。
- **M1（真机骨架打通）** = 第二阶段前期：空游戏循环在 `:game` 中支持模式 A/B + 安全区，再接入第一个真实 MC 版本。
- **M2（可玩 MVP）** = 第二～五阶段主干合并：原版/Forge/Fabric/NeoForge/Quilt 核心矩阵跑通、图形回退与驱动回滚可用。
- **M3（性能与系统控制）** = 第三、六阶段深化：GC/内存调优有基准、监控与可选 ADB/Root 安全策略可用。
- **M4（增强与生态）** = 第七～九阶段：超分帧生成先空间后时间、插件市场与 Bongo Cat/指针、本地 AI Agent。
- **M5（发布质量）** = 第十阶段：全兼容矩阵与长稳报告、主题视觉升级、发布合规审计。
