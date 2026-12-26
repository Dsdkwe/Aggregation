# 玻璃四档降级策略（`pickGlassQuality`）· 参数与开销说明

- 适用代码：`launcher-ui/prototype/lib/glass/glass_quality.dart`、`lib/theme/glass_tokens.dart`、`lib/glass/glass_engine.dart`、`lib/glass/glass_widgets.dart`
- 版本：2026-12-26 第五轮（对应用户清单第 5 条）
- **纪律声明**：本文的「GPU 开销」栏**只做结构性描述（谁做了多少次 GPU 工作）**，不含任何帧率 / 功耗 / 温度数字。**真机未实测**，任何数值待 `REAL_DEVICE_TEST_REPORT_TEMPLATE.md` 回填后替换。
- **CI 状态（2026-12-26 补）**：本文所述的第五轮取值（blur 18/12/6 等）已随提交 `f4d968a` 经 run `51955305140` 的 `flutter analyze` + `flutter test` 通过（**能编译、既有断言未破坏**）；**真机观感/开销仍为未测**。

## 1. 设备探测与阈值

`DeviceProbe.probe()` 读取 `Platform.numberOfProcessors` 与 `/proc/meminfo` 的 `MemTotal`（KB → MB）。探测失败一律回落（`cores=1, ramMb=0`），不抛异常。

| 档位 | 判定条件 | 说明 |
|---|---|---|
| `full` | `cores >= 8 && ramMb >= 6000` | 本机 v2507a（8 核 / 11G）落此档 |
| `balanced` | `cores >= 6 && ramMb >= 4000` | |
| `lite` | `cores >= 4 && ramMb >= 2000` | |
| `off` | 其余（含探测失败） | |

阈值**是初值**，待真机数据后调整；用户可在设置页手动覆盖设备默认档位（`UiSettings.quality`）。

## 2. 四档参数（2026-12-26 第五轮取值）

`GlassTokens.forQuality()` 实际生效值：

| 档位 | blurSigma | refractPx | dispersion | rimAlpha | borderAlpha | panelFill α (深色 / 浅色) | 折射 shader | 合成路径 |
|---|---|---|---|---|---|---|---|---|
| `full` | 18 | 14 | 0.35 | 0.42 | 0.34 | 0.24 / 0.34 | **启用**（唯一允许） | `ImageFilter.compose(inner: blur, outer: shader)` |
| `balanced` | 12 | 0 | 0 | 0.28 | 0.34 | 0.24 / 0.34 | 不启用 | `BackdropFilter(blur)` |
| `lite` | 6 | 0 | 0 | 0.16 | 0.34 | 0.24 / 0.34 | 不启用 | `BackdropFilter(blur)` |
| `off` | 0 | 0 | 0 | 0 | 0.16 | 0.72 / 0.86 | 不启用 | **不用 `BackdropFilter`**，纯色 `Container` |

第五轮相对上一轮的改动（起因：发起人反馈「玻璃不够透亮」）：
- `blurSigma`：22 / 14 / 8 → **18 / 12 / 6**（降低「磨砂雾感」，提升透过感）
- `panelFill` α（非 off 档）：深色 0.36 → **0.24**，浅色 0.48 → **0.34**
- `rimAlpha`：0.34 / 0.22 / 0.12 → **0.42 / 0.28 / 0.16**（边缘高光加强，避免「变灰板」）
- `borderAlpha`（非 off 档）：0.28 → **0.34**
- **off 档参数未动**（仍是不透明降级，与「透亮」无关，保证低端设备稳）。

`full` 档的 shader 还有四道硬门槛（`GlassEngine.refraction`，任一不满足返回 `null` 并由 Widget 回退 blur+tint，**不抛异常**）：
1. `quality == GlassQuality.full`；
2. `ui.ImageFilter.isShaderFilterSupported` 为真（上游源码：`=> _impellerEnabled`，即 **Skia 后端一律不启用**）；
3. `shaders/glass_refract.frag` 已 `load` 成功；
4. 盒子的逻辑尺寸宽高均 > 0。

## 3. 采样质量（每档实际做了什么）

| 档位 | 模糊采样 | 折射采样 | 显式 FilterQuality |
|---|---|---|---|
| `full` | `ui.ImageFilter.blur(sigma=18, TileMode.decal)`，由 Impeller 执行高斯模糊 pass | `ImageFilter.shader(shader)`，fragment shader 对 backdrop 做 3 通道色散采样（`uDispersion=0.35`） | **未显式指定**，走 `ImageFilter.shader` 默认 `FilterQuality.none`；blur 由引擎内部分辨率*与* sigma 决定 |
| `balanced` | 同上（sigma=12） | 无 | —— |
| `lite` | 同上（sigma=6） | 无 | —— |
| `off` | 无（不建 `BackdropFilter`，省掉整层 backdrop 离屏 pass） | 无 | —— |

shader 侧 uniform 契约（硬约束，勿改顺序）：首个 `vec2` = `uImageSize`、首个 `sampler2D` = `uBackdrop`，由引擎自动填；Dart 侧按名设 `uBoxSize / uRadius / uRefract / uDispersion / uRimColor`。

## 4. GPU 开销（结构性描述，**非实测**）

按「每帧每个玻璃面板需要发生的 GPU 工作」排序：

| 档位 | 每帧 GPU 工作（结构性） | 相对量级（定性，非测量值） |
|---|---|---|
| `off` | 仅普通矩形绘制（一次 alpha 混合） | 最低（与普通 `Container` 相同） |
| `lite` | 1 次 backdrop 离屏采样 + 1 个高斯模糊 pass（σ=6，可视模糊半径小、kernel 短）+ 1 次合成 | 低 |
| `balanced` | 同上（σ=12，kernel 更长，模糊 pass 成本随 σ 增长） | 中 |
| `full` | 上述模糊 pass **+** 1 次 fragment shader 全表面采样（含色散多 tap，`refractPx=14` 决定偏移半径）+ 1 次合成；**Impeller 不缓存模糊蒙版**（上游 README 明示） | 最高 |

风险点 / 待优化（**均已记录，本轮不改**）：
1. `GlassEngine.refraction()` 在 `LayoutBuilder` 回调里**每次 build 新建 `FragmentShader` 并设置 uniform**，滚动/动画时会持续分配；候选优化是把 shader 实例按「盒尺寸」缓存或复用 `FragmentShader` 仅重设 uniform。
2. 多个 `GlassPanel` 叠加时 backdrop 采样成倍增加；当前主界面可见面板数量有限（面板 + 底部导航），待真机量测。
3. `TileMode.decal` 会让模糊在盒子边缘取不到外部像素；如需「更透亮」可考虑 `clamp`（属外观取舍，待真机看）。

## 5. 验收标准（留给真机测试）

- 四档都必须：不崩溃、不抛异常、`full` 在非 Impeller 下静默回退。
- 帧率 / 功耗 / 温度：**本轮不填任何数字**，由真机测试报告填写后回填到本文。