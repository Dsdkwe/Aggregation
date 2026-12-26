# Graphics Runtime Manager 架构与游戏画面安全区域

状态：四轴策略为架构契约；安全区域几何已在 `tests/phase1/safe_area` 通过参数化 JVM 测试，真机 `WindowInsets` 与实时遮挡验收为 `[待验证-真机]`。关联 `REQ-GFX-01..07`、`REQ-SAFE-01..05`、ADR-0005、ADR-0007。

## 1. 图形四轴正交模型（拒绝混为一谈）

| 轴 | 枚举/取值示例 | 本质与配置落点 |
| --- | --- | --- |
| `GameGraphicsApi` | `OpenGL`、`NativeVulkan`（仅 MC 26.2+ 官方支持版本；`Auto` 为策略非最终值） | 游戏渲染器调用的 API。Native Vulkan 通过实例配置/启动参数写 `options.txt` 的 `preferredGraphicsBackend`（FCL 上游实现值为 `default`/`opengl`/`vulkan`，正式接入以目标 MC 版本实测为准） |
| `RendererImplementation` | `VANILLA`、`VULKAN_MOD`、`SODIUM_COMPAT`、`IRIS_COMPAT`、自定义 Mod 组合 ID | Java Mod 层渲染路径。**VulkanMod 不是 OpenGL→Vulkan 转译**，与官方 Native Vulkan 互斥或按规则库判定冲突 |
| `OpenGlBackend` | `SYSTEM_GLES_BRIDGE`、`GL4ES`、`MOBILE_GLUES`、`ANGLE`、`ZINK_KOPPER`、`VIRGL`（仅 `gameGraphicsApi=OpenGL` 时有意义） | 把游戏 OpenGL 调用桥到设备图形栈（GLES 或 Vulkan Zink）。当轴 1 为 `NativeVulkan` 时必须忽略/清空轴 3 |
| `GpuDriverBinding` | `system`、`turnip:<contentHash>`、`panvk_exp:<contentHash>`、`plugin:<pluginId>` | 底层 Vulkan ICD / 驱动加载方式；OpenGL 经 Zink 时同样受影响，纯 GLES 桥则不直接使用 Vulkan ICD（需在 UI 解释联动关系） |

### 四种选择策略
- `AUTO`：按知识库优先级产出候选链（默认优先模组兼容性：如 Forge+老版本优先成熟 OpenGL 后端；MC 26.2+ 纯净/兼容白名单且 Vulkan 探针通过可尝试 `NativeVulkan`）。
- `NATIVE_VULKAN_FIRST`：优先 `NativeVulkan`（系统或绑定驱动）；探针失败/启动超时/回退后自动落回候选链下一位并记录原因。
- `NATIVE_OPENGL_FIRST`：优先 `OpenGL` + 推荐 `OpenGlBackend`（现代 GLES 路径优先 MobileGlues，老旧 Mod 回退 GL4ES）。
- `FORCE_CUSTOM`：用户强制指定具体组合。**强制模式下不做静默切换**，但若预检发现硬阻断（如 32 位驱动配 64 位 JRE、驱动静态检查损坏）仍拒绝启动并解释；运行期失败后保留现场让用户选择“回滚到上次稳定”或“修复后重试”。

### 启动期与运行期校验
- 写 `preferredGraphicsBackend` 前先备份原 `options.txt`（或保存原键值）；游戏退出后按配置决定恢复原值（默认恢复原值，避免下次用户手动开 MC 时意外进入异常后端）。
- **实际生效后端检测**：不只看写入值。读取游戏日志/F3 `system_specs` 的 `backend_name`、GLFW/Vulkan loader 回调信号与渲染进程内 native 上报的当前图形 API；若游戏自行从 Vulkan 回退到 OpenGL（Mojang 官方安全回退行为），UI 显示“实际生效：OpenGL（官方安全回退触发）”。
- `earlyWindowControl` 冲突处理：FCL 源码已记录 MC 26.2~26.3 官方 Vulkan 与 Forge/NeoForge 早期窗口（FML early window）、`vkCreateAndroidSurfaceKHR` 及 gralloc 锁冲突。规则库命中时对非 OpenGL 后端调整对应 `earlyWindowControl` 配置并保留 `.bak` 可一键还原（风险 R-06，T-14 真机验证）。

## 2. 每实例图形配置与回退快照

实例配置文件 `<instance>/launcher/graphics-profile.json`（版本化 `schemaVersion`）保存：
- `strategy`、`gameGraphicsApi`、`rendererImplementation`、`openGlBackend`、`gpuDriverBinding`、`selectionMode`；
- `fallbackChain`（显式候选列表）；
- `safeArea`（保护模式、用户附加边距、F3 参考框开关、设备校准档案）；
- `resolution`（全视口分辨率或缩放百分比）；
- `lastKnownGood`（在首帧后稳定运行 30s 才提交）与 `candidate`（带 `pendingVerification=true`）。崩溃/超时自动切回 `lastKnownGood`，并把失败的“驱动 SHA-256 + 图形组合 + MC/Loader 版本”写入实例隔离名单。

## 3. 安全区域几何（硬底线：保护左上 F3）

### 3.1 为什么内缩真实游戏视口而不是画外框
Android 系统圆角和挖孔由屏幕面板/合成器裁切：如果游戏 framebuffer 铺满屏幕而只在系统 decor 层留提示，游戏 framebuffer 内的 F3 文字依然画在物理圆角外。F2 截图读的是 framebuffer，所以**F2 正常完全不代表人眼在屏幕上能看到完整 F3**。因此必须让游戏 `Surface`/`ANativeWindow` 本身位于内缩矩形 `[L, T, W-R, H-B]` 中，F3 画在内缩后的 framebuffer 里。

### 3.2 圆角圆弧几何
左上圆角：圆心 `C = (cx, cy)`（默认 `(R, R)`；API 31+ 若 `RoundedCorner.getCenter()` 非默认则使用实测圆心），半径 `R`。屏幕可见圆盘为距圆心 `≤ R` 的区域（圆心朝屏幕内）。为了留出 `pad` 像素的安全余量，要求受保护点落在半径 `rSafe = max(0, R - pad)` 的安全圆内（或位于圆心的屏幕内侧象限之外，即 `x ≥ cx` 或 `y ≥ cy`）。

对 F3 文本框（相对视口左上角偏移 `(fx, fy)`，尺寸 `fw × fh`）：
- 最靠近屏幕物理角 `(0,0)` 的危险点是 F3 框左上角 `P = (L + fx, T + fy)`（当 `P` 位于 `x<cx && y<cy` 象限时，框内其它点的横/纵坐标都更大、离圆心更近，故 `P` 距圆心最远）。因此只需约束 `P` 落在安全圆内即可保证整个 F3 框左上角起点安全；若要求整个 F3 矩形四角都远离边缘安全边界，则对四个角逐一检查（PoC 默认检查 F3 框四角全部满足安全条件，最严但计算量仅 4 次距离比较）。
- 对称左上内缩 `L = T = inset` 时，`inset` 随 `inset` 单调增大而 F3 各点离圆心单调变近，因此用二分/解析求解最小整数 `inset`：
  - 对称等偏移特例：`inset ≥ R - fx - rSafe / √2`；
  - 一般情况：二分 `inset ∈ [baseInset, maxSearch]`，找到使 F3 全部受保护点满足“在安全圆内（含 pad）或处于圆心内侧象限外”的最小整数解。

四角圆（TL/TR/BL/BR）分别施加约束；cutout/刘海/系统 bars/必须避让矩形 `avoidRects` 施加轴对齐约束（如挖孔矩形 `[hx0,hy0,hx1,hy1]` 在左上区域则要求 `L ≥ hx1` 或 `T ≥ hy1`；对左上 F3 采用同时满足的最保守 `L ≥ hx1` 且 `T ≥ max(T, 0)`，矩形避开算法保证 F3 锚点不落入任何 avoidRect）。用户附加边距 `userExtra` 以非负像素加在 auto 结果之上；关闭保护（仅诊断对比用 `OFF`）不施加圆角保护，但在结果中返回 `hardFloorProtected=false` 并在 UI 显示常驻红色警告。默认/保守/标准模式**永不**关闭硬保护。

### 3.3 软上限警告（不牺牲 F3）
`softMaxInsetPx`（例如屏宽的 12%）只是提示阈值：若保护 F3 所需 `autoInset > softMaxInsetPx`，结果仍然采用足够的安全 `inset`，并附带 `SOFT_MARGIN_EXCEEDED` 警告（提示用户当前机型圆角/挖孔较大）。若最小安全内缩导致视口小于最小可用尺寸（如宽或高 `< 320px`），返回 `geometryValid=false` 与 `UNSAFE_GEOMETRY_TOO_LARGE` 错误并拒绝以正常模式启动，绝不靠压小边距换屏占比。

### 3.4 输入逆变换（显示与触控同源）
视口屏幕矩形为 `V = (L, T, W - Rr, H - Br)`，游戏 Surface 逻辑尺寸为 `(Gw, Gh)`（默认等于视口像素尺寸；若开启渲染分辨率缩放，游戏 framebuffer 可为 `(round(vw*scale), round(vh*scale))`）：
```text
gx = (screenX - L) * (Gw / (vw))     // 仅当屏幕点落在 V 内才投递给游戏触控
gy = (screenY - T) * (Gh / (vh))
```
正向显示映射 `screenX = L + gx * (vw / Gw)` 与逆变换互逆，单元测试用随机点验证往返误差 `< 1e-6` 逻辑像素、真机像素点击验收误差 `≤ 2px`。

### 3.5 数据来源优先级
1. API 31+：`WindowInsets.getRoundedCorner(POSITION_TOP_LEFT/...)` 的 `center`/`radius` + `getDisplayCutout().getBoundingRects()` / `getSafeInsetLeft/Top/...`；
2. API < 31 或厂商未上报圆角：保守默认半径（如 `max(48px, min(W,H) * 0.04)`）+ 设备型号档案覆盖 + 用户实时校准滑块（拖动直到屏幕四角参考框完整可见并避开左上模拟 F3 文本）；
3. 横竖屏旋转、`onConfigurationChanged`、分屏/自由窗口尺寸变化、挖孔旋转到左上或右侧时全部重新读取 Insets 并调用 `computeSafeViewport`。

## 4. 实时可见性验收（不能只看 F2）
- 游戏内参考框模式：用原生覆盖层或测试 shader 在屏幕物理坐标画出安全圆弧线与 F3 安全框参考线（仅供校准，正式默认关闭）。
- `PixelCopy` 从真实游戏 `Surface`/`Window` 取样：检查左上模拟 F3 锚点颜色块在 Surface 内的相对坐标确实位于安全内缩区之后（证明 framebuffer 内偏移生效），而 F2 图片只能作为旁证。
- 真机 T-15：另一台设备外拍实时屏幕 + 逐项人工核对左上 6 行文字无笔画被圆角裁掉，覆盖关闭保护/标准保护/用户附加边距三组对比。
