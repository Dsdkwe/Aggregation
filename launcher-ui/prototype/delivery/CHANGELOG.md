# CHANGELOG

## v2 — ROUND2 视觉 / 布局 / 沉浸式重做

### 身份（D1 / D2 / D5 / D8）

- 包名从 `com.example.aggregation_ui_prototype` 固定为 `com.dsdkwe.aggregation`。
- 新增 `android_overlay/kotlin/MainActivity.kt` 与 `tools/apply_android_overlay.py`：
  在 CI 现场生成的 Android 工程上定点注入 namespace / applicationId / signingConfigs /
  debug 签名 / `androidx.core:core-ktx` / screenOrientation / 沉浸式 MainActivity。
- 签名口令**只走环境变量**（`System.getenv`），不在仓库里生成任何明文口令配置文件，不写仓库、不写日志、不进产物。
- D8：四个签名 Secret 任一缺失即直接失败，不再退回随机 debug 身份。
- 新增 `tools/verify_apk_identity.py`：对成品 APK 反查包名 + v2 签名证书 SHA256，
  写进 `BUILD_INFO.txt`，并可与上一次的指纹比对。
- 首次切换包名/证书 → **仍需卸载一次旧包**（见 README）。

### 视觉（液态玻璃 v2）

- 新增 `lib/theme/glass_role.dart`：五角色（chrome / panel / card / inner / solid）与
  blur / 折射 / 圆角 / 填充表，外加 `GlassLayerBudget`（单页 backdrop 上限）。
- `GlassTokens.forRole(...)` 让每个角色拿到自己的 blur / fill / accentMix。
- 修正真 backdrop 被嵌套滥用的问题：只有 chrome 与 panel 创建 backdrop，card/inner/solid 不走着色器。

### 布局与配色

- 设置页改为横屏两栏：左侧 5 个分类，右侧内容。
- 新增 `lib/theme/layout_metrics.dart`、`lib/widgets/perf_panel.dart`。
- `app_theme.dart` 重做：`ColorScheme.fromSeed(..., fidelity)` + 显式覆盖，
  `onSurfaceVariant` 改为不透明色以便对比度可计算；新增 chip / segmented / slider 主题。
- 新增 `test/glass_contrast_test.dart`（160 组合断言）与 `test/shell_smoke_test.dart`（横屏冒烟 + 无溢出）。

### 横屏沉浸

- `MainActivity.kt`：`WindowCompat.setDecorFitsSystemWindows(false)`、
  透明状态栏/导航栏、cutout 模式、`BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE`，只隐藏导航栏。
- Manifest：`android:screenOrientation="sensorLandscape"`。
- Dart 侧不调 `SystemChrome.setEnabledSystemUIMode`，只用 `MediaQuery.viewPaddingOf` 避让 insets。

### 交付

- CI 产出 `Aggregation-UI-Prototype-v2.zip`（APK + 校验和 + 文档 + 构建记录）。
- 打包前用硬断言禁止敏感材料入包（命中即 CI 失败）。

### 已知未验证

- 本机无 Flutter/Dart 工具链，`flutter analyze` / `flutter test` / 真机横屏与玻璃观感
  全部以 CI 与真机回填为准；本版不得据此宣称「已通过真机验证」。
