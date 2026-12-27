# Aggregation UI 原型 · 第二轮重构方案（**待发起人确认，尚未改代码**）

- 编写日期：2026-12-27（第六轮）
- 状态：**Proposed / 待发起人书面确认**。本轮**只做审计 + 方案**：未改 `launcher-ui/prototype/lib/**`、未改 `shaders/glass_refract.frag`、未改 `.github/workflows/flutter-prototype-ci.yml`、未生成任何新 APK。
- 结论纪律：所有「事实」标注来源；**未在真机上测量的数字一律不写**（本轮真机数据仍为零，仅做了只读的 `wm size/density`、`dumpsys`、APK 静态解析）。

## 本目录文件

| 文件 | 对应用户要求 |
|---|---|
| `01_UI问题分析.md` | ① 当前 UI 问题分析（含代码根因定位 + 设备实测参数） |
| `02_修改文件清单.md` | ② 修改文件清单（新增 / 修改 / 待裁决） |
| `03_包名与签名方案.md` | ③ 包名与签名修改方案（含「现项目已有正式包名」的核查结果） |
| `04_液态玻璃设计系统v2.md` | ④ 液态玻璃设计参数方案（分层 Glass Material、四档、文字对比度、去紫） |
| `05_横屏沉浸模式方案.md` | ⑤ 横屏沉浸模式实现方案（WindowInsetsController） |

**五份正文均已落盘（2026-12-27，共约 855 行 / 57 KB）。本轮到此为止，等你对下表 D1–D8 给一句确认再动手改代码。**

## 必须由你裁决的 8 件事（确认后我才动手）

| # | 决策点 | 我的建议 |
|---|---|---|
| **D1** | **包名**：仓库 fork 侧**已有正式包名 `com.dsdkwe.aggregation`**；你本轮建议的是 `com.davadtt.aggregation`；现在原型是 `com.example.aggregation_ui_prototype` | 见 `03` 的三选一表。建议 **B：`com.dsdkwe.aggregation.prototype`**（原型阶段稳定且可与 fork APK 并存；正式合流时再改回 `com.dsdkwe.aggregation`）。若你要与 fork 完全统一则选 A；若坚持 `com.davadtt.aggregation` 需同时裁决 fork 的 applicationId |
| **D2** | **签名密钥由谁生成** | 你本机用 `keytool` 生成更稳（私钥不经我手）；若你同意，也可由我在本机 Ubuntu 生成并只输出 base64 给你贴进 GitHub Secrets（我**不会**把它写进仓库/日志）。两种都可，需你一句明确指令 |
| **D3** | 四档命名改为 `Full / High / Medium / Low`（现为 `full / balanced / lite / off`） | 照办，`full→Full`、`balanced→High`、`lite→Medium`、`off→Low`（Low 保留「无 blur / 无 shader」语义），同步改测试文本 |
| **D4** | 是否新增**性能观测面板**（真实帧时间采样：平均/ p95 / jank 计数，可切档对比） | 建议加（原型内、默认折叠、无第三方依赖）。这是「记录 GPU 开销与功耗」唯一不造假的办法 |
| **D5** | Android 工程形态：**overlay 文件入库**（`android/` 仍由 CI `flutter create` 生成，再用我们的文件覆盖） vs 整个 `android/` 入库 | 建议 overlay：仓库里没有 gradle wrapper 二进制，整目录入库需要连 wrapper 一起进 Git；overlay 已足够固定包名/签名/Manifest/MainActivity |
| **D6** | 设置页是否改成 ZL2 式**左分类 + 右内容两栏**（参考你贴的截图：渲染设置/游戏设置/控制设置/手柄设置） | 建议改；这是「玻璃卡片过于密集」的结构性解法，不是靠调参能解决 |
| **D7** | 交付目录：新 `Aggregation-UI-Prototype-v2.zip` 落地后，旧的两个目录（`ui-proto-baseline/`、`ui-proto-apk-v2/`）是否删掉 | 建议：新 zip 验收通过后删旧目录，只保留**一个** zip（本轮先不动旧目录，因为基线条目仍是对照物） |
| **D8** | CI 在 **Secrets 缺失时直接失败**（不再回退到每次随机生成的 debug keystore） | 建议直接失败——回退就是本次身份问题的根源 |

## 本轮不做的事（明确写死）

- 不改任何业务逻辑；不引入第三方 UI 依赖（`fluid_glass` 复议条件仍未触发，见 `docs/ui/FLUID_GLASS_EVALUATION.md`）。
- **不代填 ADR-0017 / ADR-0020 的签字栏**，状态维持 `Proposed / 待发起人书面签字`。
- **不编造任何帧率/功耗/温度/观感数据**；真机回填入口仍是 `docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md`。
- 不删除原型现有任何功能（主题模式、主题色、四档画质、设备读数、shader 状态、预览区、底部导航 4 项、主界面 6 个锚点全部保留）。