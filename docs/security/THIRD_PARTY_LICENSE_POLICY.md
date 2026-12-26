# 第三方许可证与版权合规策略（含初始登记表与 NOTICE 模板）

状态：初版基线（2026-12-26）。项目整体许可证待发起人确认（ADR-0001 推荐 **GPL-3.0-only**）。关联 `REQ-PLG-*`、`DEVELOPMENT_RULES.md` §4、风险 R-03。

## 1. 合规总原则

1. **先核对精确 commit 的 LICENSE，再引入代码或二进制**：同一仓库不同历史版本许可证可能不同（例：PojavLauncher 最终快照与 Amethyst 当前 LICENSE 为 LGPL-3.0，但 Pojav 早期 commit 曾为 GPL-3.0；引入旧代码必须核对那个 commit 的许可证文本）。所有核查以固定 commit SHA 为准，不引用浮动 `main` 口头结论。
2. **四类使用方式分开管理**：
   - **A. 源码派生/复制修改**：复制文件保留原版权头与 SPDX 标识；衍生作品整体许可证与义务随之传播；记录上游 URL、commit、原文件路径与本地修改说明（GPL 第 5/7 条等要求标注修改与日期）。
   - **B. 动态链接/独立可替换原生库**：优先用于 LGPL 组件（如 MobileGlues LGPL-2.1、Amethyst/Pojav LGPL-3.0 组件），确保用户可替换该 `.so`（不破坏动态替换机制），随发行提供许可证全文与对应源码获取方式/书面提供源码义务；若修改 LGPL 库本身，必须公开对应修改源码。
   - **C. 独立进程边界**：如自有可独立运行的辅助工具与特定许可组件通过明确文件/IPC 协议交互，减少许可证范围纠缠——但注意 GPL 项目内“独立进程”不构成自动规避 GPL 的万能护身符，架构边界结合法律许可义务审慎评估。
   - **D. 仅参考思想/阅读调研**：阅读源码理解算法思想后独立编写（如 Range 1 字节探测思路、驱动快照思路），不复制大段代码或注释；在文档中注明“设计参考”，无衍生代码声明义务，但仍保留研究引用链接。
3. **二进制黑盒门禁**：任何 AAR/JAR/`.so`/tar 预编译包进入正式打包配置前，必须回答“源码仓库在哪、精确 commit/tag、许可证、如何合规链接、包内 LICENSE/NOTICE 是否齐全”（任务 **T-19**）。回答不了的上游预编译 AAR 仅可作本地测试对照，不分发。
4. **许可证文本随包分发**：`third_party/licenses/` 保存所有组件原始 LICENSE 全文（非改写摘要），构建生成 `THIRD_PARTY_NOTICES` 放入 APK assets 并在 UI“关于 → 开源许可”可查看。

## 2. 重点许可红线速查

| 许可证/条款 | 主要义务与红线 | 本项目落地规则 |
| --- | --- | --- |
| **GPL-3.0**（FCL、HMCL、ZL2、部分渲染插件如 Ironized Zink 插件代码） | 派生作品须 GPL-3.0 兼容开源并提供对应源码；保留版权声明；不得附加限制下游自由的条款 | 若项目采用 GPL-3.0-only（推荐），复制/修改 FCL 代码合规可行，但须登记文件来源与 commit，发布完整源码；若发起人要求闭源发行则**禁止复制 FCL/HMCL 源码** |
| **ZL2 Section 7 附加条款**（`ZalithLauncher2`） | 衍生版名称不得含 `ZalithLauncher` 或 `ZL`；须醒目标明“非官方修改版”；不得删除版权声明；附带的专有《用户协议》《隐私政策》不在 GPL 授权内，不得复制/捆绑 | 项目名、包名、图标、字符串资源、脚本变量严禁出现 `ZalithLauncher`（“ZalithLauncher 2”仅允许出现在关于页“代码来源致谢/比较说明”等非产品名称语境，并在法务审校时核对 §7 措辞）；**绝不复制 ZL2 的《用户协议》《隐私政策》文件**；UI 用 Flutter 自写不搬 ZL2 Compose UI |
| **LGPL-3.0**（Amethyst、Pojav 最终快照、MobileGlues? 注意：MobileGlues 是 **LGPL-2.1**、VPL） | 保留许可文本、允许用户替换/重链接该库、提供对应源码与修改声明、反规避条款 | 优先动态链接或独立运行时组件方式集成；记录对应源码仓库与构建脚本 commit；不静态塞进不可替换的单一二进制 blob 而不提供 relink 机制 |
| **LGPL-2.1**（MobileGlues） | 动态库方式可独立替换；修改库本身须公开源码；许可全文随附 | 保持 MobileGlues AAR/`.so` 为独立可替换模块，配置通过公开接口而非内嵌修改源码硬编码；若需改源码则 fork 公开 |
| **MIT**（Mesa 主体——含 Turnip/Zink/PanVK/Kopper、Backdrop 若按 Apache 等另核） | 保留版权声明与许可文本 | Mesa 版权与许可文本随驱动包/发行包分发；注意 Mesa 内个别第三方代码子目录可能有各自许可，取 Mesa 源码构建时按其 `LICENSE` 与文档汇总 |
| **BSD-2-Clause**（libadrenotools） | 源码与二进制分发均保留版权与条件免责声明 | 保留 `include/adrenotools` 与源码版权头；`linkernsbypass` 子模块许可证单独核查一并收入 |
| **GPL-2.0 with Classpath Exception**（OpenJDK / HotSpot） | 保留 `LICENSE`、`ASSEMBLY_EXCEPTION`；Classpath Exception 允许与独立 Java 类链接的例外，**修改 JVM 本身并分发须遵守 GPLv2 对应源码义务** | JRE tar/zip 原样或可追溯构建分发，附带 `legal/` 目录与 `ASSEMBLY_EXCEPTION`；自编译补丁仓库公开 |
| **专有 EULA / All Rights Reserved**（Axiom 等闭源 Mod；ZL2 专有协议） | 不授予再分发权 | 启动器与市场**绝不重打包、直链盗链或内置** Axiom jar；仅支持用户本地已合法取得的文件做兼容识别。专有协议文本零复制 |
| **AGPL 或特定网络协议许可**（部分 ZSTD 压缩类 Mod） | AGPL 网络交互与修改源码义务特殊 | 在插件/兼容元数据中标明具体项目与许可证（发起人需在 D-08 确认具体“ZSTD”项目链接），不把其代码直接链入闭源组件 |

## 3. 初始第三方登记表（第一阶段基线）

> 状态说明：`已核 commit LICENSE` 指在本地浅克隆/codeload 源码中核对过 LICENSE 文件；带“子模块/AAR 待核”的必须在 T-19 闭环后才允许进入正式发行包。

| 组件 | 仓库 / 来源 | 已核查版本 / Commit | 核查许可证 | 计划使用方式 | 备注 / 待办 |
| --- | --- | --- | --- | --- | --- |
| FCL（Fold Craft Launcher） | https://github.com/FCL-Team/FoldCraftLauncher | `b39b64cbad0b07b91aad204378d80b35c1014edc` | GPL-3.0 | 源码派生（下载体验、LWJGL/驱动 hook 经验、linkerhook 评估）或思想参考 | 核对子模块（HMCL 核心 GPL-3.0 等）与 `linkerhook`/jniLibs 各自来源；`libvulkan_freedreno.so` 是测试样本，不直接当正式预置驱动分发 |
| ZalithLauncher 2 | https://github.com/ZalithLauncher/ZalithLauncher2 | `be191e5d7c318ce0d8bb99ece44e6d91d7dadd79` | GPL-3.0 + Section 7 附加条款 | 谨慎源码参考/必要模块派生；不使用其品牌与专有协议 | 遵守禁名与“非官方修改版”标注；严禁复制《用户协议》《隐私政策》 |
| Amethyst-Android | https://github.com/AngelAuraMC/Amethyst-Android | `9423d6054115767b56de7ed0b83ed18fc1eba3c2` | LGPL-3.0 | 运行时桥、LWJGL 适配、JRE 启动参考/动态组件 | 当前上游活跃维护分支代表之一；具体 `jre_lwjgl3glfw` 子模块 LICENSE 在 T-19 一并复核 |
| PojavLauncher（最终快照） | https://github.com/PojavLauncherTeam/PojavLauncher | 本地快照调研（见知识库记录） | 最终快照 LICENSE = LGPL-3.0（历史 commit 曾 GPL-3.0） | 运行时桥与输入路径参考/动态组件 | 已存档/低活跃历史基线；引入任何代码按该文件所在 commit 的 LICENSE 登记 |
| libadrenotools | https://github.com/bylaws/libadrenotools | master `driver.h` 等（T-11 锁定精确 commit） | BSD-2-Clause（`linkernsbypass` 子模块许可另核） | 候选动态链接驱动加载库（T-14 与 FCL 方案二选一或并存评估） | 约束 `useLegacyPackaging=true`、内部私有存储、非空句柄不等于成功、turbo 不绕温控 |
| Mesa（Turnip / Zink / Kopper / PanVK） | https://gitlab.freedesktop.org/mesa/mesa 及 Mesa 构建脚本仓库 | 目标构建 tag 在 T-14/T-19 固定 | MIT（含各子目录许可核对） | 自编译或合规可溯源驱动构建，动态 ICD 加载 | Turnip 依赖 `libcutils/libhardware`；Kopper 是 Mesa 中连接 GLX 与 Vulkan WSI 的窗口层 |
| Kopper-Zink AAR / Mesa fork | FCL/ZL2 内置 `kopper-zink-release.aar`；构建来源指向 **AngelAuraMC / Mesa `mesa_zink_kopper` 分支构建链**（第三方许可证文档与社区构建引用，精确 AAR commit 仍待核） | 精确 commit **待 T-19 核实** | Mesa/Zink/Kopper 二进制本体 **MIT**（上游 AAR 内附 `assets/licenses/mesa-licenses.rst`）；外层封装打包仓库若有独立脚本另核 | 候选 OpenGL→Vulkan 呈现封装（或直接用 Mesa Kopper 自行构建替代） | **禁止仅凭 MIT 就闭眼打包预编译 AAR**：T-19 必须解包 AAR 核对 `assets/licenses/mesa-licenses.rst`、classes.jar 包名与对应源码 commit，否则用 Mesa 源码自行构建 Kopper/Zink 取代 |
| Ironized Zink（渲染器插件打包项目） | https://github.com/GoyDevv/IronizedZink | T-19 固定 commit | 插件仓库代码 **GPL-3.0**；其使用的 Mesa/Zink/Kopper `.so`/AAR 二进制为 **MIT** | 仅作渲染器插件市场候选调研/配置预设参考，不混淆许可证 | 插件 GPL 代码与 Mesa MIT 二进制许可分开登记；如复制插件脚本代码须按 GPL-3.0 |
| MobileGlues | https://github.com/MobileGL-Dev/MobileGlues | 本地浅克隆 commit（见知识库） | LGPL-2.1 | OpenGL→GLES 后端独立动态 AAR/`.so` | 保留许可、可替换性；部分 Mali 模组 shader 兼容问题入知识库规则 |
| GL4ES / NG-GL4ES、ANGLE、VirGL | 各上游仓库 | T-19 锁定 | GL4ES 通常 MIT（按具体 fork 核对）；ANGLE BSD-3-Clause；VirGL/Mesa MIT | 可选 OpenGL 后端 | 引入前按具体 fork LICENSE 复核 |
| Android-OpenJDK-Build（FCL / Amethyst 构建脚本）与 OpenJDK | FCL `Android-OpenJDK-Build`（含 Build_JRE_17/21/25 分支）/ OpenJDK 上游 | 分支/commit 与 tag 记录于知识库 | 脚本按仓库 LICENSE（核对）；OpenJDK 本体 GPL-2.0 with Classpath Exception | JRE 构建脚本参考/自编译 JRE 分发 | JRE 包内保留 `legal/` 与 `ASSEMBLY_EXCEPTION`；JRE 25 构建不含 32 位 |
| Zalith VerifiedPluginLoad（VPL） | https://github.com/ZalithLauncher/VerifiedPluginLoad（以实际仓库 URL 复核） | main `9bda9d9c773dfb90526a5e1d808d1e2a494dd15b` | LGPL-3.0 | 安全模型参考；APK native 插件阶段可评估动态集成 | 若引入保持可替换与 LGPL 义务 |
| Kyant0 / AndroidLiquidGlass（Backdrop） | https://github.com/Kyant0/AndroidLiquidGlass | 本地浅克隆 commit（见知识库） | Apache-2.0 | **仅视觉参考**；不直接用于 Flutter（其为 Compose Multiplatform 库） | 未来 Flutter 液态玻璃主题用自研 shader/Token 实现，若引用 shader 代码则保留 Apache-2.0 头 |
| zstd-jni / ZSTD 类 Mod / Axiom | 各上游 | T-19 / D-08 确认 | zstd 本体 BSD-2-Clause / zstd-jni 按仓库 LICENSE（核对）；Axiom 专有 | 仅 native 兼容研究与用户本地 Mod 支持 | 不重分发 Axiom；ZSTD Mod 具体仓库待用户确认 |
| Bongo Cat 皮肤与光标素材 | 原创或明确可商用开源素材包 | 每个皮肤包独立记录 | 禁止来源不明网络图片直接内置 | 插件自带原创/授权素材，用户自定义素材仅本地使用 | 导入皮肤/光标校验 SHA-256 与尺寸 |

## 4. `third_party/licenses/` 与 `THIRD_PARTY_NOTICES` 模板

目录约定：
```text
third_party/
├── licenses/                 # 每个组件原始 LICENSE 全文：LICENSE-<component>-<spdx>.txt
├── THIRD_PARTY_MANIFEST.json # 机器可读登记：component, version, commit, url, spdx, usageMode, localPaths, licenseFile, sourceOfferUrl
└── README.md
```
构建期 CI 脚本（T-11 落地）：
1. 检查 `THIRD_PARTY_MANIFEST.json` 每个条目的 `licenseFile` 存在且非空、文件内不含“TODO 待填许可证”；
2. 生成合并 `THIRD_PARTY_NOTICES`（按组件分节：组件名、版本/commit、来源 URL、SPDX 标识、版权声明、许可证全文）；同时打包进 APK `assets/third_party/THIRD_PARTY_NOTICES`；
3. 扫描 APK/AAR 解压产物：
   - 若发行说明为闭源模式但发现 `org/fcl`/`com.tungsten`（FCL 包名特征，示例按实际包名核对）或 ZL2 专有包名类文件，直接 fail CI；
   - 扫描是否误打包了名为 `用户协议`/`隐私政策` 的 ZL2 专有文件或字符串资源；
   - 扫描产品名称（非致谢文本）是否含 `ZalithLauncher` / 独立缩写 `ZL`（防违反 §7）；
4. 对 GPL/LGPL 组件生成对应源码归档或固定 commit 源码下载 URL 清单，发布页同步附上（不能只写“欢迎来要源码”却不给获取途径）。

## 5. 衍生源文件头模板（引入上游代码时）

```text
/*
 * Derived from <Upstream Project> (<repo URL>).
 * Original file: <original path>, commit <full SHA>
 * Copyright (C) <year> <original copyright holder(s)>
 * Modifications Copyright (C) 2026 MinecraftLauncher contributors
 *
 * SPDX-License-Identifier: GPL-3.0-only   (或对应组件实际许可证；本 header 示例不能替代查原 LICENSE)
 */
```
修改文件首 30 行添加简短“Local changes: ...”说明（日期与主要改动），满足 GPL 修改标注义务且方便日后 rebase 上游同步。
