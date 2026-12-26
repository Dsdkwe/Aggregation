# 原型构建记录与工具链版本锁定（对应用户清单第 2 / 4 / 8 条）

- 记录日期：2026-12-26（第五轮）
- 适用工程：`launcher-ui/prototype`（Flutter 液态玻璃 UI 原型）
- 唯一测试产物基线：**已封存，不得覆盖**（见 §3）

## 1. 基线构建记录（首个全绿构建）

| 项 | 值 |
|---|---|
| 提交 | `337c01b`（`main`） |
| 工作流 | `.github/workflows/flutter-prototype-ci.yml` |
| CI run | `51948139328`（`completed / success`，两个 job 全绿） |
| artifact | `ui-prototype-debug-apk`，id `17912635524`，过期 `2027-01-09T12:35:20Z` |
| artifact 大小 | 42,128,319 字节（zip），内含 `app-debug.apk` |
| zip SHA256 | `e1135c401c2368910a5689ac033fee0d8c9840811c8ac0d438679f3f1f7db88b` |
| APK 大小 | 76,900,702 字节 |
| **APK SHA256** | **`d0de921600b202ca2c7534cea4b63da3487c717a2c689951c3e12f7830d4ad20`** |
| 构建类型 | `flutter build apk --debug --target-platform android-arm64`（仅 arm64-v8a） |
| 用途 | **仅原型验证**，不用于发布 |

## 2. CI 实际使用的工具链版本（`[已验证-CI 日志]`）

来源：run `51948139328` 的 `analyze-and-test / 4_Toolchain versions.txt` 步骤日志，以及 APK 内 `META-INF/com/android/build/gradle/app-metadata.properties`。

| 组件 | 版本 | 证据强度 |
|---|---|---|
| Flutter | **3.50.4**（channel stable，repo `flutter/flutter.git`） | 日志字面值 |
| Flutter 安装路径 | `/opt/hostedtoolcache/flutter/stable-3.50.4-x64/flutter` | 日志字面值 |
| Framework revision | `fd84ba6db8`（2026-12-18 15:50:26 -0800） | 日志字面值 |
| Engine | hash `6aa67838bbe1e919781ec2a6ce134be17d726f7e`，revision `9cd60c2018` | 日志字面值 |
| Dart | **3.14.4**（stable，linux_x64） | 日志字面值 |
| DevTools | 2.61.0 | 日志字面值 |
| JDK | 17（temurin，`actions/setup-java@v4`） | 工作流定义 + 日志 |
| **AGP（Android Gradle Plugin）** | **9.3.1** | APK 内 `META-INF/com/android/build/gradle/app-metadata.properties` 字面值 `androidGradlePluginVersion=9.3.1` |
| **Gradle** | **9.5.0**（`flutter create` 模板默认） | ⚠️ **推断**：CI 日志未见 Gradle 版本字面值；依据 Flutter `3.50.4`（commit `fd84ba6db8`）`packages/flutter_tools/lib/src/android/gradle_utils.dart` 的常量 `templateDefaultGradleVersion='9.5.0'`。本轮已在 CI 加「Record toolchain versions」步骤，**下一次 run 的 `ui-prototype-build-info` artifact 会给出 `gradle-wrapper.properties` 字面值**，届时以新证据替换本行为 `[已验证-CI 日志]` |
| Kotlin Gradle Plugin | 2.4.20（模板默认 `templateKotlinGradlePluginVersion`） | 同上（模板常量推断） |
| compileSdk / minSdk / targetSdk | 36 / 24 / 36（Flutter `FlutterExtension.kt` 模板默认） | 上游源码 |
| NDK | `28.2.13676358`（模板默认） | 上游源码 |

> 说明：`flutter create` 生成的 `android/` 不入库，所以 gradle wrapper 与 AGP 版本只在 CI 运行器内存在；本轮为此新增了构建记录采集步骤与 artifact（`ui-prototype-build-info`）。

## 3. 基线 APK 封存位置（禁止覆盖）

| 项 | 值 |
|---|---|
| 本机路径 | `/storage/emulated/0/Download/ui-proto-baseline/app-debug-337c01b-run51948139328.apk` |
| 文件名含义 | `app-debug-<commit>-run<ci-run-id>.apk` |
| 拷贝方式 | `cp -p`（保留时间戳），**原 `ui-proto-apk/app-debug.apk` 保持不动** |
| 配套校验文件 | 同目录 `SHA256SUMS.txt`（含 APK 与 zip 两条） |

后续任何重建产物请另起文件名（含 commit / run id），**不要写回上面这个路径**。

## 4. 版本锁定（对应用户清单第 4 条）

`flutter-prototype-ci.yml` 的两个 job 均已从 `channel: stable` 改为：

```yaml
- name: Set up Flutter (pinned)
  uses: subosito/flutter-action@v2
  with:
    flutter-version: 3.50.4
    channel: stable
    cache: true
```

- 锁定值 = 本轮实测通过（run `51948139328`）的 **3.50.4**；同时保留 `channel: stable` 仅作 tag 解析上下文（`flutter-version` 决定实际下载的 release）。
- 效果：`stable` 通道今后升级不会再改变构建结果 —— 要升级 Flutter 必须**显式改这个数字**并重新跑一遍 CI + 真机验证。
- Dart 随 Flutter 捆绑，锁定 Flutter 即锁定 Dart 3.14.4。
- Gradle / AGP 由 `flutter create` 模板决定，**同样随 Flutter 版本锁定**（3.50.4 → Gradle 9.5.0 模板 / AGP 9.3.1）。

## 5. 本轮新增的 CI 步骤（对第 8 条的工程化）

| 步骤 | 作用 |
|---|---|
| `Set up Flutter (pinned)` | 锁定 Flutter 3.50.4 |
| `Enforce landscape orientation in AndroidManifest` | 给 `flutter create` 生成的 `AndroidManifest.xml` 首个 `<activity>` 追加 `android:screenOrientation="sensorLandscape"`，与 Dart 侧 `SystemChrome.setPreferredOrientations` 双保险（对应用户「进去直接自动横屏，不受系统强制竖屏影响」） |
| `Record toolchain versions (build record)` | 把 `flutter --version` / `dart --version` / `java -version` / `gradle-wrapper.properties` / `settings.gradle.kts` 插件 / `app/build.gradle.kts` / manifest 横屏行写入 `build-info/toolchain.txt` |
| `Upload build record (toolchain versions)` | 上传 artifact `ui-prototype-build-info`（保留 30 天） |

⚠️ 以上新增步骤**尚未在 CI 上跑过**（本轮 commit 推送后才会验证）；在 CI 绿之前，`docs/ui` 里的横屏与构建记录链路都只能标注为「已实现待验证」。