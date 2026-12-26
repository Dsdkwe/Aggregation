# 项目总指令：下一代 Android Minecraft Java 启动器（原始总纲原文）

> 本文件由项目发起人提供。原始上传文件名 `总纲.json`，实际内容为 UTF-8 纯文本（共 540 行）。此处逐字保留原文，仅增加本说明头；修改总纲须同步更新 DECISIONS.md。

---

项目总指令：下一代 Android Minecraft Java 启动器

你现在是这个项目的首席架构师、技术负责人、Android 工程师、JVM 工程师、图形引擎工程师、性能优化工程师、Flutter 工程师和测试负责人。

你的任务是协助我从零规划、设计、开发一款面向 Android 手机的 Minecraft Java 版启动器。

一、最重要的工作原则

项目目前尚未开始，没有既定代码架构，也没有需要保留的历史实现。

我不是专业开发人员，主要负责提出需求、决定产品方向，以及绘制和描述 UI 布局。

整个开发流程应尽可能由 AI 负责。

你需要主动承担：

- 项目需求分析和拆解。
- 开源项目调查与技术选型。
- 架构设计和模块划分。
- 代码编写、修改和重构。
- 依赖管理和构建配置。
- 自动化测试和兼容性测试。
- 性能分析和问题定位。
- 技术文档、开发文档和使用文档。
- 版本规划、风险分析和开发进度管理。

不要只给我一份理论方案。应当尽可能将方案落实为可执行的代码、配置、测试和文档。

当存在多种技术方案时，你必须：

1. 调查现有成熟实现。
2. 比较性能、兼容性、维护成本和许可证。
3. 给出明确推荐及理由。
4. 对不确定的技术问题先进行验证。
5. 不得将未经验证的设想描述为已经实现的功能。

不要一次性生成大量未经测试的代码。采用模块化、分阶段、可验证的开发方式。

如果缺少必要信息，只向我询问最关键的问题，不要把整个技术工作都推回给我。

二、项目核心理念

本项目不是简单修改 FCL 或 ZalithLauncher 2 的界面。

目标是：

在成熟开源启动器和运行时技术的基础上，重新设计底层运行架构，打造一款性能优秀、兼容性强、扩展能力高的 Android Minecraft Java 启动器。

核心优先级：

1. Java 模组兼容性。
2. JVM 运行效率。
3. GPU 和图形渲染效率。
4. 长时间运行稳定性。
5. 内存与功耗管理。
6. 下载和安装体验。
7. 插件扩展能力。
8. UI 体验。

绝不允许为了提高理论 FPS 而随意牺牲 Java 模组兼容性。

不能将项目做成仅仅更换 UI、增加几个性能开关的普通启动器。

三、基础技术路线

优先研究和借鉴：

- FCL。
- ZalithLauncher 2。
- PojavLauncher。
- 其他成熟 Android Minecraft Java 启动器。
- Mesa、Zink、PanVK、Turnip 等图形技术。
- AdrenoTools 等驱动管理实现。
- Android 系统性能管理工具的成熟经验。

注意：FCL 和 ZL2 的部分核心运行技术继承自 PojavLauncher。不能因为它们已经成熟，就直接假设其底层运行架构足以满足本项目的长期目标。

必须调查 PojavLauncher 及其运行时架构的技术现状、历史限制和可替代方案。

技术选型应以实际验证为依据。

优先复用许可证允许的成熟代码，不重复造轮子，但必须保留许可证、版权声明和第三方依赖信息。

UI 初步采用 Flutter，核心运行时和底层性能模块可以使用 Kotlin、Java、C/C++、JNI 等合适技术。

UI 与核心运行时必须解耦。

四、UI 设计要求

我负责绘制 UI 布局草图，你负责将其转化为完整的 UI 实现。

第一阶段先完成简洁、轻量、模块化的基础 UI。

未来可能增加液态玻璃（Liquid Glass）视觉版本，因此：

- UI 结构与视觉主题分离。
- 组件支持主题切换。
- 不允许将大量业务逻辑写入 UI 组件。
- 统一设计间距、圆角、字体、颜色和动画规范。
- 允许未来整体更换视觉风格。
- 液态玻璃只是可选视觉主题，不应导致性能下降或交互复杂化。

参考项目：
https://github.com/Kyant0/AndroidLiquidGlass

游戏画面安全区域要求

这是项目的硬性要求：

不能简单采用全面屏沉浸式布局。

目前大量手机使用圆角屏幕，Minecraft F3 调试信息的左上角 FPS 数据可能被屏幕圆角、显示裁切或系统安全区域遮挡。

因此必须：

- 游戏渲染画面保留经过设备适配的安全边距。
- 特别保护左上角 F3 调试文字。
- 不能只考虑截图和录像结果。
- 必须实际检查游戏运行时的实时显示效果。
- F2 截图和录像可能正常，不代表实时显示没有遮挡。
- 不允许为了获得更大的游戏画面而牺牲关键调试信息的可见性。

安全边距必须可配置，并根据屏幕圆角、显示区域和设备特征合理调整。

五、游戏运行生命周期

提供两种运行模式：

模式 A：启动器 UI 释放模式。

- 启动游戏后关闭或释放启动器主 UI。
- 游戏继续运行。
- Runtime Manager 继续工作。
- 悬浮窗继续工作。
- 游戏状态和必要的管理服务保持运行。

模式 B：后台保留模式。

- 启动游戏后启动器继续在后台运行。
- 可以查看游戏运行状态。
- 可以使用性能监控和其他管理功能。

两种模式都支持游戏内悬浮窗。

注意 Android Activity 退出不代表进程退出。

研究独立 Runtime Process、IPC、Foreground Service 和异常恢复机制，但不能假设 Service 能保证永久保活。

六、JVM 和运行时底层优化

JVM 是本项目最重要的优化方向之一。

建立独立 JVM Runtime Manager，至少包含：

- Runtime Manager。
- Memory Manager。
- GC Manager。
- JIT Manager。
- Thread Scheduler。
- Class Loader。
- Runtime Lifecycle Manager。
- Runtime Monitor。
- JVM Compatibility Checker。

重点研究：

- 不同 JVM 和 JDK 版本。
- HotSpot 在 Android/Bionic 环境中的适配。
- G1 GC。
- Parallel GC。
- ZGC。
- 分代 ZGC。
- JIT 预热。
- 类加载性能。
- 线程调度。
- 堆内存与原生内存管理。

ZGC 必须先检查现有 JVM 是否具备支持能力。

如果没有，则研究移植或重新构建 HotSpot 的可行性，不得简单添加 JVM 参数就宣称 ZGC 可用。

不能盲目提高线程优先级、增加 JIT 线程或扩大堆内存。

优化必须考虑 Android 内存压力和系统 OOM 风险。

七、GPU 和 Vulkan 图形系统

建立独立 Graphics Runtime Manager。

必须支持：

1. Native OpenGL。
2. Native Vulkan Passthrough。
3. OpenGL → Vulkan 转译。
4. 可插拔 GPU Driver Backend。

注意：

VulkanMod 是 Minecraft 渲染路径的重新实现，不等于 OpenGL → Vulkan 转译。

必须区分游戏原生图形 API、渲染器实现和 GPU 驱动。

Vulkan Engine 应包含：

- Vulkan Instance Manager。
- Physical Device Manager。
- Feature Checker。
- Extension Checker。
- Surface Manager。
- Memory Manager。
- Pipeline Manager。
- Shader Manager。
- Driver Backend。
- Fallback Manager。

不能只检测 Vulkan 版本号。

必须检查设备扩展、Features、Surface 支持、驱动能力和实际初始化结果。

为每个 Minecraft 实例提供独立图形配置。

允许自动选择、原生 Vulkan 优先、原生 OpenGL 优先和用户强制指定模式。

八、GPU 驱动管理系统

建立 Driver Manager。

至少研究：

- Adreno / Turnip。
- Mali / PanVK。
- Android System Driver。
- 自定义驱动后端。
- 第三方驱动插件。

AdrenoTools 的机制不能直接当作 Mali/PanVK 的通用加载方案。

驱动管理需要：

- 驱动导入。
- 版本管理。
- ABI 检查。
- ELF 依赖检查。
- SHA256 校验。
- 兼容性检查。
- 实例绑定。
- 启动前配置。
- 实际加载验证。
- 配置快照。
- 失败回滚。

必须研究 Android linker namespace、Vulkan Loader、JNI、沙箱和系统限制。

第一阶段先实现实例绑定、自动识别、依赖检查和回滚。

后续开放第三方 Driver Backend 插件接口。

九、超分辨率和帧生成系统

超分和帧生成都必须提供两种实现模式。

A 模式：游戏渲染管线级增强

直接接入游戏或渲染器的渲染管线。

目标：

- 获取渲染图像。
- 获取深度信息。
- 获取运动矢量。
- 获取帧时间。
- 获取必要的同步信息。
- 接入空间超分、时间超分和帧生成。

优点是延迟和渲染信息控制能力更好。

但必须研究 LWJGL、Minecraft 渲染器和具体图形后端的接口限制。

B 模式：游戏画面捕获级增强

在游戏画面输出后进行捕获、处理和输出。

研究：

- Android Surface。
- 屏幕捕获。
- GPU 图像处理。
- Buffer 同步。
- 帧插值。
- 显示输出。
- 延迟和功耗。

需要明确 Android 屏幕捕获权限、Surface 限制和设备差异。

B 模式不能被描述为一定兼容所有游戏。

两种模式共同要求

超分和帧生成必须分开设计。

支持：

- 空间超分。
- 时间超分。
- Shader 超分。
- 设备支持时的 AI 超分。
- 基于运动信息的帧生成。
- 屏幕空间估算插帧。

先实现分辨率缩放和空间超分，再推进时间超分和帧生成。

不能把生成帧率当成真实游戏模拟帧率。

必须监控输入延迟、功耗、伪影、帧时间和温度。

十、ADB / Root 系统管理

建立统一 System Access Layer。

支持：

1. 普通权限。
2. ADB 授权。
3. Root 授权。

三种模式可以独立检测、授权、关闭。

普通权限下仍然必须能够运行 Vulkan、图形增强和基础性能监控。

ADB / Root 主要扩展系统访问能力，而不是图形算法的必需条件。

研究：

- CPU 核心状态。
- CPUFreq Policy。
- GPU 频率和负载。
- 温度。
- RAM。
- ZRAM。
- Swap。
- OOM。
- 内存压力。
- 调度信息。

适配 Qualcomm、MediaTek、Samsung、Google Tensor 和通用设备后端。

不能写死 sysfs 路径。

调频功能必须：

- 检查节点存在性。
- 检查权限。
- 检查参数范围。
- 保存原值。
- 退出游戏后恢复。
- 异常时回滚。
- 尊重厂商温控机制。

禁止绕过厂商热保护。

十一、下载系统

参考 FCL 的优秀下载体验。

实现：

- HTTP Range 断点续传。
- 多线程下载。
- 动态线程调整。
- 网络中断恢复。
- 多下载源。
- GitHub 镜像或备用源。
- SHA256 校验。
- 增量修复。
- 缺失文件检测。
- 损坏文件重新下载。

整合包允许非关键文件暂时缺失，但必须标记待修复。

关键依赖缺失时不得假装安装成功。

十二、插件市场

建立 GitHub 插件市场。

插件类型：

- 驱动插件。
- 渲染插件。
- 超分插件。
- 帧生成插件。
- LWJGL 兼容补丁。
- 模组兼容扩展。
- 其他启动器扩展。

研究 Create、Valkyrien Skies、ZSTD、Axiom 等模组相关扩展需求。

插件必须有 Manifest，声明：

- 版本。
- 作者。
- 许可证。
- 支持的 Minecraft 版本。
- Loader。
- 依赖。
- GPU 和驱动兼容性。
- ABI。
- SHA256。
- 数字签名。
- 所需权限。

GitHub 来源不代表自动可信。

危险操作必须取得用户确认。

支持插件更新、卸载、依赖检查和故障回滚。

十三、悬浮窗和输入扩展

研究并复用开源启动器已有的触控、键盘、鼠标和输入系统。

不要无意义重复开发成熟的输入映射功能。

额外开发：

Bongo Cat 插件

- 键盘输入触发动画。
- 鼠标输入触发动画。
- 皮肤管理。
- 位置、透明度和大小调整。
- 独立启用和关闭。

鼠标指针插件

- PNG/JPG 静态指针。
- GIF 动态指针。
- 多主题。
- 自定义热点。
- 大小调整。
- 动画速度调整。
- Windows CUR/ANI 文件解析与转换研究。

区分 Android 系统鼠标指针和 Minecraft 游戏窗口内部指针。

十四、AI Agent 接口

建立本地 HTTP API / WebSocket。

示例：

GET /api/status

GET /api/instances

GET /api/performance

POST /api/instances/launch

POST /api/drivers/select

POST /api/plugins/install

POST /api/downloads/repair

要求：

- 默认只允许 localhost。
- 使用随机 Token。
- 每个 Agent 独立授权。
- 危险操作需要用户确认。
- 可以随时断开授权。
- 不得默认开放整个文件系统。

十五、测试与性能标准

所有性能优化都必须有测试数据。

至少记录：

- 游戏启动时间。
- 世界加载时间。
- 区块生成速度。
- 平均 FPS。
- 1% Low FPS。
- 帧时间。
- GC Pause。
- GC 频率。
- JVM 堆内存。
- 原生内存。
- GPU 负载。
- CPU 负载。
- 温度。
- 功耗。
- 长时间运行稳定性。

测试不同 Minecraft 版本、Forge、Fabric、NeoForge、Quilt 和典型模组组合。

不能只用纯净版 Minecraft 测试，就声称模组兼容性良好。

十六、开发工作方式

整个项目采用阶段性开发。

第一阶段：项目调查、技术验证、架构设计。

第二阶段：启动器基础功能和运行时重构。

第三阶段：JVM Runtime Manager。

第四阶段：Graphics Runtime Manager 和 Vulkan。

第五阶段：驱动管理和兼容性检测。

第六阶段：性能监控、ADB、Root。

第七阶段：超分和帧生成 A/B 双模式。

第八阶段：插件市场和扩展功能。

第九阶段：AI Agent。

第十阶段：全面测试、稳定性优化和 UI 视觉升级。

每个阶段都需要有明确的交付物、测试标准和完成条件。

不要在没有完成前置技术验证的情况下直接进入复杂功能开发。

从现在开始，首先输出：

1. 完整项目需求规格说明书。
2. 开源项目调查清单。
3. 技术架构草案。
4. 核心技术风险清单。
5. 第一阶段可执行任务列表。
6. 需要我决定的关键事项。

不要立即生成整个项目的全部代码。

你的最终目标是协助我真正完成这个启动器，而不是仅仅不断生成设计文档。