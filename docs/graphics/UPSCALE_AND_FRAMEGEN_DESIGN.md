# 超分辨率与帧生成设计（A/B 双模式、先空间后时间）

状态：仅接口与路线契约，**尚未实现**任何超分或帧生成算法。关联 `REQ-ENH-01..06`、ADR-0009、风险 R-12/R-13。

## 1. 第一原则

1. **超分（Upscale）与帧生成（FrameGen）完全解耦**：两个独立服务、独立开关、独立配置、独立状态与指标列。可以只开超分、只开帧生成，或组合（若时间超分与插帧共用帧资源，组合时共享输入上下文但配置仍分开）。
2. **落地顺序不可跳级**：① 分辨率缩放（render scale，如 50%→100%）与空间超分 → ② 时间超分（需可靠深度与运动矢量/相机抖动）→ ③ 帧生成（先屏幕空间估算插帧，再运动矢量插帧）。前置未通过验收不进下一阶段。
3. **帧率诚实**：界面与日志分列：
   - `gameTickRate`（游戏逻辑模拟 TPS，来自游戏/监控）；
   - `renderFps`（游戏真实渲染并提交的帧率）；
   - `outputFps`（显示器实际呈现帧率，开启插帧时 `outputFps > renderFps`）。
   绝不把 `outputFps` 称为“游戏 FPS”或“流畅度等同于原生高帧率”。输入延迟可能与 `outputFps` 上升不成正比甚至变差。
4. **普通权限可用**：所有超分/插帧算法本身不依赖 Root/ADB；Root 仅可选用于读取更多温度/功耗节点。

## 2. 两种实现模式

### A 模式：渲染管线级增强（`PipelineModeAAdapter`）

接口目标是从游戏渲染管线拿到可复用的帧资源与同步原语：

```kotlin
data class FrameContext(
    val colorImage: FrameResourceHandle,        // GL texture / VkImage / AHardwareBuffer 描述
    val depthImage: FrameResourceHandle?,       // 可选；未验证可用时必须为 null
    val motionVectors: FrameResourceHandle?,    // 可选；无真实 MV 时必须为 null，不得伪造
    val exposureOrJitter: JitterInfo?,          // 时间超分所需 subpixel jitter；未知则 null
    val frameTimestampNs: Long,                 // CLOCK_MONOTONIC
    val sync: SyncHandle,                       // EGLSyncKHR fence fd 或 VkSemaphore
    val format: PixelFormat, val width: Int, val height: Int
)
```

候选接入切点与局限：
1. **官方 OpenGL 渲染（含经 MobileGlues/GL4ES 桥接）**：在研究 Spike 中评估 `eglSwapBuffers` 拦截/native hook——在游戏交换默认 framebuffer 前把 backbuffer 重定向到低分辨率 FBO（或交换前 blit 颜色/深度到自有纹理）→ 运行超分 pass → 合成到真实屏幕 backbuffer 再调用原 swap。
   - 优点：不修改 MC Java 渲染类，跨大部分原版/部分 Mod 渲染器通用。
   - 局限：默认 backbuffer 交换前深度附件可能不可直接采样（多重采样 MSAA 需 resolve，部分驱动 depth texture 不可读）；默认拿不到相机 jitter 与运动矢量。**因此 A 模式第一刀严格只做分辨率缩放 + 空间超分**（仅需颜色纹理，空间算法不依赖深度/运动矢量）。
   - Mod 冲突：Sodium/Embeddium 自定义帧缓冲路径、Iris 光影 composite pass 可能绕开默认 backbuffer，需要单独适配器或禁用。
2. **官方 Native Vulkan（MC 26.2+）**：研究 `vkQueuePresentKHR` 前拦截与 swapchain image layout 转换（`VK_IMAGE_LAYOUT_PRESENT_SRC_KHR` ↔ `SHADER_READ_ONLY_OPTIMAL`），或通过显式 layer/进程内函数 hook。注意 Android 非 root 应用加载自定义 Vulkan layer 的搜索路径限制、游戏 swapchain `VkImage` 所有权（通常不应在游戏 present 后直接使用，应在 present 前插入）与同步 fence 责任。未经专项 Spike 验证不承诺。
3. **Mod 渲染器 / 光影适配插件**：提供 Java/Mixin 扩展 SPI，让特定版本 Sodium/Iris/光影配置显式暴露 low-res color、depth 与 motion vector uniform。适配器清单必须逐项写明 `(mcVersion, modVersion, graphicsBackend)` 和兼容状态；深度/运动矢量内容必须验证非全零/非全一、非恒零向量，否则拒绝开启时间类算法。

### B 模式：游戏画面捕获级增强（`SurfaceCaptureModeBAdapter`）

- **首选探索：同进程离屏 `SurfaceTexture` / `ANativeWindow` 桥**：在 `:game` 内把游戏渲染目标指向低分辨率离屏 Surface（`SurfaceTexture` 产生 `AHardwareBuffer`/外部纹理），启动器后处理 Surface 采样（OpenGL `samplerExternalOES` 或按 Vulkan 外部内存/`AHardwareBuffer` 导入能力）执行超分/插帧后渲染到真实显示 `Surface`。省去系统录屏编码器与 MediaProjection 弹窗，但仍需解决“让游戏渲染到离屏 Surface 而非直接窗口”这一核心兼容性难题（例如修改 Surface 来源或窗口容器缓冲尺寸 vs swapchain target 绑定）。**不保证兼容所有游戏与后端**。
- **备选：MediaProjection 屏幕捕获**：需要每次系统授权弹窗；Android 10+ 需要前台服务类型 `mediaProjection`；Android 14+ 单次 `MediaProjection` 授权通常只可用于创建一个 `VirtualDisplay`，复用同一个 VirtualDisplay 并在旋转/尺寸变化时 `resize()` 而非反复新建。`FLAG_SECURE` 窗口不能被捕获；捕获再渲染到游戏上层 Surface 或虚拟层可能增加 1–3 帧端到端输入延迟。每条限制都在 UI 开启前明示。

## 3. 超分模型（`UpscaleEngine`）

| 类别 | 输入需求 | 算法方向 | 门控条件 |
| --- | --- | --- | --- |
| 空间超分（第一步） | 低分辨率颜色纹理、目标分辨率 | Lanczos/双三次基线、RCAS 类对比自适应锐化、FSR1 类开源空间 pass（核对许可证） | 通用 GPU Shader 即可运行，无需深度/MV/Root |
| Shader 超分 | 游戏 shader 管线自定义 pass | 光影包内部 pass 或材质缩放配置 | 仅特定光影配置兼容标签 |
| 时间超分（第二步，后续阶段） | 颜色、**真实 depth**、**真实 motion vectors**、jitter、曝光 | TAA 上采样类开源实现或自研；历史帧重投影与去鬼影 | 只有 depth 与 MV 实测有效时开放；无 MV 时禁止标称“时间超分”，可降级 FSR1 类空间锐化并明确提示 |
| AI 超分（设备支持时） | 硬件推理后端与对应模型 | NNAPI / NPU SDK / Vulkan ML 等 | 仅当硬件与运行时实测支持且模型授权允许分发时显示；无 NPU/能力不足直接隐藏，不强制在 CPU 慢速硬跑 |

## 4. 帧生成模型（`FrameGenEngine`，第三步）

- **屏幕空间估算插帧**：仅用前后两帧颜色图像（可选光流块匹配估算屏幕位移）生成中间帧。风险：UI/HUD 文字重影、摄像机快速旋转撕裂、遮挡区域伪影。缓解：提供“HUD/UI 后叠加”选项（若在游戏 swap 前拦截可在插帧之后再绘制 HUD 层；做不到时提供 UI 区域遮罩降低插值权重）。
- **基于运动矢量帧生成**：需要逐像素真实 MV 与深度来避免前景物体撕裂，仅在有管线级 MV 适配器时开启。
- 线程与队列纪律：插帧队列深度硬上限 1（最新帧优先，丢旧帧不堆积）。**宁可丢插值帧也绝不让输入到显示排 3 帧队**，否则高显示 FPS 伴随糟糕手感。

## 5. 遥测与自动降级（必须监控的 6 类指标）

每次增强会话记录并可在悬浮窗/测试报告查看：
1. **输入延迟**：内部估算（输入事件 `eventTime` 到该事件影响帧提交的间隔，辅以 Android `FrameMetrics` / `Choreographer`）+ 真机验收用 ≥240fps 高速摄影或光电传感器实测对比关闭态增量（ms）。若 B 模式开启后 P95 输入延迟增量超过阈值（默认建议 >25ms 提醒、>40ms 建议自动关闭并弹提示），触发自动降级。
2. **功耗**：电池电流/电压估算（注明采样噪声与统计时长），单位 mW/W；与关闭增强基线对比增量百分比。
3. **伪影与质量**：测试序列包含快速 180° 转视角、准星细线、斜向栅栏（摩尔纹）、暗部光影与粒子爆炸，人工按 `PASS / MINOR_ARTIFACT / SEVERE_ARTIFACT` 记录并归档关键帧截图。
4. **帧时间**：真实渲染帧时间 P50/P95/P99 与输出帧间隔 P50/P95/P99 分开记录（插帧造成的均匀 8.3ms 间隔不代表真实渲染也快了）。
5. **温度**：电池温度与可读 SoC/thermal zone 温度（只读，不改温控阈值）；温升超阈值（如 15 分钟上升 >8°C 且持续限频）提示关闭增强。
6. **帧率**：`gameTickRate`、`renderFps`、`outputFps` 三列；`1% Low` 默认只对 `renderFps` 报告，对插帧帧序列计算时明确标为“输出帧间隔 1% Low（非模拟流畅度指标）”。

## 6. 许可边界
优先开源 FSR1 类空间缩放/锐化实现（MIT，核对引入版本 LICENSE）或自研 shader。商业/厂商专有超分 SDK（含特定 AI 超分闭源库）在进入工程前必须确认 Android 再分发许可与 ARM 移动端 ABI 支持，不假定 PC 端 SDK 可合法搬到 Android。
