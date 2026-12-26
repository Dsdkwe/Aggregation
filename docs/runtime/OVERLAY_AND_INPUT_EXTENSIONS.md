# 游戏内悬浮窗与输入扩展设计

状态：第一阶段契约设计，未实现正式插件。关联：`REQ-OVR-01..04`、ADR-0002。

## 1. 输入系统复用原则（不重造成熟映射器）

候选来源与审核边界：
- **Amethyst / Pojav（LGPL-3.0）**：触控转鼠标/键盘、虚拟按键布局、鼠标捕获（`InputDevice` / pointer capture）与 LWJGL GLFW 事件通道。优先以独立模块/动态组件方式复用，固定 commit 并记录修改。
- **FCL（GPL-3.0）**：SDL/GLFW 桥、按键映射转换、控制器布局序列化（若项目整体采用 GPL-3.0-only，可按许可证合规引入对应模块并保留版权头）。
- **TouchController / 手柄映射组件**：引入前在 T-19 逐项登记许可证与维护状态。

架构原则：
- 输入事件路径：**Android `View` / native window 回调 → 原生输入分发器（tee 复制只读观察流）→ GLFW/SDL 原生桥 → 游戏 JVM**。不经过 Flutter `MethodChannel`。
- 视口变换：屏幕坐标先经 `SafeArea` 逆变换到游戏 Surface 坐标（见 `GRAPHICS_ARCHITECTURE_AND_SAFE_AREA.md`），再由映射器处理虚拟按键/鼠标加速/摇杆。
- 输入事件优先级：系统手势/返回 → 游戏内悬浮窗命中区 → 鼠标指针/键盘捕获模式 → 触控映射层 → 游戏原始触控（按当前输入模式互斥分发，避免一次滑动同时转视角又点按钮）。

## 2. 游戏内悬浮窗（模式 A 与模式 B 共用）

优先实现为 `:game` 窗口内的原生 `View` 覆盖层（不申请 `SYSTEM_ALERT_WINDOW`），原因：不需要额外系统权限、不受外部悬浮窗权限被撤回影响、生命周期跟随游戏窗口。只有用户明确要求“切到桌面/其他应用时仍显示悬浮窗”才走 `SYSTEM_ALERT_WINDOW` 并单独解释风险。

功能与性能预算：
- 默认面板：FPS（真实渲染帧率）、帧时间、Java 堆 used/max、可用内存、设备温度（可读时）、当前图形后端与驱动名；提供返回主菜单、切换安全区参考线、呼出完整控制台按钮。
- 触控冲突：悬浮窗折叠态只占一个小图标区域；拖动把手移动位置并持久化到实例配置；点击穿透关闭区域的触摸必须交回游戏。
- 刷新节流：文本指标 2–4 Hz 更新，重绘脏区域，避免每帧触发软件绘制与 GC。

## 3. Bongo Cat 插件（类型：其它启动器扩展 / Overlay Extension）

### 事件模型
- 输入分发器在把事件交给游戏前做**非阻塞 tee**：`OverlayEventBus.emit(KeyDown(key), MouseButton(btn), MouseMove(dx,dy), TouchTap)`。监听器运行在同一渲染/UI 线程的有界环形队列中，禁止在回调里做文件 IO、网络请求或解码大图。
- 触发映射表可配置：如方向键/WASD 对应左右手拍击帧、鼠标左/右键对应点击帧、组合键超时窗口（默认 120ms）。

### 皮肤与状态
- 皮肤包：ZIP 内含 `skin.json`（画布宽高、锚点、动作帧序列、帧时长 ms、SHA-256 清单）+ PNG/WebP 帧图。导入校验解压路径、最大分辨率（单帧 ≤1024×1024）、总帧数（≤128）与解压总大小（≤32MB），防解压炸弹。
- 显示属性：`enabled`（独立总开关）、`x`/`y`（相对游戏视口比例坐标 0..1，旋转后自动按锚点换算）、`opacity`（0.1..1.0）、`scale`（0.25..3.0）。
- 渲染：无输入事件且动画播完进入 `IDLE` 后停止重绘；有动作时按皮肤帧率上限（默认 24–30fps）播放，不在游戏每次 vsync 都重绘静态贴图。低端机或开启省电模式时强制上限 15fps。

## 4. 鼠标指针插件

### 两层指针必须分开（总纲硬性要求）

| 层级 | 作用范围 | Android 实现 | 限制与说明 |
| --- | --- | --- | --- |
| Android 系统指针（外层） | 鼠标未被抓取时系统显示的硬件光标（菜单、按钮、桌面窗口边缘） | `View.setPointerIcon(PointerIcon.createCustomIcon(bitmap, hotSpotX, hotSpotY))` | 静态 `Bitmap`；热点坐标必须在 `[0,width) × [0,height)`。GIF 动态指针只能由插件用节流定时器（如 30–60ms）重建/切换 `PointerIcon`，频率受限且部分 ROM 有缓存，需真机验证 |
| Minecraft 窗口内部指针（内层） | 游戏自绘/GLFW 软件光标；鼠标被游戏捕获（`GLFW_CURSOR_DISABLED`）时视角准星与隐藏系统光标 | 原生桥注入自定义光标位图，或插件在游戏后处理/覆盖层按最新鼠标坐标绘制 | 鼠标锁定视角时系统光标不可见，只有内层或准星样式有意义；GLFW `glfwSetCursor` 走软件位图上传路径 |

插件 Manifest / 设置中显式声明 `targetLayer`: `SYSTEM`、`IN_GAME` 或 `BOTH`，UI 预览分别标注“系统光标预览”和“游戏内光标预览”。

### 图像与 CUR/ANI 解析研究契约
- **PNG/JPG**：解码前读取 bounds，单帧边长上限 256px（超限先拒绝或用户确认后高质量缩放，拒绝直接 decode 大图导致 OOM）。
- **GIF**：校验帧数 ≤256、画布 ≤256×256、总解码预算（`width*height*4*frameCount`）≤32MB；帧延迟下限 20ms 防 0ms 死循环动画。
- **CUR**（Windows 光标，结构与 ICO 相同）：
  - 头：`reserved=0`（2B）、`type=2`（光标，1=图标；部分 CUR 为 2，严格按规范接受 2，兼容说明）、`count`（1..32）；
  - 目录项 16B：宽、高（0 表示 256）、颜色数、保留、`hotSpotX`（2B 小端，ICO 此处为 planes）、`hotSpotY`（2B 小端，ICO 此处为 bitCount）、`bytesInRes`（4B）、`imageOffset`（4B）；
  - 数据通常为 PNG 或 DIB/BMP（DIB 为 XOR+AND 掩码，高度字段是实际的两倍），热点必须 `< width/height`；解析器输出统一的 `CursorFrame(bitmap, hotspotX, hotspotY, delayMs)`。
- **ANI**（RIFF `ACON`）：
  - 块结构：`anih`（36 字节头：帧数 `numFrames`、步数 `numSteps`、宽、高、`numJiffRates` 等）、`LIST fram`（包含 `icon` 子块序列）、`rate`（每项 4B，单位 **1/60 秒**，即 `delayMs = jiff * 1000 / 60`）、`seq `（播放顺序索引，值必须 `< numFrames`）；
  - 安全限制：RIFF chunk size 不得越界（防整数溢出用 `long` 计算偏移）、递归 LIST 深度 ≤4、`numFrames ≤256`、单图标 ≤256×256、播放序列循环长度 ≤1024；拒绝损坏文件而非部分容错越界读。
- 转换流水线：`CUR/ANI/GIF/PNG` → 规范化 `CursorTheme`（内部私有目录、限制尺寸与帧率、SHA-256 记录）→ 同时可导出到系统层或内层渲染器。

## 5. 插件权限映射与验收

- Bongo Cat 所需权限：`read:input_events`（中危：只能看到按键码/鼠标动作，**不得读取文本输入内容**，密码框或聊天输入时默认屏蔽字符内容，仅发送动作类别）与 `overlay:render_in_game`（低危，限 `:game` 覆盖层）。
- 鼠标指针所需权限：`overlay:modify_pointer`（中危）。
- 性能验收：开启 Bongo Cat + 动态指针后，在 T-15/T-19 基准场景对比关闭态的 P99 帧时间增量 <0.5ms，输入事件额外分发耗时 P99 <0.2ms（`[待验证-真机]`）。
