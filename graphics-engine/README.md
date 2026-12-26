# `graphics-engine` — Graphics Runtime Manager 与 VulkanEngine

当前状态：四轴与 Vulkan 组件设计文档、安全区域几何 PoC（`tests/phase1/safe_area`）已完成；真机 Vulkan 初始化与屏幕实拍验证未执行。

## 职责
- **四轴正交图形决策**：`GameGraphicsApi` × `RendererImplementation` × `OpenGlBackend` × `GpuDriverBinding`；实现 `AUTO`、`NATIVE_VULKAN_FIRST`、`NATIVE_OPENGL_FIRST`、`FORCE_CUSTOM` 四种选择策略与显式 `fallbackChain`。
- **官方原生 Vulkan Passthrough 支持**：面向 MC 26.2+ 官方原生后端（`preferredGraphicsBackend` 配置与实际生效后端检测），处理 Forge/NeoForge 早期窗口（`earlyWindowControl`）冲突规则与 Mojang 官方回退显示。
- **OpenGL 后端管理**：GL4ES、MobileGlues（独立 LGPL-2.1 模块）、ANGLE、Zink/Kopper 转译等后端选项与模组兼容知识库（区分 VulkanMod——它是渲染器 Mod，不是 GL→Vulkan 转译）。
- **VulkanEngine 10 组件**：Vulkan Instance Manager、Physical Device Manager、Feature Checker、Extension Checker、Surface Manager、Memory Manager、Pipeline Manager、Shader Manager、Driver Backend、Fallback Manager。严格区分探测平面、自有后处理平面与游戏自有 Vulkan 对象。
- **安全区域计算**：基于圆角圆弧圆内约束 + `WindowInsets`/cutout + 用户附加边距计算真实内缩视口（保护左上 F3 硬底线，软上限只警告不破底线），向原生容器与输入系统提供同源坐标映射矩阵。
- 组织 `:probe` 探针任务并消费结构化 `VulkanCapabilityReport`（缓存键含驱动 SHA-256、设备指纹、页大小与规则版本）。

## 非职责与依赖
- 不接管游戏自己创建的 `VkInstance`/`VkSwapchain`（原生 Vulkan Passthrough 下归游戏所有）。
- 驱动包导入与文件哈希/快照由 `driver-manager` 负责，本模块通过 `DriverBackend` 接口请求目标驱动绑定并验证 `driverLoadState`。
- 详细设计：[`docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`](../docs/graphics/GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md)、[`docs/vulkan/VULKAN_CAPABILITY_MODEL.md`](../docs/vulkan/VULKAN_CAPABILITY_MODEL.md)。
