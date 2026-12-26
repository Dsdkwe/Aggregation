# Vulkan 能力模型与 VulkanEngine 组件设计

状态：架构契约；本沙箱无 Android Vulkan 运行环境，所有设备能力需经 `:probe` 实测。关联 `REQ-GFX-05/06/07`、ADR-0005。

## 1. 三个平面严格分离（避免越权接管游戏对象）

| 平面 | 所有者 | 创建对象 | 生命周期 |
| --- | --- | --- | --- |
| **探测/校验平面** | 启动器 `:probe` 进程中的原生探针（或游戏内预检工具） | 临时 `VkInstance`（按需请求 `VK_KHR_surface` + `VK_KHR_android_surface`）、临时 `VkDevice`（仅请求待验证扩展）、临时测试 `VkSurfaceKHR`、测试 `VkSwapchainKHR`（当 Surface 有效时） | 探针结束即销毁 `VkDevice`/`VkSurfaceKHR`/`VkInstance`；崩溃由 `:probe` 进程隔离吸收 |
| **启动器自有后处理/呈现平面** | 启动器在 `:game` 中用于 B 模式合成或自有空间超分 pass 的渲染器 | 自有 `VkDevice`（或从游戏借出的最小 queue 提交上下文，仅当适配器明确支持）、自有 shader module、compute/graphics pipeline、描述符集、staging/swapchain 图像 | 由 `EnhancementEngine` 在增强关闭时完整释放，绝不把自有 pipeline 状态泄漏进游戏 pass |
| **游戏原生 Vulkan 平面** | Minecraft 26.2+ 官方 Vulkan 渲染器（或 VulkanMod） | 游戏自己的 `VkInstance`、`VkDevice`、`VkSwapchainKHR`、pipeline 与 descriptor | **由游戏全权管理**。启动器驱动注入只影响底层 ICD 加载，不替游戏建 instance/swapchain（ADR-0005） |

## 2. 为什么不能只查 `apiVersion`

`apiVersion = Vulkan 1.3` 不代表支持 `VK_KHR_dynamic_rendering`（若实现未暴露或设备禁用），也不代表 surface 支持 present，更不代表驱动在 bionic/linker namespace 下能稳定创建 swapchain。FCL `VulkanDependency` 源码与 Mojang 26.2 官方说明均表明：MC 官方 Vulkan 对**分版本扩展与 feature** 有明确要求（例如 26.2 起步官方说明涉及 Vulkan 1.2+、dynamic rendering、push descriptors 等；具体最低要求按目标版本规则表维护，不把某条搜索摘要当永久常量）。

因此能力模型输出结构化 `VulkanCapabilityReport`（JSON）：

```json
{
  "schemaVersion": 1,
  "probeDurationMs": 1840,
  "driverBinding": { "kind": "turnip", "sha256": "...", "library": "libvulkan_freedreno.so" },
  "instance": { "created": true, "loaderApiVersion": "1.3.x", "instanceExtensions": ["VK_KHR_surface", "VK_KHR_android_surface"], "layers": [] },
  "device": {
    "created": true,
    "properties": { "vendorID": 20803, "deviceID": 1234, "deviceName": "Adreno (TM) 740", "apiVersion": 4206592, "driverVersion": 0, "driverUUID": "..." },
    "extensions": ["VK_KHR_dynamic_rendering", "VK_KHR_push_descriptor"],
    "features2": { "dynamicRendering": true, "pushDescriptors": true, "samplerYcbcrConversion": true, "timelineSemaphore": true },
    "memoryProperties": { "heapCount": 1, "maxMemoryAllocationCount": 4096 }
  },
  "surface": {
    "created": true,
    "queueFamilyIndicesWithPresent": [0],
    "supportedFormats": [{"format": "B8G8R8A8_UNORM", "colorSpace": "SRGB_NONLINEAR_KHR"}],
    "presentModes": ["FIFO_KHR", "MAILBOX_KHR"],
    "extent": {"width": 1280, "height": 720},
    "minImageCount": 2, "maxImageCount": 8
  },
  "smoke": { "clearPresentCompleted": true, "elapsedMs": 42 },
  "verdict": "PASS",
  "failureStage": null
}
```

## 3. VulkanEngine 十个指定组件（逐项职责）

1. **Vulkan Instance Manager**
   - 负责 loader 发现（Android 系统 `libvulkan.so`；自定义驱动场景由驱动加载层处理 ICD 指向）、`vkEnumerateInstanceVersion`、实例扩展与校验层枚举、`vkCreateInstance` 参数白名单（启用扩展与 `VkApplicationInfo.apiVersion` 必须匹配设备支持）。
   - 在 `:probe` 中验证 `VK_KHR_surface` 与 `VK_KHR_android_surface` 同时可用，否则 `Surface` 无法创建。
2. **Physical Device Manager**
   - `vkEnumeratePhysicalDevices` 枚举所有物理设备并打分（独显/集成不适用移动端强假设，重点按 vendorID 与目标 GPU 匹配，例如 Turnip 应枚举到 Qualcomm vendorID `0x5143` 对应设备）。
   - 读取完整 `VkPhysicalDeviceProperties`（含 `vendorID`、`deviceID`、`driverVersion`、`deviceName`、`apiVersion`）与 `VkPhysicalDeviceProperties2`（如 `driverName`/`driverInfo` 来自 `VK_KHR_driver_properties` 则一并记录）。校验自定义驱动是否**真的生效**：对比系统驱动基线的 `deviceName`/`driverUUID`，若加载了 Turnip 文件却枚举出与系统驱动完全一致的驱动串，结合 native hook `driverLoadState` 判为 `FALLBACK_SUSPECTED` 而非盲信成功。
3. **Feature Checker**
   - 使用 `VkPhysicalDeviceFeatures2` 链式查询核心 1.0 及 `VkPhysicalDeviceVulkan11Features`、`VkPhysicalDeviceVulkan12Features`、`VkPhysicalDeviceVulkan13Features`（以及设备支持的更高版本结构）。
   - 校验时生成“游戏所需 feature 集 ⊆ 设备支持 feature 集”的差集；请求 `vkCreateDevice` 时只开启差集校验通过的目标 feature（避免游戏或测试器因为多开了某个不支持 feature 直接 `VK_ERROR_FEATURE_NOT_PRESENT`）。
4. **Extension Checker**
   - 分开枚举 **instance extensions**（`vkEnumerateInstanceExtensionProperties`）和 **device extensions**（`vkEnumerateDeviceExtensionProperties`），严禁把 `VK_KHR_swapchain` 当 instance 扩展或把 `VK_KHR_surface` 当 device 扩展传。
   - 维护**版本规则表**（按 `mcVersion` 区间声明 `requiredInstanceExtensions`、`requiredDeviceExtensions`、`requiredFeatures`、`optionalFeatures`），每条规则带 Mojang 官方说明/上游源码证据与复核日期；遇到未知新版本走保守的实测初始化+最小渲染冒烟。
5. **Surface Manager**
   - 在 `:probe` 中绑定测试 Activity 提供的真实 `Surface`（或离屏 `ANativeWindow` 测试——注意 `vkCreateAndroidSurfaceKHR` 对窗口 gralloc/消费者状态敏感，最好绑定前台测试 Activity 的真实窗口 Surface）。
   - 对每个 queue family 调 `vkGetPhysicalDeviceSurfaceSupportKHR`；获取 `vkGetPhysicalDeviceSurfaceCapabilitiesKHR`（min/maxImageCount、current/min/maxImageExtent、supportedTransforms、supportedCompositeAlpha、supportedUsageFlags）、formats 与 present modes。
   - 检查 `VK_KHR_swapchain` 扩展存在且 device 扩展可创建；若 surface format 列表为空或 `currentExtent` 为 `0xFFFFFFFF`（未确定尺寸），在 swapchain 创建时使用安全显式 extent 并做边界钳制。
   - 防 ANR/死锁：所有 Surface 操作在原生工作线程执行并受外层超时保护，主线程只做生命周期通知（吸取官方 Vulkan 与 gralloc/early window 锁冲突经验）。
6. **Memory Manager**
   - 读取 `VkPhysicalDeviceMemoryProperties`（heap size/flags、memoryType 组合）供探测报告与**自有后处理平面**分配使用；自有资源优先匹配 `VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT`，主机可读回资源用 `HOST_VISIBLE | HOST_COHERENT` 并检查非一致内存的 `nonCoherentAtomSize` 对齐刷新。
   - 遵守 `VkPhysicalDeviceLimits::maxMemoryAllocationCount` 与 `maxImageDimension2D`；游戏自身显存/堆分配由游戏管理，启动器 Memory Manager 只监控进程总 RSS/PSS 与 `meminfo`（不越权伪造 Vulkan 分配器给游戏用）。
7. **Pipeline Manager**
   - 服务于**启动器自有后处理平面**（超分、锐化、插帧合成 compute/graphics pipeline）以及 `:probe` 的最小测试 draw/clear pipeline。
   - 要求目标设备支持对应 shader stage 与 format feature（如 `VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT`、`STORAGE_IMAGE_BIT`），使用 pipeline cache 落盘在应用私有缓存目录并按 `driverUUID + pipelineCacheUUID` 失效（驱动更新后 `pipelineCacheUUID` 变化防旧缓存崩溃）。
   - **不接管游戏 Native Vulkan pipeline**；A 模式对官方 Vulkan 管线的接入仅在后续独立 Spike 证明可行后开放。
8. **Shader Manager**
   - 管理自有后处理 shader（GLSL/SPIR-V 预编译随包分发或运行时编译）的 SPIR-V 合法性、入口点、descriptor set layout 与 specialization constant。
   - 对 OpenGL/Zink 路线：`glGetShaderInfoLog` / `glGetProgramInfoLog` 失败必须返回可读日志并触发回退（参考 Amethyst #417 `gl_ClipDistance` 在部分 Mali 驱动/组合下失败的案例：驱动报告支持不等于特定 shader 能编译/链接，关键渲染器路径需做真实 shader 冒烟或维护黑名单规则）。
9. **Driver Backend**
   - 接口抽象：`preflight(binding)`（调用 `driver-manager` 静态 ELF 检查）→ `installIntoProbeNamespace(binding)`（FCL 式 namespace hook 或评估后的 libadrenotools）→ `queryLoadState()`（native `driverLoadState`、hook 命中地址自检）→ `getEnvOverrides(binding)`（如 Mesa/Turnip 特定调试变量，白名单键值，不允许任意环境变量注入）→ `cleanup()`。
   - 不在此层承诺 PanVK 通用性；PanVK 后端单独实现内核 `mali_kbase` 版本探测与兼容性拒绝。
10. **Fallback Manager**
    - 输入：`VulkanCapabilityReport`、游戏 MC/Loader/Mod 约束（四轴模型）、实例选择策略、历史隔离名单。
    - 输出：有序候选链与每步原因。例如 `NATIVE_VULKAN_FIRST` 在 MC 26.2+ 上：`NativeVulkan + 绑定 Turnip` → `NativeVulkan + System Driver` → `OpenGL + MobileGlues` → `OpenGL + GL4ES`（示例链，具体由规则库与模组兼容标签生成）。
    - 每次回退记录 `reasonCode`（`PROBE_FAILED_INSTANCE`、`PROBE_FAILED_EXTENSION:<name>`、`PROBE_FAILED_SURFACE`、`TIMEOUT`、`CRASH_SIGNAL_11`、`RUNTIME_BLACKSCREEN` 等）并在 UI 与日志可见；用户 `FORCE_CUSTOM` 模式只展示回退建议，不静默执行。

## 4. `:probe` 探针执行协议与缓存

- 调用方式：主进程启动带显式 Intent 的 `ProbeService`（位于 `:probe` 进程，`exported=false`），通过临时受控目录或 ParcelFileDescriptor 传测试输入；探针将报告原子写入 `<cache>/probes/<probeRunId>/report.json` 后 `exit(0)`；若 native 崩溃，系统只终止 `:probe`，主进程通过 `Process.onExit`/超时与 `ApplicationExitInfo` 感知非零/信号退出。
- 超时：实例创建设 10s、设备与 Surface 创建设 15s、整体硬超时 40s，超时即 `am kill` / `Process.killProcess(probePid)` 判 `TIMEOUT`。
- 缓存键（ADR-0005 / REQ-GFX-07）：`SHA256(驱动 .so) + 库名 + Build.FINGERPRINT + getconf(PAGE_SIZE) + Android securityPatch + probeRulesVersion`。任一变化重测；同一组合并发探测请求合并为一个 in-flight 任务，防同时拉起多个 Vulkan 探针耗尽显存。
- Zink 专属验证：Mesa `VP_ZINK_requirements.json` 能力映射由 C++ 探针按表核对；集成后还须在实际游戏 OpenGL 上下文读取 `glGetString(GL_VERSION)`、`GL_RENDERER` 与关键 GL 扩展确认目标 GL profile 确实就绪，而非仅 Vulkan 层通过。

## 5. 已知兼容风险补充证据
Amethyst-Android issue #417（2026-11-28 报告，Galaxy Note10+ / 疑似 Mali 平台，社区 issue 非官方基准）记录 Immersive Portals 的 `gl_ClipDistance` shader 编译/运行问题：报告者与维护者反馈中 MobileGlues / Krypton Wrapper 出现崩溃、Kopper Zink 不显示，维护者将其归为特定 Mali 驱动已知问题并提及后续移动端 GL 路线计划（属维护者评论计划，非本项目已交付事实）。结论：图形兼容性规则库必须包含 **Mod（如 Immersive Portals）× GLSL 特性（`gl_ClipDistance`）× GPU 家族 × 后端** 四元组条目，不能只用“纯净 MC 能进标题界面”给后端打通过标签。
