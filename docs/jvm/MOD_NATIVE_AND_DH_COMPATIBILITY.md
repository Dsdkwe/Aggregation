# 模组原生库兼容层与 Distant Horizons（DH）零手动补库方案

状态：设计基线（发起人于 2026-12-26 明确要求 DH 直接运行、无需手动补全库）。  
证据等级说明：文中上游源码与二进制结论均已在本机核对文件/ELF；标注 `[待验证-真机]` 的部分必须在测试手机通过后才能宣称“已支持”。

---

## 1. 问题澄清：为什么“DH + ZSTD”在安卓上会崩

发起人最初提到的“ZSTD”，结合其“让 DH（地平线 LOD Mod）直接运行无需手动补全库”的说明，已确认指向 **Distant Horizons（DH）在安卓上加载 Zstandard 压缩与 SQLite 本地库失败**的问题。这不是用户不会装 Mod，而是**桌面 Java 原生库与安卓 Bionic C 库、JNI 包名重定位三重不匹配**：

| 失败点 | 底层根因 | 典型报错（上游日志证据） |
| --- | --- | --- |
| **glibc 动态依赖** | DH/AutoModpack 内嵌的 `libzstd-jni-*.so` 按桌面 Linux（glibc）链接，声明 `DT_NEEDED: libpthread.so.0`；安卓 Bionic 没有 `libpthread.so.0`（pthread 已并入 `libc.so`） | `dlopen failed: library "libpthread.so.0" not found ... in namespace clns-6`（AutoModpack issue #379 日志） |
| **JNI 符号重定位（zstd）** | DH 为避免与其他 Mod 携带的 zstd-jni 版本冲突，把 Java 包名 `com.github.luben.zstd` 重定位成 `dhcomgithubluben.zstd`；普通 zstd-jni `.so` 只导出 `Java_com_github_luben_zstd_*`，找不到 `Java_dhcomgithubluben_zstd_*` | `java.lang.UnsatisfiedLinkError: No implementation found for ... dhcomgithubluben.zstd.Zstd...` |
| **JNI 符号重定位（SQLite）** | DH 把 `org.sqlite` 重定位成 `dh_sqlite`（注意 JNI 名称修饰规则中 `_` → `_1`，故原生函数前缀变为 **`Java_dh_1sqlite_...`**，JDBC URL 前缀变为 `jdbc:dh_sqlite`）；旧版 sqlite-jdbc 不认识安卓运行环境，误加载桌面 Linux 版 `.so` | `game profile doesnt contain org/sqlite/core/NativeDB`（FCL issue #890）、`NativeDB.load` 失败 |
| **sqlite-jdbc 安卓识别历史缺陷** | xerial/sqlite-jdbc 在非 Termux 环境检测不到 Android，官方在 **3.50.1.0** 才修复（issue #1210 于 2024-11 关闭，加入 `Linux-Android` 原生目录识别）；旧版 DH 内嵌更老版本 | 官方 issue #1210 记录：不能靠 `-Dos.name=Android` 绕过，否则 MC/LWJGL 本身会因系统识别异常而崩溃 |

### 1.1 已实测的上游参考二进制证据（`[已验证-上游源码/本机 ELF]`）

本机对 ZL2 `NativeLibPlugin` 仓库 `plugin/zstd-jni-dhcompat` 分支中的 `app/libs/zstd-jni-release.aar` 解包，并对 `jni/arm64-v8a/libzstd-jni-1.5.7-6-dhcompat.so` 用 `readelf` 与本项目 `elf_inspector.py` 检查：

- 文件大小：`603,112` 字节；`sha256 = 142005e9b26e0797eb7d3ab64503803522939726d5c964cc1f77fc7665e3c79f`。
- **ELF 64-bit AArch64，`ET_DYN`；4 个 `PT_LOAD` 段 `p_align` 全部为 `16384`（`16KB_COMPATIBLE`，同时兼容 4KB 页）**。
- `DT_NEEDED` 仅有 **`libm.so`、`libdl.so`、`libc.so`**（全部为公开 NDK 库，`vendorSystem` 与 `unknown` 依赖为空，无 `libpthread.so.0`）。
- 动态导出 **`Java_` 符号共 296 个**，**同时包含**：
  - `Java_dhcomgithubluben_zstd_*`（DH 重定位包名）；
  - `Java_com_github_luben_zstd_*`（标准 zstd-jni 包名）。
  - 因此 Amethyst 源码注释称其为“能用一个库支持所有 DH 版本的 abomination”。
- 上游两种接入方式（均已被源码核实）：
  1. **Amethyst**（commit `9423d605...`，LGPL-3.0）：`Tools.java:510` 直接把 `.so` 放在 `Tools.NATIVE_LIB_DIR`，启动参数追加 `-DZstdNativePath=<NATIVE_LIB_DIR>/libzstd-jni-1.5.7-6-dhcompat.so`。
  2. **ZL2**（commit `be191e5...`，GPL-3.0+§7）：通过安装一个独立 APK 原生插件（Manifest meta-data `FCLNativePlugin=true`、`environment=-DZstdNativePath={nativeLibraryDir}...`），`NativePluginManager.kt` 解析后由 `LaunchArgs.kt:77` 追加 JVM 参数、`Launcher.kt:401` 加入 native library path。

### 1.2 安全红线：不照搬 ZL2 的“跨 APK 扫描插件”信任模型

在上游 `NativeLibPlugin` 模板 `app/build.gradle.kts` 中，签名配置明文写死了 `storePassword = "common_plugin"` / `keyPassword = "common_plugin"`，且提交在公开仓库中的 `common_plugin.jks` 人人可下载。**任何攻击者都能用同一证书签名一个恶意“原生库插件 APK”**，若启动器只按包名/证书白名单扫描设备上已安装的 `FCLNativePlugin` 应用并把它提供的 `.so` 放进游戏 JVM，就会造成原生代码注入。

**本项目决策**：
- **采用 `INTERNAL_NATIVE_BUNDLE`（内部原生包）模式落地“社区插件预装”**：抽取社区 dhcompat AAR 内经 SHA-256 锁定与 ELF 校验的原生库负载到启动器私有目录（SHA-256 锁定 + 16KB/ELF 预检 + `DT_NEEDED` glibc 黑名单拦截），**不安装外部插件 APK、不扫描本机其它 `FCLNativePlugin` 应用、不需要 Root**。
- 用户若主动要求兼容导入外部 ZL/FCL 格式 APK 原生插件，也绝不能因为“证书是 `common_plugin`”就信任；必须核对精确 APK 文件哈希白名单、解析的环境参数路径越界防护（FCL `NativeLibPlugin.kt` 虽对 `{nativeLibraryDir}` 做了 `safePath` 防 `..`，但对 `environment` 直接按空格拆分并 `entry.split("=")`，自定义值若含空格或多余 `=` 也会解析异常，因此我们内部生成参数时统一走结构化 `List<String>`，不拼空格字符串再切分）。

---

## 2. 目标与需求条目（写入 SRS `REQ-DH-*`）

> **用户目标**：只要实例里装了 Distant Horizons（或整合包带有 DH），点击启动即可正常运行压缩与地图缓存数据库，**用户永远不需要去网上找 `.so`、手动往 mods 或运行目录塞库文件、或手动敲 JVM 参数**。

自动化的标准流程：安装 Mod/整合包时自动识别 → 自动准备兼容包（内置或后台静默下载）→ 启动前自动自检 → 自动注入参数 → 若出现已知原生崩溃特征自动修复并提示，不让用户读英文堆栈猜原因。

---

## 3. 一方 `mc-native-compat` 原生兼容包设计

### 3.1 包的组成（按 ABI `arm64-v8a` 单独打包）

每个版本包名如 `mc-native-compat-zstd1.5.7-sqlite<ver>-v<N>`，目录布局：

```text
mc-native-compat/<packVersion>/
├── manifest.json            # 版本、适用 DH 版本规则、文件 SHA-256、来源 commit、构建 CI 哈希、许可证 SPDX
├── lib/
│   └── arm64-v8a/
│       ├── libzstd-jni-dhcompat.so    # 双符号导出（标准 + dhcomgithubluben），Bionic 编译，16KB 对齐
│       ├── libsqlitejdbc.so           # 标准 org_sqlite JNI 符号，Bionic 编译，16KB 对齐
│       └── libsqlitejdbc-dh.so        # DH 重定位 dh_sqlite 符号（或经重定位工具生成），Bionic 编译
├── overlay-jar/             # 可选：仅当目标 DH 内嵌 sqlite-jdbc < 3.50.1.0 时按版本策略启用（见 §4.2）
│   └── sqlite-android-bridge.jar
└── licenses/
    ├── zstd-jni-BSD-2-Clause.txt
    ├── zstd-LICENSE-BSD.txt         # Zstandard 采用 BSD-2-Clause 选项，声明不选 GPLv2 选项
    └── sqlite-jdbc-Apache-2.0.txt   # Xerial sqlite-jdbc 为 Apache-2.0
```

### 3.2 供应链来源：社区插件内置预装优先，自研交叉编译仅作兜底（发起人 2026-12-26 指定预装社区插件，ADR-0015）

- **默认主路线（已实现本机准备器）**：直接采用社区成熟插件的已验证二进制负载，不做“先自研重造轮子”：
  - 上游来源：`ZalithLauncher/NativeLibPlugin` 分支 `plugin/zstd-jni-dhcompat`，commit `0a3af836ef704f0e2275d0b1c167375dcd178e6a`（作者 `movte`，提交时间 `2026-03-29T05:53:39Z`，GitHub API 返回 commit SSH 签名 `verified=true`）。
  - 锁定文件：`plugin-manager/builtin-plugins/dh-zstd-dhcompat.lock.json`；不可变下载 URL 指向该 commit 的 `app/libs/zstd-jni-release.aar`（非浮动分支名），AAR 大小 `1,076,240` 字节、SHA-256 `b08dab9ddfc522bad765bf99266ccd2e1b4c9492599af78c795c316a11b7051d`。
  - **预装方式 = `INTERNAL_NATIVE_BUNDLE`（内部原生包，不安装外部 APK）**：用 `tools/native-compat/prepare_preinstalled_bundle.py`（正式版用 Kotlin/C++ 实现同一契约）把 AAR 内 `jni/arm64-v8a/libzstd-jni-1.5.7-6-dhcompat.so` 和 `assets/licenses/zstd-jni-bsd2-license.txt` 释放到应用私有 `files/native-plugins/packs/<packVersion>/`，原子更新 `active.json`，再向 `LaunchPlan` 注入 `-DZstdNativePath=<绝对路径>` 与 `java.library.path`。
  - **为什么不直接预装那个 APK**：① Android 正常权限安装 APK 需要用户点系统安装确认（无法静默预装），静默安装只能 root `pm install`，违背“普通无 Root 手机也能用”；② 该插件 APK 的签名密钥密码公开为 `common_plugin`，依赖 APK 安装来源毫无安全增益。抽取经过 SHA-256 锁定的 AAR 原生负载到自家私有目录，**联想平板无 Root 也直接可用，且不需要声明 `REQUEST_INSTALL_PACKAGES`**。
  - **预装时机**：小体积保底包可直接内置在启动器 APK `assets/preinstalled-native/`（增加约 0.6 MB，经压缩后更小）；若后续仓库策略不内嵌二进制，则在首次启动或检测到 DH 时从锁定 commit URL HTTPS 拉取并核对 AAR+`.so` 双 SHA-256（本机已实测该 URL 可下载且哈希与锁定一致）。断网且无缓存时不假装就绪，明确提示需要联网准备一次兼容组件。
  - **兜底路线（仅当社区库不覆盖某个 DH 版本时启用）**：参考 `hodayfa000-h/NativesBuilder` 思路，由本项目 CI 在 NDK r28+ 下按固定 `zstd-jni` 源码 commit（选 BSD-2-Clause）编译双 JNI 前缀兼容库，作为 `manifest.json` 中备用 `packVersion` 登记。

---

## 4. 运行时自动配置流程（`jvm-engine` + `download-manager`）

### 4.1 安装期与启动前识别（非破坏性，不改用户原始 Mod JAR）

1. 扫描实例 `mods/*.jar` 的 `fabric.mod.json` / `neoforge.mods.toml` / `mods.toml`，匹配 `modId = "distanthorizons"`（同时记录精确版本号用于规则匹配），也识别 AutoModpack 等已知同样受 `zstd-jni` 困扰的 Mod。
2. 生成实例原生兼容计划（写入不可变 `LaunchPlan.nativeCompatibility`）：
   - 确保 `mc-native-compat` 包已下载并验签、SHA-256 匹配；
   - JVM 参数注入（使用 `LaunchPlan.java.vmArgs` 统一去重与冲突检测）：
     - `-DZstdNativePath=<absPath>/lib/lib/arm64-v8a/libzstd-jni-dhcompat.so`（仅在文件存在且 ELF 校验通过时写入）；
     - 将兼容包 `lib/arm64-v8a` 目录**追加到实例 native library path 的后部（或按冲突规则排序）**，供标准 `System.loadLibrary` / `java.library.path` 查找，避免因全局覆盖顶掉其它 Mod 自带的新版库（具体顺序在 T-DH 真机实验中按 AutoModpack/其它 zstd 使用方验证）。
   - **禁止设置全局 `-Dos.name=Android`**（上游已证实会导致 MC 崩溃）；不修改原始 DH JAR 字节，不往用户 `mods/` 文件夹偷偷塞额外 Mod（若未来确需类似 sqlite 驱动升级的 classpath 辅助，必须在实例详情中显示为“启动器兼容补丁”，可一键关闭）。

### 4.2 SQLite 兼容策略（按内嵌版本分流，未验证不写死）

| DH / sqlite-jdbc 情况 | 策略 | 验证要求 |
| --- | --- | --- |
| 新版 DH（JAR 内已含 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so`，来自 DH `NativeRelocator` 的重定位打包） | **优先直接用 DH 自带的已重定位 Android SQLite 库**（其内部已做 `org_sqlite → dh_1sqlite` 符号与 `jdbc:sqlite → jdbc:dh_sqlite` 字符串替换），配合预装社区 `zstd-dhcompat` 包即可满足数据层原生依赖；同时核对 sqlite-jdbc 平台目录识别（当前官方 `OSInfo.isAndroid()` 源码已查：`java.runtime.name` 含 android 或 `uname -o` 含 android 或存在 `/system/lib(64)/libGLESv1_CM.so`；3.50.1.0 起完善非 Termux 场景） | 安装/启动前直接以 ZIP 条目检查目标 DH JAR 是否存在 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so`（离线、毫秒级、不需反编译类文件）；存在则只做隔离自检确认加载成功 |
| 旧版 DH（JAR 内无 `dh_sqlite/native/Linux-Android/aarch64/libsqlitejdbc.so`，或内嵌 sqlite-jdbc 缺少 `Linux-Android` 目录） | 社区 zstd 插件**管不到这一层**，进入 SQLite 兜底链：① 从 DH 内提取的 `libsqlitejdbc` 版本匹配 Android 重定位 `.so`（或社区新版定制 JRE/兼容补丁）；② 本项目 CI 兜底构建带 `Java_dh_1sqlite_*` 导出符号的 Bionic `libsqlitejdbc` 并放入实例隔离 native 目录；③ 若仍不过自检，明确提示“当前 DH 旧版本（版本号 xxx）暂不支持免补库，建议升级 DH 到 ≥xxx”，绝不静默放行闪退 | 先用最小 JDBC 打开/读写临时库自检程序在目标 JRE 21/25 中跑通 `[待验证-真机]`，失败则不进入该实例启动或走明确告知的回退 |
| 任何版本 | 若静态预检无法 100% 保证 SQLite 原生可加载，运行前在独立短生命周期 JVM 自检进程中执行 `System.load` + JDBC `SELECT 1` + zstd 往返压缩测试（几 MB 数据，秒级完成） | 自检通过才拉起游戏；自检失败则尝试兼容包备用版本或给出明确可读错误 |

> 说明：DH 不同版本对 zstd-jni 方法集与重定位方式有差异，因此“一套兼容库通吃全部 DH 版本”不能只靠文件名宣称；兼容包 `manifest.json` 中维护 **`dhVersionRange -> packVersion` 映射表**，并对未验证的 DH 新版本做“尝试加载 + 启动前自检”而不是盲目放行。

### 4.3 启动前静态预检（复用 `elf_inspector` 规则）

在原生兼容包装载前执行（在 C++/Java 中实现等价规则）：

- ELF64、`ET_DYN`、`EM_AARCH64`（与当前 ABI 一致）、`PT_LOAD` `p_align` 满足当前设备页大小（4KB/16KB）；
- `DT_NEEDED` 不得出现 glibc 专属 soname 黑名单：`libpthread.so.0`、`libc.so.6`、`libm.so.6`、`libdl.so.2`、`librt.so.1`、`ld-linux-aarch64.so.1`（注意与 Bionic 的 `libc.so` 区分）；
- 动态导出符号表包含预期的 `Java_dhcomgithubluben_zstd_` 前缀（以及 SQLite 场景需要的 `Java_dh_1sqlite_` 或标准 `Java_org_sqlite_` 前缀）；
- 文件 SHA-256 与锁定清单一致（防加载前 TOCTOU 替换）。

### 4.4 崩溃日志特征自愈（用户无感或一键修复）

游戏进程退出后，`RuntimeSessionController` 读取最后一段 stderr / `hs_err_pid*.log` / Minecraft `crash-reports`：

- 若匹配 `library "libpthread.so.0" not found` + `zstd`：判定为 zstd 原生库污染 → 检查是否实例自带旧库或第三方插件参数覆盖了 `ZstdNativePath`/`java.library.path` → 移除冲突注入项并重配兼容包，提示用户“已自动修正压缩库冲突，点击重试”。
- 若匹配 `dhcomgithubluben_zstd` + `UnsatisfiedLinkError`：判定 DH 版本对应的 JNI 方法集与兼容包不匹配 → 切换 `manifest.json` 中针对该 DH 版本匹配的兼容包版本重试（最多 1 次自动切换，防死循环）。
- 若匹配 `NativeDB` / `dh_1sqlite` / `jdbc:dh_sqlite`：进入 SQLite 兼容回退链（路径注入 → 版本匹配备用包 → 提示具体 DH 版本尚待适配，支持一键导出脱敏诊断包）。

---

## 5. 超越“能启动”：DH 在手机上的图形与性能边界（诚实声明）

修好 zstd 和 SQLite 只代表 DH **进程与数据层能工作**，不代表画面一定能渲染出来或跑得流畅：

1. **图形接口要求**：DH 远景地形网格与着色器对 OpenGL 版本/扩展或 Vulkan 后端有要求。在 Android 上，OpenGL 路径经过 GL4ES / MobileGlues / ANGLE / Zink 转译，计算/几何能力、纹理格式与驱动扩展支持差异很大。**必须将 DH 加入各后端实测矩阵**：
   - Adreno 机（联想 Pad Pro 13、一加 Ace 6、荣耀 WIN RT）：Turnip Vulkan + Zink/Kopper-Zink、MobileGlues、ANGLE，以及支持版本的 MC 官方原生 Vulkan。
   - Immortalis-G925 机（iQOO Z10 Turbo+）：系统 Mali/Immortalis Vulkan 驱动下的官方 Vulkan / ANGLE / Zink 实测（不假设 PanVK 可用，实测了再说）。
2. **LOD 默认视距与手机负载**：上游资料显示桌面 DH 的最小 LOD 渲染距离半径可达约 32 chunk（社区甚至出现专门取消该下限以便调低到 2～8 chunk 的 `DistantHorizonsZSTD` 辅助 Mod）。手机端直接套桌面默认 LOD 视距会产生巨大的 CPU 网格生成线程负载、原生内存与存储写入压力。
   - 首次在手机上为实例启用 DH 时，提供“手机省电预设”建议（在 **DH 自己的配置文件** `config/` 下按其公开配置项调整 LOD 渲染距离/CPU 线程数上限，不修改 Mod 代码），例如把 LOD 半径、后台生成线程占比限制在预算内，并在 UI 提示“远景更细会更耗电发热”。具体默认数值须经真机帧时间与温度测试标定。
   - DH 的后台 LOD 生成线程纳入 `Thread Scheduler` 监控（观察线程池是否抢占渲染主线程，禁止为了压帧盲目把所有线程设最高优先级）。

---

## 6. 真机验收门禁（未通过不得宣称“支持 DH 免补库”）

| 验收编号 | 场景 | 通过标准 | 测试设备池 |
| --- | --- | --- | --- |
| T-DH-01 | 全新实例仅安装官方来源 DH（覆盖至少 2 个主流 DH 版本代际，如 2.3.x 与更新稳定版），不手动添加任何库或参数 | 首次启动直接进主菜单与世界；日志确认 `ZstdNativePath` 指向兼容包且加载成功；无 `UnsatisfiedLinkError` | 联想 Pad Pro 13（Adreno）+ iQOO Z10 Turbo+（Immortalis） |
| T-DH-02 | DH 生成并缓存远景数据（SQLite 写入/读取 + LOD 压缩落盘）后退出游戏，再进同一世界 | 二次进入正常读取既有 LOD 缓存，无数据库损坏、无 SQLite `UnsatisfiedLinkError` | 同上两台 |
| T-DH-03 | DH + Sodium/优化组合 + 不同渲染后端（MobileGlues / ANGLE / Turnip+Zink / 原生 Vulkan 视支持情况） | 记录每个组合的 `PASS` / `PASS_WITH_KNOWN_ISSUE` / `FAIL_RENDER`；远景无全黑/花屏（外拍+实时截图核对） | 全 5 款机型矩阵（见 `docs/performance/DEVICE_TEST_MATRIX.md`） |
| T-DH-04 | 断网全新安装且兼容包已预置/缓存场景；以及故意放入桌面版 `libzstd-jni` 冲突 Mod 场景 | 预置包可离线完成自检；冲突场景被自动检测并恢复，不崩溃循环 | 一加 Ace 6 或 Q3s |
| T-DH-05 | 16KB 页设备（若上述机型内核支持 16KB 模式或后续 16KB 设备）加载兼容包 `.so` | ELF 静态 `p_align=16384` 且真机 `dlopen` 成功 | iQOO Z10 Turbo+（Root 可读内核页大小配置） |

---

## 7. 参考资料与证据来源

1. Amethyst-Android commit `9423d6054115767b56de7ed0b83ed18fc1eba3c2`，`app_pojavlauncher/src/main/java/net/kdt/pojavlaunch/Tools.java:509-510`（`[已验证-上游源码]`）。
2. ZalithLauncher2 commit `be191e5d7c318ce0d8bb99ece44e6d91d7dadd79`：`NativePluginManager.kt`、`LaunchArgs.kt:77`、`Launcher.kt:401`；`ZalithLauncher/NativeLibPlugin` `plugin/zstd-jni-dhcompat` 分支 `app/build.gradle.kts` 与 `zstd-jni-release.aar`（本机解包 `readelf` 验证）。
3. `Skidamek/AutoModpack` issue #379（2025-05）：完整 `libpthread.so.0 not found` 崩溃日志与 `java.library.path` 打印。
4. `FCL-Team/FoldCraftLauncher` issue #890（2025-03）：DH `NativeDB` / `org.sqlite` 重定位 `dh_sqlite` 问题报告与维护者回复。
5. `xerial/sqlite-jdbc` issue #1210（2024-11）：非 Termux Android 平台检测修复于 `3.50.1.0`。
6. DH `NativeRelocator` 公开构建资料（Native Library Relocation 文档）：`org/sqlite → dh_sqlite`、`org_sqlite → dh_1sqlite`、`jdbc:sqlite → jdbc:dh_sqlite` 字符串/符号替换表。
7. `hodayfa000-h/NativesBuilder` README：MojoLauncher 生态 NDK 交叉编译 zstd-jni（vanilla + DH-patched）与 sqlite-jdbc 的 CI 构建组织方式。
