# ADR-0017 / ADR-0020 待审核版本（**未签署，签字栏留空**）

- 生成日期：2026-12-26（第五轮，对应用户清单第 9 条）
- 性质：**待审核稿**。本文只做「把两条 ADR 的现状与未决点整理成一份可评审文件」，**不代表签署**，**未代填任何签字或日期**。
- 原件位置：`AI_CONTEXT/DECISIONS.md` 第 143 行起（ADR-0017）与第 235 行起（ADR-0020）

## 1. 两条 ADR 的当前状态

| ADR | 标题 | 状态（本轮仍如此） |
|---|---|---|
| ADR-0017 | UI 技术基底裁决 —— fork ZalithLauncher2（Kotlin + Jetpack Compose），附录「采用 Flutter 实现」作废 | **Proposed / 待发起人复核签字**；已被 ADR-0020 部分取代 |
| ADR-0020 | D-UI-01 裁决 —— 启动器 UI 技术栈改用 Flutter；Kotlin 保留为系统侧运行时桥 | **Proposed / 待发起人书面签字** |

两者是**互斥二选一**（A = Kotlin+Compose / fork ZL2；B = Flutter 新建）。本轮未得到任何书面签署，故状态**不得**改成 Accepted。

## 2. 本轮（第五轮）新增事实，对 ADR-0020 的「未验证」清单的影响

| ADR-0020 原「未验证 / 待定」项 | 第五轮状态 |
|---|---|
| `subosito/flutter-action@v2` 的 `channel: stable` 未锁版本，待发起人决定是否写死 `flutter-version` | **已闭环**：两个 job 均锁定 `flutter-version: 3.50.4`（见 `docs/ui/BUILD_RECORD_337c01b.md` §4）；该值 = run `51948139328` 实测通过版本 |
| 真机 Impeller 下的帧率 / 功耗 / 发热 | **仍未验证** —— 但已提供 `docs/ui/REAL_DEVICE_TEST_REPORT_TEMPLATE.md` 作为唯一允许的数据入口 |
| 降级档位的实际观感 | **仍未验证** —— 已把四档参数的当前取值与 GPU 开销结构性说明写入 `docs/ui/GLASS_QUALITY_TIERS.md` |
| `pickGlassQuality` 阈值为初值 | **仍为初值**（≥8核&≥6G→full，≥6&≥4G→balanced，≥4&≥2G→lite，否则 off） |
| `fluid_glass` 是否引入 | **已有结论**：兼容但本轮不引入，维持零外部依赖（见 `docs/ui/FLUID_GLASS_EVALUATION.md`）；复议条件已写明 |
| 本机无 Flutter/Dart、Dart 代码只在 CI 编译 | 未变化（仍如此） |

另外本轮新增实现项的验证状态（**CI 已验证 ≠ 真机已验证**）：

| 实现项 | CI 状态（run `51955305140`，提交 `f4d968a`） | 真机状态 |
|---|---|---|
| CI 步骤 `Enforce landscape orientation in AndroidManifest`（`android:screenOrientation="sensorLandscape"`） | ✅ success，artifact 第 6 行可证 | 仍待真机 |
| CI 步骤 `Record toolchain versions` + artifact `ui-prototype-build-info` | ✅ success（id `17915100867`） | 不适用 |
| `lib/main.dart` 的 `SystemChrome.setPreferredOrientations(...)` | ✅ `analyze` + `test` 通过（能编译） | **横屏实效仍待真机确认** |
| `glass_tokens.dart` 透亮度调整 | ✅ 编译与既有断言未被破坏 | **观感仍待真机确认**（未经真机验证的取值） |
| `docs/ui` 四份文档 + 本评审稿 | 入库随 `f4d968a` 之后提交 | 不适用 |

## 3. 需要发起人裁决的三项（仅列选项，不代选）

1. **ADR-0020 是否签署**：☐ 确认采用 Flutter（ADR-0020）　☐ 改回 A（Kotlin+Compose / fork ZL2）
2. **ADR-0017 处置**：☐ 依 ADR-0020 视为被取代（保留其事实核查作为依据）　☐ 维持原裁决并作废 ADR-0020
3. **`fluid_glass` 引入**：☐ 保持不引入（本轮默认）　☐ 现在引入并重跑 CI + 真机验证

## 4. 签字栏（**留空，助手不得代填**）

- ADR-0017 复核结论：☐ A（Kotlin+Compose / fork ZL2）　☐ B（Flutter 新建）
  - 发起人签字：____________　日期：____________
- ADR-0020 确认结论：☐ 确认采用 Flutter　☐ 改用 A
  - 发起人签字：____________　日期：____________