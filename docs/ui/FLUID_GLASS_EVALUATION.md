# `fluid_glass` 依赖兼容性评估（对应用户清单第 3 条）

- 评估日期：2026-12-26（第五轮）
- 评估对象：pub.dev `fluid_glass`（最新版 **0.6.1**，发布于 2026-11-23），仓库 `https://github.com/TIANLI0/FluidGlass`
- **结论先行：兼容，但本轮不引入；维持原型「零外部 UI 依赖」，等真机基线数据后再复议。**

## 1. 兼容性事实（`[已验证-pub API / 源码包]`）

| 项 | 值 | 与当前 CI 基线（Flutter 3.50.4 / Dart 3.14.4）是否匹配 |
|---|---|---|
| `environment.sdk` | `^3.13.0` | ✅ 3.14.4 在范围内 |
| `environment.flutter` | `>=3.47.0` | ✅ 3.50.4 满足 |
| 传递依赖 | `material_ui ^1.11.1`、`cupertino_ui ^1.1.7` | ⚠️ 引入会新增 2 个间接依赖（原型当前为零外部依赖） |
| 渲染后端要求 | README 明示 `ImageFilter.shader` 需 **Impeller**；Skia / web 会被后端夹回（夹回 = 不生效 / 降级） | ⚠️ 与原型自研 shader 同一硬约束，无额外风险 |
| shader 资源 | 自带 14 个 `.frag` + `_sdf.glsl`，`pubspec` 以 `shaders:` 段声明 | ✅ 与现有 `shaders:` 机制一致，`impellerc` 需逐版重新编译验证 |
| 模糊缓存 | README 明示 **Impeller 不缓存模糊蒙版**（Skia 会按 path/sigma 缓存） | ⚠️ 引入后模糊成本特性与本项目自研路径相同，但每面板都走其实现 |
| 代码体量 | 146 个 `.dart`，`lib/` 约 2.1 MB | ⚠️ APK 体积与启动期编译成本上升（未实测） |
| 组件面 | `LiquidButton / LiquidPanel / LiquidBottomTabs / LiquidSettingsSection / LiquidSwitchTile / LiquidSliderTile` | ✅ 覆盖原型需要的大部分玻璃控件 |
| 两条用法约束 | ① Backdrop 实例必须显式传入（无 inherited lookup）；② 包裹玻璃的 `Stack` 须 `clipBehavior: Clip.none` | ⚠️ 会约束页面布局写法 |

## 2. 引入 vs 保持自研（本轮取舍）

| 维度 | 引入 `fluid_glass 0.6.1` | 保持自研（现状：1 个 77 行 `.frag` + 3 个 glass 文件） |
|---|---|---|
| 立刻可用性 | 开箱拿到液态玻璃控件，视觉更接近 `AndroidLiquidGlass` | 只有折射 + 色散 + 内缘高光，控件皮肤需自己调 |
| 依赖面 | +2 个官方 UI 包 + 一个 2.1MB 第三方库 + 其迁移节奏 | **零外部 UI 依赖**（仅 `flutter` SDK + `flutter_lints`） |
| 可验证性 | CI 需新增「该库 `.frag` 在 impellerc 上能编译」这一验证项 | 已有 CI 通过（run `51948139328` 全绿） |
| 降级路径 | 库自带 `isRuntimeShaderSupported()` 降级 | 已有四档 `GlassQuality` + `refraction()==null` 回退，逻辑在本仓库内可控 |
| 风险 | 上游单维护者（TIANLI0）、0.6.x 语义化版本尚年轻；APK 增胖 | 视觉打磨要自己写 shader（成本在本仓库） |
| 本轮指令匹配度 | 用户明确「暂缓大规模新功能 / 先做真机验证」 | ✅ 与本轮指令一致 |

**决定（本轮）**：**不引入**。理由：本轮任务是「先固化基线 + 真机验证底座」，引入新依赖会同时改变依赖面、APK 体积与 shader 资产，破坏「唯一测试产物」的可比性——上一轮的 APK 基线（SHA256 `d0de9216…`）将无法与引入后的产物对照。
**复议触发条件**：真机测试报告显示「自研 shader 的观感/性能不达标（透亮度或帧率）」且「`full` 档在高负载场景下成为瓶颈」时，再开一次「引入 `fluid_glass`」决策；届时须连带评估：
1. 其 14 个 `.frag` 在 Flutter 3.50.4 + impellerc 上是否全部编译通过；
2. 其 `material_ui` / `cupertino_ui` 传递依赖是否会与后续业务 UI 冲突；
3. APK 体积增量与冷启动影响（真机量测）。

## 3. 现状依赖声明

`launcher-ui/prototype/pubspec.yaml` 依依赖：`flutter`（SDK）、`flutter_test`（SDK）、`flutter_lints ^4.0.0`（dev）。
**无任何第三方运行时依赖**——这一点在引入 `fluid_glass` 前不得改变。