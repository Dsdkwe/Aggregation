# UI 改造落点图（fork ZalithLauncher2 视角）

版本：0.1（2026-12-26）
依据：`docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` v1.0 + `AI_CONTEXT/DECISIONS.md` ADR-0017
状态：**基座已选定（fork），本文件用于把附录要求映射到上游真实代码落点**；代码在 fork
`https://github.com/Dsdkwe/ZalithLauncher2`（GPL-3.0）内演进。

> 所有落点行均来自对本 fork `main` 的 GitHub 树/文件实测（`[已验证-上游源码]`），
> 不是推测。

## 1. 已确认的上游事实

| 事实 | 值 |
| --- | --- |
| 语言/框架 | **Kotlin + Jetpack Compose**（Material3），无 Dart/Flutter |
| 模块 | `:ZalithLauncher`（app）、`:LWJGL`(patches/3.3.3/3.4.1)、`:LayerController`、`:ColorPicker`、`:CardGrid`、`:Terracotta`、`:InputMap`、`:Guide`、`:PetLib` |
| SDK 版本 | `minSdk 26` / `targetSdk 34` / `ndkVersion 25.2.9519653`（CI 装 NDK 27.0.12077973） |
| app 模块规模 | 974 个 `.kt` |
| 依赖 | compose-bom/material3、hilt-navigation-compose、coil-compose、ktor、kotlinx-serialization、MMKV（设置持久化） |
| 许可证 | GPL-3.0（与本仓库一致） |
| 云端构建 | `.github/workflows/push_ci.yml`（push/手动 → `build.yml`），`ubuntu-latest` 预装 Android SDK + JDK 21 |

## 2. 附录条款 → 上游落点映射

### 2.1 全局设置（附录 §3，13 项，含 ADB / Root 各自独立页面）
- `setting/SettingsRegistry.kt`：设置注册表（新增一项需在此登记）
- `setting/LauncherSettings.kt`、`setting/MiscSettings.kt`、`setting/RendererSettings.kt`、
  `setting/ControlSettings.kt`、`setting/GameSettings.kt`、`setting/GameUiSettings.kt`：现有分组
- `setting/unit/`（13 个类型化单元：Boolean/Int/Long/Float/String/StringList/Enum/Offset/Parcelable/NullableInt）、
  `setting/enums/`（11 个）、`setting/_MMKV.kt`（持久化）、`setting/SettingsInitializer.kt`
- UI：`ui/screens/`（178 个文件）为设置页所在目录
- **结论**：全局设置是「在现有 Registry 上加条目 + 新页面」，不需要新框架；ADB / Root
  必须做成各自独立 screen（附录 §3、禁令 §9.3）。

### 2.2 实例独立设置（附录 §4，19 项，需可看出「继承全局 / 实例覆盖」）
- 实例/版本配置相关：`game/version/`（82 个文件）、`game/versioninfo/`（8 个）
- 渲染与运行参数：`game/renderer/`（19）、`game/launch/`（15）、`game/path/`（4）、
  `game/plugin/`（17，渲染器/驱动/原生库插件）
- **待办**：确认现有实例级设置是否已带「未设置 = 继承」语义（MMKV 缺省值机制），
  若没有，需要给 `setting/unit` 增加「三元状态（继承/覆盖）」封装并在 UI 上标注来源。
  这是附录 §4 最关键的一条，必须先做 PoC 再铺开 19 项。

### 2.3 下载源（附录 §6，默认不内置 + 独立文本配置导入）
- **实测结论**：ZL2 **没有可配置的下载源子系统**——下载 URL 全是硬编码常量，见
  `path/UrlManager.kt`：
  - `URL_MINECRAFT_VERSION_REPOS = https://piston-meta.mojang.com/mc/game/version_manifest_v2.json`
  - `URL_MINECRAFT_ASSETS_INDEX = https://launchermeta.mojang.com/v1/packages`
  - `URL_GITHUB_RENDERER_PLUGINS` / `URL_GITHUB_DRIVER_PLUGINS` / `URL_GITHUB_NATIVE_LIB_PLUGINS`
    与 `URL_CLOUD_*`（123 网盘）——插件源同样硬编码
  - Modrinth 侧有 `game/download/addon/platform/mcim/MCIMMirror.kt`（MCIM 镜像）作为唯一「镜像」概念
- 下载引擎现成可复用：`game/download/engine/`（`DownloadEngine`、`BatchDownloader`、`Fetcher`
  含断点续传、`FileDownloader`、`FileSink`、`DownloadStats`）；游戏本体安装
  `game/download/game/`（`GameInstaller`、`GameLibDownloader`、`GameJsonMerger`）；
  整合包 `game/download/modpack/`（CurseForge / Modrinth / MCBBS / MultiMC 解析器）
- **结论**：附录 §6 是**新增模块**（配置模型 + 导入校验 + 可用性探测 + 回退链），
  需要新建一个 `downloadsource` 包并把 `UrlManager` 的常量改为「从配置解析，缺配置则不下载/提示用户导入」。

### 2.4 不重复开发的成熟功能（附录 §7）
- 鼠标指针替换：上游已具备（`ui/` 与游戏内指针相关实现 + 渲染器插件体系），**不改**
- 输入映射：独立模块 `:InputMap`（9 文件）+ `game/input/`（6）+ `game/control/`（3）+ `ui/control/`（35）
- Bongo Cat：独立模块 `:PetLib`（39 文件）
- 引导：`:Guide`（24）；网格/取色：`:CardGrid`(14)、`:ColorPicker`(9)
- 网络隧道：`:Terracotta`（7 + `terracotta/*`，含 `TerracottaVPNService`）
- JVM 侧：`game/download/jvm_server/`（`JvmService`、`GameJVMRunner`、`JVMSocketServer`）

### 2.5 主界面布局（附录 §2）
- `ui/screens/` 中主界面 + `ui/activities/`（6）+ `ui/components/`（37）
- 需要改动：右下「开始游戏」、其上方版本选择器、选择器左侧实例设置齿轮、右上全局设置齿轮、
  插件中心与下载管理入口（**只调布局与入口，不重做 ZL2 已有页面**）

## 3. 建议实施顺序（每步都要能出 APK，附录 §8）

1. **P0 基座**（已完成）：fork + 品牌/版本/`applicationId` 改名 + `AGGREGATION_FORK.md` + 云端 CI 出 Debug APK
2. **P1 配置语义**：给实例设置加「继承 / 覆盖」语义（PoC 一项：内存或 Java Runtime），UI 上能看出取值来源
3. **P2 全局设置页**：按附录 §3 补 13 项，ADB 与 Root 各做独立页面（授权只在全局维护）
4. **P3 实例设置页**：按附录 §4 铺 19 项（复用 P1 的三元状态单元）
5. **P4 下载源模块**：新增配置模型 + 文本配置文件导入（**必须校验格式/内容，绝不执行脚本**）
   + 可用性检测 + 备用源 + 版本兼容检查；同时调查 FCL 下载源格式做对照
6. **P5 主界面布局**：附录 §2 的元素位置与入口
7. **P6 主题**：先基础主题；Liquid Glass 作为可选主题后置，且不得改核心逻辑、不得牺牲低端机流畅度

## 4. 明确不做（禁令）

- 不把一堆设置塞进一页；不把 ADB/Root 塞进实例页；不内置任何下载源；不重做鼠标指针替换；
  不为 Liquid Glass 牺牲流畅度；实例配置之间不得互相污染。
