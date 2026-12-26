# `launcher-ui` — Flutter 启动器主界面模块

当前状态（2026-12-26 第三轮更新）：**技术栈已由 D-UI-01 裁决为 Flutter（ADR-0020，待发起人书面签字）**；已有一个**视觉原型工程** `prototype/`（无业务逻辑），业务工程尚未落地。

- 工具链更正：**本机没有 Flutter/Dart**（`which flutter dart` 无输出），不存在「Flutter 3.0.0 过旧」的可用工具链；构建/分析/测试一律走 GitHub Actions（`.github/workflows/flutter-prototype-ci.yml`）。
- 原型目录：`prototype/`（详见下节）。它**不含**任何业务逻辑、不调用 `ControlApi`，只验证视觉与降级路径。

## 职责
- 实例列表、实例详情/设置、账号登录引导、下载与修复进度（含醒目的 **`待修复（N 项）`** 角标与 `BLOCKED` 阻断原因）、驱动与图形后端配置页、系统访问授权管理、插件市场与权限确认页、Agent 授权与确认票据弹窗。
- 消费不可变 `ViewState`，通过版本化 `ControlApi`（MethodChannel 调用 + EventChannel 订阅）与原生应用层通信。
- 维护 Design Tokens（颜色、8dp 间距阶梯、圆角、字号、动效曲线与时长）与主题接口；视觉结构与主题分离，未来可选液态玻璃主题用 Flutter 自绘/shader 实现并提供低性能降级开关。

## 明确禁止（硬边界）
- **不写** JVM 参数拼接、`-Xmx` 计算、GC 探针执行、ELF 解析、sysfs 读写、Vulkan 实例创建或 SHA/Ed25519 签名验证代码（只展示底层返回的校验结果）。
- 不渲染游戏画面，不处理游戏触控/鼠标映射；游戏输入与高帧率画面完全在原生 `:game` 进程（ADR-0002）。
- 不把“GitHub 下载”“签名通过”直接渲染成“安全已认证”——必须展示公钥指纹、信任级别与权限确认态（BANNED 不显示忽略按钮）。
- 游戏强杀后不显示“运行中”僵尸状态；未验证的 ZGC/超分/PanVK 开关必须显示“当前运行时未支持/未验证”而非可点假开关。

## 计划依赖方向
`launcher-ui` → 平台通道 `ControlApi` DTO → `runtime-manager` 应用层。不直接依赖其它 9 个底层模块的内部实现。
设计参考：`docs/architecture/01_REQUIREMENTS_SPECIFICATION.md`（`REQ-UI-*`）、`DEVELOPMENT_RULES.md`、T-18 `docs/ui/DESIGN_TOKENS.md`（待草图确认）。

## `prototype/` — Liquid Glass 视觉原型（D-UI-01 验证用，2026-12-26）

目的：验证横屏主界面、液态玻璃按钮与面板、玻璃底部导航、设置页面、主题切换、低端设备降级六项；
**展示层（presentation）专用，无业务逻辑、无 `ControlApi` 调用、无网络/文件访问**。

分层（依赖方向严格单向 `pages → glass/theme → state`）：

| 目录 | 内容 | 说明 |
|---|---|---|
| `shaders/glass_refract.frag` | 折射 + 三通道色散 + 内缘高光 | `#version 460 core` + `flutter/runtime_effect.glsl`；**uniform 顺序是硬契约**：首个 `vec2` 与首个 `sampler2D` 由引擎填，Dart 侧不设；`IMPELLER_TARGET_OPENGLES` 需 y 翻转 |
| `lib/glass/glass_quality.dart` | `GlassQuality{off,lite,balanced,full}` + `DeviceProbe`（核数/内存）+ `pickGlassQuality()` | 阈值是**初值**，待真机实测调整；探测失败一律落 fallback，不抛错 |
| `lib/glass/glass_engine.dart` | `GlassEngine.instance`（单例）、`warmup()`、`refraction()` | 用 `ui.ImageFilter.isShaderFilterSupported`（= `_impellerEnabled`）探测；任一条件不满足 **返回 `null`**，由 Widget 回退 blur+tint，不抛异常 |
| `lib/glass/glass_widgets.dart` | `GlassPanel` / `GlassButton` / `GlassBottomNav` / `GlassNavItem` | `off` 档走纯色 Container，不用 `BackdropFilter`；`full` 且支持时 `ImageFilter.compose(blur, shader)` |
| `lib/theme/glass_tokens.dart` | `GlassTokens extends ThemeExtension` | blurSigma / refractPx / dispersion / rimAlpha 按档位取值；实现 `copyWith`/`lerp` |
| `lib/state/ui_settings.dart` | `UiSettings extends ChangeNotifier` | 原型**唯一**可变状态：`quality` / `themeMode` / `accent`；用户手动选档后覆盖设备默认 |
| `lib/pages/` | `home_shell`（背景 + `IndexedStack` + 底部玻璃导航）、`main_page`（按需求 §2 锚点）、`settings_page`（外观/画质/预览/运行环境只读区） | 未实现的页用占位页，不放假状态 |
| `test/` | `glass_quality_test.dart`（纯逻辑）、`shell_smoke_test.dart`（2400×1080 横屏 widget 冒烟） | 均为单元/widget 测试，**不代表真机可用** |

依赖策略：**零外部 UI 依赖**（仅 `flutter` SDK + `flutter_lints`）。`fluid_glass`（`AndroidLiquidGlass` 的 Dart 移植）作为候选库记录在案，是否引入待真机性能实测后决定。

验证通道：`.github/workflows/flutter-prototype-ci.yml`（`flutter analyze` + `flutter test` + `flutter build apk --debug --target-platform android-arm64`）。
经 `flutter create` 生成的 `android/` **不入库**（在 CI 运行器内生成）。

**CI 首次结果（2026-12-26，`flutter-prototype-ci` run `51948139328`，commit `337c01b`）= 两个 job 全 `success`**：`analyze-and-test`（`flutter pub get` / `flutter analyze` / `flutter test` 全过）与 `android-debug-apk`（`flutter create` 生成 android 脚手架 → **`impellerc` 编译 `.frag` 成功** → debug APK 产出，artifact `ui-prototype-debug-apk` 40.18 MB，arm64）。

**仍未验证**：本机（Android + proot Ubuntu）无 Flutter/Dart，**Dart 代码从未本地编译**（编译只在 CI 上发生）；**真机 Impeller 下的帧率 / 功耗 / 发热与降级观感全部未实测**（APK 已在下载，尚未装机）。

### 第五轮（2026-12-26）：真机验证底座（暂缓新功能）
- **工具链版本锁定**（已改，✅ run `51955305140` 验证通过，两 job 均用 3.50.4）：`.github/workflows/flutter-prototype-ci.yml` 两个 job 的 `subosito/flutter-action@v2` 从 `channel: stable` 改为 **`flutter-version: 3.50.4`**（= run `51948139328` 实测通过版本）→ Dart 随之锁为 3.14.4；Gradle **9.5.0 / AGP 9.3.1 / Kotlin 2.4.20** 已由 `ui-prototype-build-info` artifact 取到字面值证实。
- **强制横屏（双保险）**：① `lib/main.dart` 在 `ensureInitialized()` 后调 `SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])`；② CI 在 `flutter create` 之后给生成的 `AndroidManifest.xml` 首个 `<activity>` 追加 `android:screenOrientation="sensorLandscape"`（run `51955305140` artifact 证据：`6: <activity android:screenOrientation="sensorLandscape"`）。→ ✅ CI 侧已验证，**真机确认仍待做**。
- **玻璃透亮度（未验证的调参）**：`glass_tokens.dart` 非 off 档 `panelFill` α 深 0.36→**0.24** / 浅 0.48→**0.34**；`blurSigma` 22/14/8→**18/12/6**；`rimAlpha` 0.34/0.22/0.12→**0.42/0.28/0.16**；`borderAlpha` 0.28→**0.34**；`off` 档未动。
- **`fluid_glass` 取舍**：兼容（`5DK ^3.13.0` / `flutter >=3.47.0`）但**本轮不引入**，维持零外部 UI 依赖 → `docs/ui/FLUID_GLASS_EVALUATION.md`。
- **新增 CI 步骤**：`Record toolchain versions (build record)` + artifact `ui-prototype-build-info`（把 gradle-wrapper / AGP / manifest 横屏行留证）。
- **基线产物已封存**（不可覆盖）：`/storage/emulated/0/Download/ui-proto-baseline/app-debug-337c01b-run51948139328.apk`，SHA256 `d0de921600b202ca2c7534cea4b63da3487c717a2c689951c3e12f7830d4ad20`。
- 文档：`docs/ui/GLASS_QUALITY_TIERS.md`、`docs/ui/FLUID_GLASS_EVALUATION.md`、`docs/ui/BUILD_RECORD_337c01b.md`、`docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`、`docs/ui/ADR-0017_0020_REVIEW_DRAFT.md`。
- **第五轮 APK 已就绪（未装机）**：`/storage/emulated/0/Download/ui-proto-apk-v2/app-debug.apk`（76,900,954 B，SHA256 `0c98f202f14320b73deba065a9134d9b0851238ef5e0748229c869aa6f794a09`，commit `f4d968a` / run `51955305140`）；基线 APK（`d0de9216…`）保持未动。
- **本轮验证状态**：CI 侧 ✅（run `51955305140` 两 job 全绿、artifact 取证）；**真机侧仍全未验证**——横屏实效、透亮度观感、帧率、功耗、温度、降级观感均未实测。