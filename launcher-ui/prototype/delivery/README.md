# Aggregation UI 原型 v2（ROUND2 视觉/布局/沉浸式重做）

本包是 `launcher-ui/prototype` 的 v2 交付物，包含一个已签名的 arm64 调试 APK 与全部校验材料。
**本包只用于原型验证，不是可玩版本；里面没有任何游戏逻辑。**

## 一、安装须知（必读，只有第一次需要）

| 项 | 值 |
|---|---|
| 包名 | `com.dsdkwe.aggregation` |
| 签名身份 | 固定上传签名，证书 SHA256 见 `BUILD_INFO.txt` |
| ABI | arm64-v8a |
| 方向 | 强制横屏（sensorLandscape） |

> **本机如果还装着上一轮的 `com.example.aggregation_ui_prototype`（证书 `31bdcd25…`），这一版仍然必须先把旧包卸载掉一次。**
> 原因：包名与签名身份都换了，`adb install -r` 一定会以 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` 失败——这是预期行为，不是包坏了。
>
> 从 v2 开始，之后每次 CI 出的包都沿用同一个包名与同一张证书，**可以互相覆盖安装**（这是 D1/D2 的目的）。
> 请用 `BUILD_INFO.txt` 里的 `cert_sha256` 自证：两次构建的证书一致 → 能覆盖安装。

卸载旧包命令：

```sh
adb uninstall com.example.aggregation_ui_prototype
adb install -r app-debug.apk
```

## 二、本版做了什么

1. **视觉系统 v2**：液态玻璃按「角色（role）」分级——chrome / panel / card / inner / solid，只有 chrome 与 panel 真正走 backdrop 与折射着色器，card/inner/solid 只用纯色填充（C4 嵌套禁用）。
2. **布局**：设置页改为横屏两栏（左分类 / 右内容），侧栏与内容区统一用 `layout_metrics.dart` 的度量常量；修复上一轮小高度下的溢出。
3. **对比度**：新增 `test/glass_contrast_test.dart`，对「亮度 × 玻璃档位 × 角色 × 4 个强调色」共 160 组合断言正文 ≥ 4.5、次级文字 ≥ 3.0。
4. **横屏沉浸**：MainActivity 用 `WindowCompat` 隐藏导航栏 + `sensorLandscape`，Dart 侧不调 `SystemChrome.setEnabledSystemUIMode`，只用 `MediaQuery.viewPaddingOf` 避让。
5. **稳定身份**：包名固定 `com.dsdkwe.aggregation`，debug 与 release 都用同一张上传证书；CI 内用 `tools/verify_apk_identity.py` 对成品 APK 反查包名与 v2 证书 SHA256 并断言。
6. **低端降级**：设置 → 玻璃画质 可选 High / Medium / Low / Off（枚举仍为 full / balanced / lite / off）。

## 三、包里有什么

| 文件 | 说明 |
|---|---|
| `app-debug.apk` | 已签名 arm64 调试包 |
| `SHA256SUMS.txt` | 上面每个文件的 SHA256，自检用 |
| `README.md` | 本文件 |
| `CHANGELOG.md` | 版本变更 |
| `TEST_REPORT_TEMPLATE.md` | 真机测试回填表（**只准真机实测，不许估算**） |
| `BUILD_INFO.txt` | run id / commit / 工具链版本 / 包名 / 证书 SHA256 / APK SHA256（不含任何私密材料） |

## 四、自检

```sh
sha256sum -c SHA256SUMS.txt
cat BUILD_INFO.txt
```

如果 `sha256sum -c` 全过，且 `BUILD_INFO.txt` 里的 `cert_sha256` 与上一次构建一致，那么这次包可以覆盖上一次的。
