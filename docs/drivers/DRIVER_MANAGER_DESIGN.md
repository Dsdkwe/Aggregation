# GPU Driver Manager 设计

状态：第一阶段完成静态 ELF/依赖/对齐/SHA-256 PoC（`tests/phase1/elf_check`）与绑定/快照/回滚契约；真机免 root 驱动加载尚未验证（T-14）。关联 `REQ-DRV-01..06`、ADR-0006。

## 1. 支持类型与诚实边界

| 类型 | 说明 | 第一阶段承诺 |
| --- | --- | --- |
| `System Driver` | Android 设备系统 Vulkan ICD（默认与最终兜底） | 默认始终可选；失败快照回滚目标之一 |
| `Adreno / Turnip` | Mesa freedreno Vulkan 驱动（`libvulkan_freedreno.so`）面向 Qualcomm Adreno | 静态检查、导入、实例绑定、回滚；免 root 实际加载 T-14 真机验证 |
| `Mali / PanVK` | Mesa panfrost Vulkan 驱动（`libvulkan_panfrost.so`） | **实验性、不承诺通用**。AdrenoTools 机制不能直接当 Mali 通用方案；必须检查 `mali_kbase` 内核版本与具体 GPU 支持矩阵 |
| 自定义驱动后端 | 用户导入符合规范的驱动包（含自编译 Mesa/厂商适配 ICD） | 走统一静态门禁、namespace 预检与快照回滚 |
| 第三方 Driver 插件 | 实现版本化 `DriverBackend` SPI 的扩展 | 第一阶段仅内部接口契约；第三阶段后按插件市场安全门禁开放 |

## 2. 驱动包格式与不可变存储

导入包为 ZIP，必须包含：
- `meta.json`：`packageId`、`name`、`version`（SemVer）、`icdLibrary`（如 `libvulkan_freedreno.so`）、`driverKind`（`TURNIP`/`PANVK`/`CUSTOM_VULKAN`）、`targetGpuFamilies`（`["adreno"]` 等）、`minAndroidApi`、`minMesaVersion`（可选）、`supportedPageSizes`（`[4096, 16384]` 声明，最终以 ELF 对齐实测为准）、`sourceUrl`、`sourceCommit`、`licenseSpdx`、`licenseFile`（必填且存在于包内）、`sha256`（声明各 `.so` 预期哈希，若有）。
- `lib/<abi>/*.so`：主 ICD `.so` 及私有伴随 `.so`（不得依赖 `/sdcard` 路径）。

导入流程：
1. **ZIP 安全**：拒绝绝对路径、`..`、符号链接条目；限制条目数（≤256）、单 `.so` 大小（≤512MB）、总解压大小（≤1GB）与压缩比（防 zip bomb）；校验无重复文件名。
2. 读取 `meta.json`，强制 `licenseSpdx` 非空且包内许可文件存在；不默认假设 Turnip 一定 MIT（具体 Mesa 版本/第三方补丁按包声明核对）。
3. 对每个 `.so` 流式计算 SHA-256；若 `meta.json` 或外层签名声明了 SHA-256 则比对（声明不符直接拒绝）。把包复制到内容寻址目录 `<files>/drivers/sha256-<bundleHash>/`，写入只读权限，激活指针用原子 rename 更新。
4. 运行 `elf_inspector`（PoC 逻辑演化为 native/Kotlin 共用库）生成 `ElfInspectionReport`。

## 3. ELF 静态预检（已在 PoC 实现并实测真实样本）

检查项与判定规则：
- **文件头与类别**：magic `0x7F 'E' 'L'`；`EI_CLASS`（1=ELF32 / 2=ELF64）；`EI_DATA`（1=小端 / 2=大端，Android 目标只接受小端）；`e_type` 应为 `ET_DYN (3)`（共享库，拒绝可执行文件或 relocatable `.o`）；`e_machine` 映射 ABI：`0x28 (EM_ARM)`→`armeabi-v7a`、`0xB7 (EM_AARCH64)`→`arm64-v8a`、`0x03`→`x86`、`0x3E`→`x86_64`。设备目标 ABI 与 `e_machine` 不匹配则 `BLOCKED`（比如把 x86_64 库导入 arm64 手机）。
- **程序头完整性**：`e_phoff`、`e_phentsize`、`e_phnum` 必须在文件大小范围内，`p_offset + p_filesz ≤ fileSize`（整数溢出用 64 位无符号/大整数检查），损坏头一律拒绝。
- **`PT_LOAD` 页对齐**：
  - 读取每个 `PT_LOAD` 段的 `p_align`，并验证映射同余条件 `(p_vaddr - p_offset) mod pageSize == 0`；
  - 对每个候选页大小（4096 与 16384）独立判定：若所有 `PT_LOAD` 的 `p_align ≥ 16384` 且对 16384 同余成立，则标记 `pageAlignment = "16KB_COMPATIBLE"`（同时记录最小 `p_align`）；若只对 4096 同余且 `p_align` 为 4096，标记 `"4KB_ONLY"`。
  - **本机真实发现**：FCL 仓库预置的 `arm64-v8a/libvulkan_freedreno.so`（约 10MB）`PT_LOAD` `p_align = 0x1000 (4096)`，即 `4KB_ONLY`！在 4KB 内核可映射，在 16KB 页大小设备上若 loader 严格要求 16KB 对齐则存在加载失败风险（T-14 对照实测）。本启动器自有打包/编译的驱动必须用 NDK r28+ 或 `-Wl,-z,max-page-size=16384` 重新构建为 `16KB_COMPATIBLE`。
- **`DT_NEEDED` 依赖闭包**：遍历 `PT_DYNAMIC`（`p_type == 2`）项直到 `DT_NULL (0)`，收集 `DT_STRTAB (5)`（虚拟地址）、`DT_STRSZ (10)`（字符串表大小）、`DT_NEEDED (1)`（字符串表偏移）。用 `PT_LOAD` 段把 `p_vaddr` 映射为文件偏移（找满足 `p_vaddr ≤ addr < p_vaddr + p_filesz` 的段：`fileOff = p_offset + (addr - p_vaddr)`），在 `strtab` 的 `strsz` 有界范围内读取 NUL 结尾字符串（不读到越界内存，不假设字符串一定以 NUL 终止于段尾）。依赖分四类：
  1. 公开 NDK 系统库：`libc.so`、`libm.so`、`libdl.so`、`liblog.so`、`libnativewindow.so`、`libandroid.so`、`libsync.so`、`libz.so`（部分如 `libz` 在较新 API 可用，按 `minApi` 白名单表）；
  2. Android vendor/私有系统共享库：`libcutils.so`、`libhardware.so` 等——Turnip 真实依赖这些，**不能一刀切判为错误**，标记 `vendorSharedLibs` 并要求 namespace 内可解析验证；
  3. 包内私有伴随库：包内存在同名 `.so` 且也放入同一加载目录/namespace `LD_LIBRARY_PATH`；
  4. 未知/缺失库：不在上述集合且包内没有 → 预检警告或 `BLOCKED`（在 16KB/严格 linker namespace 下可能 `dlopen` 失败）。

## 4. Android Linker Namespace 与加载验证

### 为什么不能只 `System.load(path)` 或只看 `dlopen` 非空
- Android linker 把应用 native 库放在 `classloader-namespace`，系统 Vulkan loader（`libvulkan.so`）加载 ICD 时使用的 namespace 取决于它自身所在 namespace 与 driver 加载路径（应用私有目录中的 `libvulkan.so` 可来自 `System.loadLibrary` 触发的自定义 namespace）。若直接把 Turnip 加载进错误的 namespace，可能：
  - `DT_NEEDED` 的 `libcutils.so`/`libhardware.so` 在 namespace 链接表中不可见 → `dlopen` 失败；
  - 更糟：系统 Vulkan loader 实际加载了**另一个路径的库**，或 `dlopen` 成功但应用内的 Vulkan loader 仍指向系统 ICD——表面返回非空句柄，实际游戏根本没用到 Turnip。

### 两条候选主线（T-14 真机对照选定）
1. **FCL 式 linker namespace hook / `androidnsbypass` 派生**（GPL-3.0，项目若采用 GPL-3.0-only 可合规派生，保留版权与来源 commit）：在目标进程内创建或接管驱动专用 namespace（继承 Vulkan loader 所在 `library_namespace` 的权限与链接关系），hook ICD 打开路径使 Vulkan loader 解析到应用私有目录的目标 `libvulkan_freedreno.so`，并提供 `driverLoadState` 状态回调。FCL 源码已用该机制服务 MC 26.2+ 图形检测链。
2. **libadrenotools**（BSD-2-Clause + `linkernsbypass` 子许可核查）：上游 `driver.h` 明确约束——要求应用设置 `useLegacyPackaging=true`（extractNativeLibs 传统打包语义）、驱动与临时目录不得放在 `/sdcard`、API < 29 无 memfd 支持需 `tmpLibDir`、返回非空句柄也可能 hook 失败并回落系统驱动（故必须检查 `hooks`/`driverLoadState` 与实际物理设备属性）；`adrenotools_set_turbo` 文档明确**仍受热保护约束**，绝不宣传为解除温控。它与 16KB 未压缩打包最佳实践的冲突见风险 R-07。

### 安全编码约束
- 自有 hook `.so` 编译：`-fvisibility=hidden` + linker version script 仅导出显式 JNI/契约函数；**禁止定义与 bionic linker 同名的全局数据符号**（历史崩溃案例：第三方库导出 `android_get_exported_namespace` 数据符号导致函数指针跳到 `.bss`）。`dlsym` 查到的 linker 符号必须校验落在可执行 `.text` 段（读取 `/proc/self/maps` 权限位含 `x`）再调用。
- 16KB：运行时页大小用 `getpagesize()` / `sysconf(_SC_PAGESIZE)`，**严禁硬编码 4096**（内存分配、mmap 偏移、memfd 映射偏移都用实际页大小）。

## 5. 实例绑定、自动识别与配置快照回滚（第一阶段核心契约）

### 自动识别（双路交叉）
- 静态信息：`Build.HARDWARE`、`Build.SOC_MODEL`（API 31+）、`Build.BOARD`、`/proc/cpuinfo` 的 Hardware（若可读）；SoC→GPU 规则表给出初步 GPU 家族（如 Qualcomm 骁龙 → Adreno 候选）。
- 动态实测：`:probe` 用系统驱动枚举 `VkPhysicalDeviceProperties.vendorID`（Qualcomm `0x5143`、ARM `0x13B5` 等）与 `deviceName`（如 `Adreno (TM) 740`、`Mali-G78`）。`SOC_MANUFACTURER` 在部分 Android 10/11 设备会误报，必须以 `vendorID` + `deviceName` 交叉校正。
- 匹配规则：Turnip 候选必须 `vendorID` 属 Qualcomm/Adreno 且设备 ABI `arm64-v8a`；PanVK 候选必须 ARM Mali 且 `mali_kbase` 版本在实验白名单内。

### `DriverBinding`（按实例持久化）
```json
{
  "schemaVersion": 1,
  "kind": "TURNIP",
  "driverId": "mesa-turnip-25.x",
  "bundleSha256": "…",
  "icdLibraryName": "libvulkan_freedreno.so",
  "icdInternalPath": "/data/user/0/<pkg>/files/drivers/sha256-…/lib/arm64-v8a/libvulkan_freedreno.so",
  "boundGpu": { "vendorId": 20803, "deviceNamePattern": "Adreno.*7[4-9]0" },
  "minPageSizeRequired": 16384,
  "source": "BUNDLED_VERIFIED|USER_IMPORTED|PLUGIN"
}
```

### 快照事务与回滚状态机
1. 每次变更驱动或四轴图形配置：保留 `lastKnownGood`（上次通过 30s 稳定窗的配置）不动，写入 `candidate` 与 `pendingVerification=true` 到实例 `driver-snapshot.json`（`.tmp` + `fsync` + rename）。
2. 启动前在 `:probe` 做预检 + 动态驱动验证：输出 `SUPPORTED / FAILED_ELF_ALIGNMENT / FAILED_NAMESPACE_DEPENDENCY / FAILED_DL_OPEN / FAILED_INSTANCE / FALLBACK_SUSPECTED / TIMEOUT / CRASHED`。
3. 预检失败 → 不进入游戏，直接回滚 `active = lastKnownGood` 并展示原因。
4. 预检通过 → 写入 `:game` 启动参数快照后启动游戏；观察窗内若发生 native crash、`SIGABRT/SIGSEGV`、60s 无窗口/无首帧、用户报告黑屏卡死，或驱动 `loadState` 与 `driverUUID` 不匹配：
   - 自动回滚到系统驱动（或 `lastKnownGood`）；
   - 把 `(bundleSha256, Build.FINGERPRINT, gameBackend)` 记入实例 `quarantine.json`，防下次 `AUTO` 再次选中（手动强制除外且需确认）；
   - 重启 UI/重连会话时检查 `pendingVerification` 未清除 → 执行回滚。
5. 稳定运行 ≥30s（可配置）且无 Vulkan 错误回调致命事件 → 将 `candidate` 原子提升为 `lastKnownGood`，清 `pendingVerification`。

## 6. 第三方 Driver Backend SPI（后续阶段）
接口方法：`descriptor()`（支持 GPU 家族、所需权限、最低 API）、`preflight(binding)`、`prepareNamespace(env)`、`loadEvidence()`。插件声明支持 Mali 时**不豁免**内核 KMD 版本与真机 `:probe` 门禁；插件 native 代码加载遵循插件系统 Ed25519 签名、BANNED 优先与加载前哈希复检。
