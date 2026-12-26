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
| **Gradle** | **9.5.0** | ✅ **已升级为字面值证据**：run `51955305140` 的 `ui-prototype-build-info/toolchain.txt` 中 `gradle-wrapper.properties` → `distributionUrl=https\://services.gradle.org/distributions/gradle-9.5.0-all.zip`（与先前基于 `gradle_utils.dart` 常量 `templateDefaultGradleVersion='9.5.0'` 的推断一致） |
| Kotlin Gradle Plugin | 2.4.20 | ✅ 同上 artifact：`settings.gradle.kts` → `id("org.jetbrains.kotlin.android") version "2.4.20" apply false` |
| JDK 补全 | `openjdk 17.0.21.1` / Temurin-17.0.21.1+2 | ✅ 同上 artifact `## java` 段字面值 |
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

⚠️→✅ **已验证**：以上步骤在 run `51955305140`（提交 `f4d968a`）上全部 `completed / success`，两个 job 全绿：

| 步骤 | run `51955305140` 结果 |
|---|---|
| `Set up Flutter (pinned)`（3.50.4） | success（两个 job 均用 3.50.4，无 stable 漂移） |
| `Enforce landscape orientation in AndroidManifest` | success；artifact 中 `## manifest orientation` → `6:        <activity android:screenOrientation="sensorLandscape"` |
| `Record toolchain versions (build record)` | success（详见 §2 的字面值证据） |
| `Upload build record (toolchain versions)` | success，artifact `ui-prototype-build-info` id `17915100867`，1493 字节，保留 30 天 |
| `analyze` + `test`（含新增的 main.dart 横屏调用与 glass_tokens 新参数） | success（既有 widget 断言未被破坏） |

## 6. 第五轮构建记录（横屏 + 透亮度调参版，真机验证用）

> 基线 APK（§1）**不动**；本记录是新的独立产物。

| 项 | 值 |
|---|---|
| 提交 | `f4d968a`（`main`，已推送） |
| CI run | `51955305140`（`flutter-prototype-ci`，两个 job `completed / success`） |
| artifact `ui-prototype-debug-apk` | id `17915100866`，42,129,260 字节（zip） |
| artifact `ui-prototype-build-info` | id `17915100867`，1,493 字节 |
| 本机路径（已下载） | `/storage/emulated/0/Download/ui-proto-apk-v2/app-debug.apk`（配套 `ui-prototype-debug-apk.zip`、`SHA256SUMS.txt`） |
| APK 大小 / **APK SHA256** | 76,900,954 字节 / **`0c98f202f14320b73deba065a9134d9b0851238ef5e0748229c869aa6f794a09`** |
| zip SHA256 | `11563481b18271cbb64da6b1f7f1a14c1ea240545a8933d523d0aee70db09c37`（`unzip -t` 通过，APK 条目 OK） |
| APK 内 manifest 核对 | apktool 解包后 `AndroidManifest.xml` 第 14 行 `<activity ... android:screenOrientation="sensorLandscape" ...>`（**CI/静态证据；真机横屏实效未测**） |
| 本轮改动 | 强制横屏（Dart `SystemChrome` + manifest `sensorLandscape`）；非 off 档 blur 22/14/8 → 18/12/6，panelFill α 深 0.36→0.24 / 浅 0.48→0.34，rim 0.34/0.22/0.12 → 0.42/0.28/0.16，border α 0.28→0.34 |
| 真机状态 | **未装机验证**（帧率 / 温度 / 功耗 / 观感全部未测，见 `REAL_DEVICE_TEST_REPORT_TEMPLATE.md`） |

> 本记录的「真机观感是否达预期」结论唯一入口是 `docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`，禁止估算填数。