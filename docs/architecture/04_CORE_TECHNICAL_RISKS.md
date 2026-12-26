# 4. 核心技术风险清单（Risk Register）

评级说明：**严重度 S1（致命/安全底线破坏）/ S2（核心功能不可用或高概率崩溃）/ S3（体验或局部兼容受损）**；可能性 P-H（高）/ P-M（中）/ P-L（低）。风险状态基于 2026-12-26 调研与本机验证，后续每完成验证任务更新状态。

---

## 4.1 风险总表（按优先级排序）

| ID | 风险与证据背景 | 严重度 / 可能性 | 核心缓解措施 | 验证实验与通过标准 | 负责模块 |
| --- | --- | --- | --- | --- | --- |
| **R-01** | **HotSpot JRE 25/21 在 Bionic 的稳定性与信号链冲突**：Android 对 `SIGSEGV` 默认处理（`art` debuggerd）敏感；上游 `jre_launcher.c` 需清空信号处理器并临时忽略 `SIGSEGV`；Java 25 引入新 GC/编译器改动，FCL JDK25 脚本加了 `-Wno-int-conversion` 等兼容宏 | S1 / P-H | 固定经验证的 OpenJDK build tag + NDK 工具链版本，维护最小补丁集；不沿用上游无注释硬编码；建立 JRE 冒烟测试集（启动、类加载、网络、直接内存、多线程、JNI 崩溃恢复） | 在 arm64 Android 设备上运行标准测试集与真实 MC 1.21.1/26.4.1；连续 20 次启停游戏进程无残留崩溃；`--add-opens` 参数在 Forge/NeoForge/Fabric 下正常 | `jvm-engine` |
| **R-02** | **ZGC 在 Android/Bionic 上不可初始化、初始化后性能倒退或内存暴涨**：构建参数未禁用 zgc 不代表运行可用；ZGC 并发回收需充足堆余量（官方文档明确低余量会导致分配停顿），移动设备内存紧张时反而加剧 LMK | S2 / P-H | UI 仅对探针通过的 JRE 显示 ZGC；`SoftMaxHeapSize` + 保守 `ConcGCThreads`（如 ≤2）+ 保留系统内存；默认不选 ZGC，除非基准报告证明在目标机型优于 G1 | `java -XX:+UseZGC (-XX:+ZGenerational) -Xlog:gc` 探针退出码 0 且日志确认 ZGC；再用固定分配压测 10 分钟比较 P99 GC pause、RSS 峰值、OOM/LMK 次数 | `jvm-engine` |
| **R-03** | **GPL/LGPL/专有条款混用导致法律与分发风险**：FCL(HMCL)=GPL-3.0、ZL2=GPL-3.0+§7 特殊限制、Amethyst=LGPL-3.0、MobileGlues=LGPL-2.1、Axiom 为专有 EULA；Pojav 不同历史版本许可证不同 | S1 / P-M | 主项目推荐 GPL-3.0-only 并在编码前让发起人确认；文件级来源追踪（SPDX header + 来源清单）；严禁复制 ZL2 专有协议与名称；模组本体不随插件市场分发；发布前自动扫描版权头与二进制 NOTICE | CI 运行 license 检查脚本（所有源文件版权/来源可追溯、发布包内含完整 LICENSES、APK/安装包无 ZL 禁用名称与专有协议文本） | 全项目 / 安全负责人 |
| **R-04** | **PanVK 与 Mali KMD 不匹配 / AdrenoTools 机制被误套用到 Mali**：PanVK 用户态 ioctl 协议依赖具体 `mali_kbase` 内核驱动版本；Adreno linker 依赖 `libhardware` 等 vendor 库路径在 Mali 平台不同 | S2 / P-H | Mali 默认走系统驱动 + MobileGlues/系统 Vulkan Zink；PanVK 仅作为显式“实验”后端，绑定设备型号、Mesa 构建 commit、内核 KMD 版本白名单，独立命名空间隔离加载失败回退 | 至少 2 款不同 Mali 世代设备实测导入→加载→`vkCreateDevice`→渲染；验证不兼容内核在预检阶段被拦截而非游戏崩溃 | `driver-manager`、`graphics-engine` |
| **R-05** | **linker namespace bypass / `android_dlopen_ext` hook 在部分 Android 版本或 ROM 失效、符号抢占崩溃**：私有 linker 结构未公开，第三方已有 `android_get_exported_namespace` 数据符号抢占导致跳转 `.bss` 的真实崩溃案例报告 | S1 / P-M | hook 库隐藏所有默认符号可见性（`-fvisibility=hidden` + version script），禁止定义同名 `android_*`/`vk*` 全局变量；所有 hook 在隔离 `:probe` 先自测；检测 Android 版本/安全补丁级别不在已验证表则默认关 hook 并回落系统驱动 | Android 10/12/14/15/16 代表机型跑 hook 自检（包括让目标库调用 `dlsym` 查 linker 函数确认地址指向真函数而非全局变量）；崩溃时 `:launcher`/`:game` 存活 | `driver-manager` |
| **R-06** | **官方原生 Vulkan 与 Forge/NeoForge 早期窗口、Mod 渲染器、gralloc 锁冲突**：FCL 源码注释与代码已记录 26.2 FML early window 在 Vulkan 下崩溃、`vkCreateAndroidSurfaceKHR` 崩溃及 26.3 扫描期 gralloc 锁死导致 ANR | S2 / P-H | 对 26.2+ 非 OpenGL 后端默认按规则处理 `earlyWindowControl`（保留备份与 UI 提示）；图形冲突知识库按 MC 版本+Loader 版本+渲染器组合维护；检测主线程无帧/ANR 并支持自动回退 OpenGL | 测试 Forge/NeoForge + 官方 Vulkan `preferredGraphicsBackend=vulkan` 的冷启动、重进世界与 F3 切后端；对比开启/关闭 earlyWindow 的成功率 | `graphics-engine` |
| **R-07** | **打包策略冲突：`libadrenotools` 要 `useLegacyPackaging=true`，16KB/AGP 最佳实践倾向未压缩 `.so` 且 ZIP 16KB 对齐；内置多 JRE 和 AAR 导致安装包巨大** | S2 / P-H | 分两条路线实测：①FCL 式 `androidnsbypass`（不依赖 libadrenotools 的 `useLegacyPackaging` 假设）+ 16KB 对齐未压缩库；②libadrenotools legacy packaging + 16KB ELF 对齐验证；JRE 改为首启按需下载分包 | 在 4KB 与 16KB 页大小设备分别安装验证 `extractNativeLibs=true/false` 下驱动 hook 是否真实生效；APK 瘦身目标：不含全量 JRE 的基础 APK 控制在合理体量（如 <100MB，视捆绑后端调整） | `driver-manager`、构建工程 |
| **R-08** | **模式 A 下 OEM ROM 杀进程、后台启动限制与悬浮窗权限拒绝**：`specialUse` 前台服务类型在 Google Play 政策审核需声明用途；Android 12+ 后台 FGS 启动限制；国产 ROM 自启动/电池优化白名单差异大；`SYSTEM_ALERT_WINDOW` 用户可能拒绝 | S2 / P-H | 前台服务在游戏 `:game` Activity 前台时立即启动；游戏内悬浮窗默认渲染在 `:game` 窗口内部（**无需** `SYSTEM_ALERT_WINDOW`），仅外部跨应用场景才申请系统悬浮窗；提供跳厂商电池优化白名单引导（不强制）；明确告知强杀不可完全避免 | 小米/红米（HyperOS）、OPPO/vivo（ColorOS/OriginOS）、三星、Pixel 代表机型切桌面/锁屏 10/30 分钟后检查游戏存活率与重连状态正确性（统计存活率，不隐瞒被杀） | `runtime-manager` |
| **R-09** | **圆角屏信息 API 不全或误报，导致 F3 仍被裁；视口内缩后 Mod 假定全屏或触摸坐标偏移** | S2 / P-M | API 31+ `RoundedCorner` + `DisplayCutout` 为下限，增加设备档案库与用户实时可视校准滑块；硬底线保护左上 F3；输入变换矩阵与 Surface 实际 frame/letterbox 同源（参考 FCL 实现）；测试 Mod 对窗口 resize 与 letterbox 的反应 | 至少 5 种不同圆角/挖孔设备横竖屏实拍确认 F3 完整可见；自动触控网格点击测试（四角与中心）坐标误差 ≤2px | `graphics-engine`、`runtime-manager` |
| **R-10** | **堆内存设大但 native/图形内存暴涨触发 cgroup/LMK OOM 杀游戏**：HotSpot `Xmx` 只管 Java 堆；LWJGL direct buffer、OpenGL/Vulkan 纹理、驱动编译缓存、Turnip 内存分配都在堆外 | S1 / P-H | `MemoryManager` 以进程总 PSS/RSS 与可用内存/cgroup 双重预算；监控 direct buffer 池（`-XX:MaxDirectMemorySize` 按需约束）；开启 NativeMemoryTracking 仅在诊断模式；低内存预警提示降视距/堆 | 重度 Mod 包 + 高分辨率材质连续加载区块 30 分钟，记录总 PSS 峰值而非仅 Xmx；模拟低可用内存场景验证 `MemoryManager` 降配建议触发正确 | `jvm-engine`、`runtime-manager` |
| **R-11** | **桌面 JNI 原生库 glibc vs Android Bionic 不兼容**：Axiom（ImGui）、ZSTD 压缩（zstd-jni）、部分 Mod 内嵌 native `.so` 在 Maven/Jar 里只带 `linux-x86_64`/`linux-aarch64` glibc 动态链接库，在 Android 上 `UnsatisfiedLinkError` 或找不到 `libc.so.6` | S2 / P-H | `JVM Compatibility Checker` 扫描 Mod jar 内 `*.so` 的 ELF `DT_NEEDED`（如引用 `libc.so.6`/`ld-linux` 即判为非 bionic 构建）；建立“Mod native 兼容补丁”插件类型提供 bionic 重编译库与受控 native 搜索路径替换 | 收集 Axiom、zstd-jni 等真实 jar 样本做 ELF 静态扫描单测（识别准确）+ 真机加载对应 bionic 编译 `.so` 验证 Mod 功能 | `jvm-engine`、`plugin-manager` |
| **R-12** | **超分 A 模式拿不到深度/运动矢量或 Vulkan swapchain hook 不稳定；商业超分 SDK 授权受限** | S2 / P-H | 严格先做分辨率缩放与空间超分（只需颜色缓冲）；深度/运动矢量未验证时 UI 禁用时间超分与运动矢量帧生成；闭源商业 SDK（如某些 DLSS/XeSS 特定库或 FSR 特定二进制包）核对再分发许可后才集成，优先开源 FSR1/自研 shader | 对每个声明支持的渲染器抓帧验证深度非全零/非全一、运动矢量非恒零；错误禁用项测试覆盖 | `enhancement-engine` |
| **R-13** | **超分/帧生成 B 模式延迟增加、Android 屏幕捕获权限与 Surface 限制**：MediaProjection 每次启动弹窗、Android 14+ 单次 VirtualDisplay 限制与 `mediaProjection` FGS 类型；捕获再显示增加 1–3 帧管线延迟 | S2 / P-M | B 模式明确标记实验性与兼容性边界；优先验证同进程离屏 `SurfaceTexture` 方案；每次 MediaProjection 会话只建一个 VirtualDisplay 并复用；测量输入到显示延迟并设自动关闭阈值 | 高帧率慢动作拍摄（≥240fps 外部高速摄影或专用延迟工具）比较关闭/开启 B 模式的端到端延迟增量；权限拒绝与旋转测试 | `enhancement-engine` |
| **R-14** | **ADB/Root 调频写错节点、进程被 SIGKILL 后无法恢复原值、绕过温控引发过热或硬件损坏** | S1 / P-M | 默认只读监控、调频默认关闭；写前七步门禁（存在、权限、范围、原值快照、退出恢复、崩溃回滚、尊重温控）；只写安全 governor/频率上限不碰 thermal 阈值；优先非持久调度接口 | 模拟修改后立即 `kill -9` 游戏与工具进程，验证看门狗/下次启动恢复原始值且逐字节一致；校验尝试写非法频率/温控节点被代码层拒绝 | `system-access` |
| **R-15** | **下载镜像投毒、Range 拼接新旧文件、ZIP Slip 路径穿越或磁盘写满** | S1 / P-M | 哈希来自官方元数据或本地 SHA-256 锁文件，不信镜像自报；严格校验 206 与 `Content-Range` 偏移/总长、ETag 变化重下；下载前检查可用磁盘空间；所有 zip/tar 条目做 canonical 路径包含校验与符号链接限制 | 故障注入测试（200 伪 206、偏移错位、跨源 ETag 变化、SHA 错、`../evil` 与绝对路径 zip 条目）100% 被拦截且不污染原文件 | `download-manager` |
| **R-16** | **插件供应链投毒与 TOCTOU**：GitHub 账号被盗替换 Release、恶意 Manifest 夸大兼容、验证后替换 `.so`、信任列表降级回滚 | S1 / P-M | Ed25519 签名 + SHA-256 摘要 + 签名信任列表防回滚 + 封禁列表优先（BANNED 不可绕过）；native 消费前立即重算哈希/复检签名（参考 VPL）；staging 原子切换与版本回滚 | 测试包内 `.so` 篡改后安装通过但在加载前替换文件的 TOCTOU 攻击用例，必须在最终加载门禁拦截；回滚攻击拒绝 | `plugin-manager` |
| **R-17** | **AI Agent API 被局域网访问或遭 Prompt Injection 滥用**：绑定 `0.0.0.0` 暴露控制口；恶意网页/服务器日志诱导 Agent 自动调用插件安装/切驱动 | S1 / P-L（设计防御后）/ 若不做防御则 P-H | 硬编码仅绑 `127.0.0.1`/`::1`（代码审查 + 测试断言绑定地址）；随机 Token 与独立 Agent scope；危险端点必须用户在原生 UI 对**服务端生成的具体操作摘要**点确认（不信任 Agent 提交的说明文字）；默认无任意路径参数；一键撤销与审计日志 | 网络接口测试确认非 loopback 地址连接拒绝；无 Token/错 Token/跨 Agent Token 访问全部 401/403；伪造确认 ID/过期确认票据全部失败 | `agent-api` |
| **R-18** | **工具链过时与版本矩阵错配**：当前沙箱 Flutter 3.0.0（2022）、JDK 20、Gradle 9.8.2；AGP/Gradle/JDK/Kotlin 版本组合不当会导致第二阶段构建直接失败 | S3 / P-H | 不强行用现有旧 Flutter 写生产 UI；第二阶段准备时锁定官方兼容矩阵（推荐 AGP 8.13+ 官方测试的 Gradle/JDK 组合，JDK 17/21 toolchain，NDK r28+，升级稳定版 Flutter）；Android Gradle 插件与纯 JVM/Kotlin 模块分开版本目录管理 | 在干净 CI 环境跑 `./gradlew test` 与 Flutter `analyze`/`test` 一次通过，记录完整版本 lock | 工程基础设施 |
| **R-19** | **测试矩阵覆盖不足导致“纯净版能跑=兼容良好”或 benchmark 作弊**：热降频、单次运行偶然性、不同分辨率对比等 | S2 / P-M | 按 `REQ-TST-01/02` 固定测试脚本、至少 3 次重复取中位数并保留原始帧时间 CSV；记录室温/起始温度与 SoC 温度；强制包含 Forge/Fabric/NeoForge/Quilt 与典型重度 Mod 组合 | 评审任何优化 PR 时必须附 benchmark JSON/CSV 与模组列表哈希，缺数据合并门禁不通过 | 测试负责人 / `tests` |
| **R-20** | **当前阶段无 Android SDK、无真机、无 GPU 环境导致关键验证无法在本沙箱闭环** | S2 / 已发生 | 本阶段诚实把验证分为“本机已验证”（纯逻辑 PoC）与“待真机验证”；提前写好可在真机一键运行的 `:probe` 测试 APK 规格与命令脚本，避免环境到位后再临时设计实验 | 发起人提供真机或云真机调试通道后，2 个工作日内执行 T-12~T-15 并回填验证报告 | 项目管理 / 发起人协作 |

---

## 4.2 三个必须优先做实验证伪的“未知假设”

在投入大规模编码前，以下三个假设一旦不成立，会改变底层技术路线，因此排在第一阶段真机验证首位：

1. **假设 H1：现代 HotSpot（JDK 25）+ 官方原生 Vulkan（MC 26.2+）在 `:game` 独立进程 + 自定义安全视口 `Surface` 下能稳定共存。**
   - 证伪信号：JLI 启动与 Vulkan Surface 创建死锁/崩溃，或内缩后 swapchain `ANativeWindow` 缓冲大小与输入坐标错配。
   - 若证伪的备选路线：改为 `SurfaceView`/`TextureView` 容器内原生尺寸不变、通过 game framebuffer/render-scale 调整保护左上 F3（需检查 MC 是否支持改变 GUI/framebuffer 布局）；或优先 OpenGL + Zink/ANGLE 路线。
2. **假设 H2：驱动加载主线选 FCL `androidnsbypass` 派生或 libadrenotools 能在目标 Android 版本与 16KB 设备上免 root 可靠加载 Turnip，且不要求不可接受的打包牺牲。**
   - 证伪信号：非 root 命名空间 hook 在目标系统版本失效、4KB 对齐驱动在 16KB 内核拒绝映射、或系统驱动在 MC 官方 Vulkan 下本身已满足全部需求且 Turnip 无实测收益。
   - 若证伪的备选路线：非 root 自定义驱动作为“可选增强”，默认使用系统驱动；需要 Turnip 的设备提供 ADB 辅助授权流程（只提权执行特定配置辅助，而非让游戏进程长期持 root）。
3. **假设 H3：上游可复用运行时/下载核心与我们的模块边界能够在 GPL-3.0 / LGPL-3.0 边界下干净组合，不需要大改上游源码到难以跟随上游同步。**
   - 证伪信号：必须改动上游数百个内部类才能接入 `LaunchPlan` 和实例隔离。
   - 若证伪的备选路线：把上游游戏启动核心收敛为**独立运行时子进程/独立的 fork 仓库分支**，上游只做定期 merge，外部通过文件化 `LaunchPlan`、环境注入层与结果事件文件通信（防腐层 ACL），减少侵入式修改。
