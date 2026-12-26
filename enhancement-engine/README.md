# `enhancement-engine` — 超分辨率与帧生成引擎

当前状态：**未实现算法**，第一阶段仅完成架构与接口契约（计划第七阶段主体）。

## 职责
- **超分与帧生成分离**：`UpscaleEngine` 与 `FrameGenEngine` 独立接口、独立开关、独立配置、独立指标列；共享可选 `FrameContext`（颜色、深度、运动矢量、jitter、帧时间、同步 fence）。
- **A 模式（渲染管线级）**：通过 `PipelineModeAAdapter` 对接官方 OpenGL（如 `eglSwapBuffers` 切点）、官方原生 Vulkan（后续专项 Spike 的 present/swapchain 切点）与特定渲染器/光影 Java 插件适配器。无真实深度或运动矢量时拒绝伪装成时间超分/运动矢量插帧。
- **B 模式（画面捕获级）**：优先研究 `:game` 同进程离屏 `SurfaceTexture`→GPU pass→显示 Surface 路径；备选 MediaProjection 方案（处理权限弹窗、Android 14+ 单次 VirtualDisplay 与 FGS 类型限制），UI 明确标注不保证兼容所有游戏。
- **严格演进顺序**：分辨率缩放 + 空间超分（Lanczos/RCAS/FSR1 类）→ 时间超分（验证 depth/MV 后）→ 帧生成（屏幕空间估算插帧 → 运动矢量插帧）。支持 Shader 超分与硬件能力门控的 AI 超分（无硬件直接隐藏）。
- **增强遥测**：监控并上报真实渲染 FPS、显示输出 FPS、游戏 TPS、帧时间 P99、输入延迟增量（内部估算 + 高速摄影真机验收）、电池估算功耗、伪影检查与 SoC/电池温度；延迟或温升超阈值自动降级/关闭。

## 边界
- 算法本身**不要求 Root/ADB**；不修改厂商温控。
- 不伪造帧率指标，不把插帧 `outputFps` 叫游戏模拟 FPS；闭源商业超分 SDK 未核再分发许可前不引入。
- 详细设计：[`docs/graphics/UPSCALE_AND_FRAMEGEN_DESIGN.md`](../docs/graphics/UPSCALE_AND_FRAMEGEN_DESIGN.md)、`REQ-ENH-01..06`。
