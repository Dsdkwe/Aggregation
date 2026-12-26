# 第一阶段本机验证报告（PHASE1 VERIFICATION REPORT）

> 由 `bash tests/run_phase1_tests.sh` 自动生成。生成时间（UTC）：`2026-12-26T09:11:10.378175+00:00`；总耗时：`7615 ms`。

## 结论摘要

- 本机可执行验证套件总数：**7 组**；全部通过：**是（ALL PASS）**
- 安全区 Java 参数化测试：**13 个测试场景 / 58 条断言**
- Python `unittest` 测试：**共 54 个用例**
- 代码版本：`29a3ded8f4e5b0fdd9308ffe576f1d93e4eb1bba`（运行脚本时工作区有未提交修改：`true`）

## 环境事实

| 项目 | 实测值 |
| --- | --- |
| 主机环境 | `Linux x86_64`（无 Android SDK / NDK / adb） |
| Java / javac | `openjdk version "20" 2023-03-21` / `javac 20` |
| OpenSSL | `OpenSSL 3.0.13 30 Jan 2024 (Library: OpenSSL 3.0.13 30 Jan 2024)`（用于真实 Ed25519 签名与验签） |
| Python | `3.11.1` |
| 真实 Turnip 对照样本 SHA-256 | `b2e90b5ad46eaf4e216e474fa40a23b8500cf4a52897c41463c0bb1006de76b9` |

## 各测试套件结果

| 任务 ID | 套件 | 测试数量 / 指标 | 退出码 | 结论 |
| --- | --- | --- | --- | --- |
| T-06 | 安全区域圆角几何与输入逆变换（Java） | 13 场景 / 58 断言 | `0` | PASS |
| T-07 | JVM GC 二进制能力探针（真实 JDK + mock 反例） | 12 用例（失败 0，错误 0，跳过 0） | `0` | PASS |
| T-08 | ELF ABI / 16KB PT_LOAD 对齐 / DT_NEEDED 检查（合成 + 真实 Turnip） | 12 用例（失败 0，错误 0，跳过 0） | `0` | PASS |
| T-09 | HTTP Range 续传 / 镜像哈希锁定 / 待修复与阻断状态机 | 10 用例（失败 0，错误 0，跳过 0） | `0` | PASS |
| T-10 | 插件 Manifest / OpenSSL 3 Ed25519 / 权限门控 / TOCTOU 与回滚 | 11 用例（失败 0，错误 0，跳过 0） | `0` | PASS |
| T-10P | 社区插件内部原生预装准备器 / Operit 探针脚本（无 Root 默认不弹 su） | 9 用例（失败 0，错误 0，跳过 0） | `0` | PASS |
| T-05-GATE | 文档与模块职责 README 完整性 / 专有协议零混入检查 | 检查 30 文档 + 10 README | `0` | PASS |

## 关键实测发现（带证据标签）

1. `[已验证-本机]` **JDK 20 GC 探针**：`{"G1": true, "PARALLEL": true, "ZGC": true, "ZGC_GENERATIONAL": false}`。其中 G1 / Parallel / ZGC 探针均通过（真实 `-Xlog:gc:stdout` 标识匹配 + 退出码 0），而 JDK 20 传入 `-XX:+ZGenerational` 被 JVM 真实拒绝（`ZGenerational` 未识别），证明“加参数不等于分代 ZGC 可用”护栏有效。
2. `[已验证-本机]` **真实 FCL Turnip 二进制静态检查**：`libvulkan_freedreno.so` ABI=`arm64-v8a`，页对齐判定=`4KB_ONLY`（`p_align=0x1000`，非 16KB 对齐），`DT_NEEDED` 共 9 项，其中厂商/非纯 NDK 依赖为 `libcutils.so, libhardware.so`。这直接验证了：16KB 设备必须重新编译对齐驱动，且 linker namespace 必须允许解析 `libcutils/libhardware` 等厂商库。
3. `[已验证-本机]` **OpenSSL 3 Ed25519 与 OpenSSL CLI 细节**：`pkeyutl -rawin` 要求 `-in` 为可定位大小的文件（管道 stdin 报 `unable to determine file size`），正式 Android 实现若用 BouncyCastle/Conscrypt 原生 Ed25519 API 则不受此 CLI 约束；PoC 已用临时文件完成真实签验、篡改拒绝、BANNED 不可绕过、TOCTOU 加载前复检与崩溃回滚测试。
4. `[已验证-本机]` **下载故障注入**：仅绑定 `127.0.0.1` 的临时 HTTP 服务器验证了 1 字节 Range 探测遇 200 回退、断流恢复、预置 `.part` 偏移续传、`Content-Range` 起点/总长错误拒绝、ETag 中途变化废弃旧块重下（不混拼新旧字节）、坏镜像 SHA-256 失败自动切源且不污染已有好文件，以及非关键缺失 `READY_WITH_PENDING_REPAIRS`（`PENDING_REPAIR`）vs 关键缺失 `BLOCKED` 与 ZIP 路径穿越/符号链接拦截。

## 明确未在本机验证的项目（严禁误读为已完成）

- Android APK / AAR 构建与 16KB ZIP 打包实测（本机无 Android SDK/NDK）。
- `:game` 进程 + 前台服务在模式 A/B 下被销毁主 UI、切后台、`kill -9` 后的存活与重连表现（T-12）。
- Android/Bionic 上 JRE 8/17/21/25 的 `JLI_Launch`、信号链稳定性与 ZGC 长时分配压测（T-13）。本机 x86_64 Zulu JDK 20 结果**不能外推**为手机端 HotSpot ZGC 可用。
- Turnip 免 root linker namespace 动态加载与 `vkCreateAndroidSurfaceKHR` 真机初始化（T-14）；静态 4KB 对齐发现问题后需在真机对照 16KB 重编译包。
- 圆角屏实体遮挡下实时 F3 目视/外拍与 `PixelCopy` 检查（T-15，**F2 截图正常不算通过**）。
- 模组兼容性矩阵（Forge/Fabric/NeoForge/Quilt + Create/VS 等）与超分/帧生成实际效果。

原始 JSON 报告：`tests/phase1/reports/phase1_test_report.json`；Turnip 完整静态报告：`tests/phase1/reports/turnip_elf_sample.json`；JDK GC 探针原始报告：`tests/phase1/reports/jvm_gc_probe_report.json`。
