# 在 iQOO V2507A（KernelSU + Operit）上免电脑使用本项目的快速指南

适用场景：**没有电脑**，只有你自己的 iQOO Z10 Turbo+（型号 `V2507A`、天玑 9400+、Immortalis-G925、Android 16、KernelSU Root、已安装 Operit）。联想小新 Pad Pro 13 **无 Root**，作为无 Root 对照设备。

---

## 1. 这个压缩包现在是什么？（先说清楚，避免误解）

本压缩包是当前阶段的**完整项目工程快照**：
- 完整总纲与 5 个 `AI_CONTEXT/` 上下文文件；
- 六项核心设计文档、十阶段路线图、风险清单、12 份领域专题设计；
- 10 个业务根模块的职责边界 README（**这些模块还没有整套业务实现代码**）；
- 5 组本机验证原型 PoC（安全区几何、GC 探针、ELF 检查、Range 下载、插件签名门控）；
- 新增的**社区 DH 插件预装包准备器**（`tools/native-compat/`）和 **Operit/安卓本机探针脚本**（`tools/operit/`）。

**当前还不是可以直接安装开玩的完整启动器 APK。** 可安装的最小测试 APK（`DeviceProbe` + `:game` 生命周期验证）是下一阶段任务（T-11/T-12），做出来后会另外发 APK 和源码给你。把它交给 Operit 是为了让它**在手机上继续读取统一上下文、跑验证、收集真机报告**，避免无电脑断档。

---

## 2. 在手机上怎么解压和导入 Operit

1. 把本压缩包（例如 `MinecraftLauncher-phase1-20261226.zip`）下载到手机的 `Download`（下载）目录。
2. 打开手机自带文件管理器（或 Operit 自带文件/解压工具），把压缩包解压到一个固定位置，例如：
   - 推荐：`/sdcard/Download/MinecraftLauncher/`
   - 注意解压后根目录应是包含 `AI_CONTEXT/`、`README.md`、`OPERIT_QUICKSTART.md` 的那一层，不要多套两层同名文件夹。
3. 打开 **Operit → 工作区 / Workspace**，选择或添加刚才解压的目录作为工作区。
4. 在 Operit 的权限设置里：
   - 文件读写、终端执行设为“每次询问”（由你点确认，最安全）；
   - Root（KernelSU）通道**按需授权**：只有你主动运行带 `--probe-root` 的命令时才点允许；
   - 不要把 Root 终端交给来源不明的第三方脚本。本项目的所有脚本你都可以先在 Operit 里打开查看源码，全部是纯文本。

---

## 3. 直接复制这段提示词发给手机上的 Operit

> 请在当前工作区（MinecraftLauncher）执行第一阶段核验与真机基础信息采集，全程不要删除任何项目文件，不要修改系统温控或调频文件：
> 1. 先完整阅读 `AI_CONTEXT/PROJECT_MASTER_PROMPT.md`、`AI_CONTEXT/DEVELOPMENT_RULES.md`、`AI_CONTEXT/DECISIONS.md`、`AI_CONTEXT/CURRENT_PROGRESS.md`、`OPERIT_QUICKSTART.md`。
> 2. 用 `sha256sum -c SHA256SUMS.txt` 校验压缩包完整性（如果个别行因为后续生成报告变动，请如实列出变动文件）。
> 3. 区分两种执行环境：Operit 内置 Ubuntu 24 终端默认是 **PRoot/glibc**，不是安卓 Bionic。在 Ubuntu 终端里运行 `bash tests/run_phase1_tests.sh` 只能算 **Linux/PRoot 宿主逻辑测试**，不要把里面的 Java GC 结果当成安卓 Bionic 的 ZGC 结论。若提示缺 `python3/javac/java/openssl`，列出需要 `apt install` 的包名并先问我是否安装。
> 4. 通过你的 **Android 原生 Shell / 系统命令工具**（优先走安卓 `/system/bin/sh` 通道，而不是只在 Ubuntu PRoot 里跑）执行：
>    `sh tools/operit/android_device_probe.sh --out /sdcard/Download/ml-device-android-shell.json`
>    然后**向我请求一次 KernelSU Root 授权确认**，再执行：
>    `su -c 'sh <本脚本绝对路径> --probe-root --out /data/local/tmp/ml-device-root.json'` 或经授权的 `--probe-root` 版本，把结果合并保存到 `/sdcard/Download/ml-device-ksu.json`。读取并对比两次的 `pageSizeBytes`、内存和 `rootAvailable`。
> 5. 把步骤 3、4 的输出和两份 JSON 打包成 `/sdcard/Download/ML-Phase1-Report-<日期>.zip`。完成后把 zip 文件路径和 10 行以内中文摘要发给我，我再把 zip 通过聊天软件的附件功能发回给主架构师 AI 分析。

---

## 4. 为什么脚本特意区分 Android 原生 Shell 与 PRoot？

| 运行位置 | C 库 / 进程环境 | 能测什么 | 不能代表什么 |
| --- | --- | --- | --- |
| Operit 内置 Ubuntu 24 终端（PRoot） | Ubuntu glibc，路径映射由 PRoot 模拟 | 跑 Python 单元测试、编译 Java PoC、验证脚本逻辑 | **不能证明**安卓 Bionic 的 `JLI_Launch`、ZGC、linker namespace、Turnip `dlopen` 能成功 |
| Android 原生 Shell（`/system/bin/sh`，含 `su -c`） | Bionic、真实 `/system` 命名空间、真实 SELinux 规则 | 读真实 `getprop`、`getconf PAGE_SIZE`、SELinux 状态、Root `id`、后续用 `am start` / `run-as` 拉起测试 APK | 仍然不能代替游戏 Activity 里的真实 Vulkan Surface 与渲染压测 |
| 未来的最小验证 APK（T-12～T-15） | 真实 Android App 进程、`:game`、`:probe`、硬件驱动 | ZGC 压测、进程存活、自定义驱动加载、实时画面 F3 内缩与 `PixelCopy` | 尚未构建，不提前标通过 |

---

## 5. 没有电脑时，其他几台手机怎么配合测试？

- **联想小新 Pad Pro 13（无 Root）**：装未来的最小测试 APK，点“运行测试并导出报告”，用微信/QQ/互传把生成的 zip 发到你的 iQOO，你再发到本项目对话里。不需要 Root，也不需要 USB 连电脑。
- **朋友的一加 Ace 6 / 荣耀 WIN RT（无 Root）**：只发一个精简的 `DeviceProbe.apk` 给他们，装完点一下导出 zip，微信发给你即可，测完可卸载。
- **真我 Q3s（左上挖孔）**：作为左上挖孔 + F3 保护的专项对照，同样用本机测试 APK 导出报告和外拍照片。
- **API 30（安卓 11）底线**：不靠你手头的机器降级，后续用 GitHub Actions 云端 Android Emulator API 30（arm64 或 x86_64 对应构建）自动跑冒烟测试，你只收 CI 报告链接或产物。
