# tools/kbase-probe — Mali kbase uAPI 与 PanVK 直载探针

两个**只读探测**用的最小 C 程序，用于在真机上完成两件此前只能推断的事：

| 文件 | 作用 | 是否需要 root |
| --- | --- | --- |
| `kbase_ver_probe.c` | 读 kbase sysfs + `KBASE_IOCTL_VERSION_CHECK`，取得内核 kbase uAPI(UK) 版本 | 否 |
| `vk_probe.c` | `dlopen` 直接加载 PanVK ICD，跑 instance → physical device → device → buffer/allocate/bind 最小 smoke test | 否 |

两者均**不写文件、不改系统设置**；`vk_probe` 仅在驱动内部申请并释放 1 MiB 显存对象。

## kbase uAPI 定义来源

`kbase_ver_probe.c` 只使用 Arm Mali kbase userspace uAPI 公开头文件的定义
（SPDX：`GPL-2.0 WITH Linux-syscall-note`，本轮取自
`zenithblue-oss/panvk-kbase-android@f9db75de5ee7` 的
`patches/kbase-common/files/include/drm-uapi/mali_kbase_ioctl.h`）：

- `KBASE_IOCTL_TYPE = 0x80`
- `struct kbase_ioctl_version_check { __u16 major; __u16 minor; }`
- CSF 变体（Valhall 五代起，G715/G720/G925）：`_IOWR(0x80, 52, struct ...)`
- JM 变体（Midgard/Bifrost）：`_IOWR(0x80, 0, struct ...)`
- 语义：输入为调用方编译期版本（可为 0），内核**回写**它实现的版本

## 构建

两个都需要 Android bionic 二进制，使用 NDK r29 clang：

```bash
CC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android35-clang
$CC -static -O2 -Wall -o kbase_ver_probe kbase_ver_probe.c   # 静态
$CC -O2 -Wall -o vk_probe vk_probe.c -ldl                     # 必须动态（要用 dlopen）
```

推到设备（`/data/local/tmp/kv/`）后直接执行。要测 PanVK 时把候选驱动的
`libvulkan_panfrost.so` 一起放进去（默认路径即 `/data/local/tmp/kv/libvulkan_panfrost.so`，
也可用 argv[1] 指定）。

## 本机实测结果 [已验证-本机] 2026-12-26，v2507a / MT6991 / Mali-G925-Immortalis

### 1. kbase uAPI 交叉验证

```
PROBE-BEGIN uid=0 euid=0
SYSFS /sys/module/mali_kbase_mt6991_r49/version: r49p1-03bet0 (UK version 1.30)
SYSFS /sys/class/misc/mali0/device/gpuinfo: Mali-G925-Immortalis 12 cores r0p1 0x0D080300
SYSFS /sys/module/mali_kbase_mt6991_r49/srcversion: FE4F1DAB96372B83ED8AD34
NODE /dev/mali0: OPEN-OK fd=3
IOCTL /dev/mali0 CSF(nr52): rc=0 errno=0(Success) -> major=1 minor=30
NODE /dev/mali: OPEN-FAIL errno=2(No such file or directory)
PROBE-END
```

- **sysfs 与 ioctl 两路一致：uAPI(UK) = 1.30**，DDK = r49p1。即此前从 sysfs 字符串得到的
  「UK version 1.30」不再是单一来源。
- `su 2000`（非 root，普通 app UID）运行结果**完全相同**；`/dev/mali0` 权限为 `crw-rw-rw-`
  (0666)，**本机探测 kbase 版本无需任何 Root 权限**。
- 与上游告警对齐：zenithblue README 指出「kbase uAPI < 1.34 时，近乎吃满显存的游戏可能
  挂死 GPU（Fallout 4 复现）」，缓解开关 `PANVK_KBASE_TILER_IR=0`。
  本机 **1.30 < 1.34**，因此落在该风险带内 —— 这是真机压测时必须带对照组的项目，
  也是 `ADR-0016` 把 PanVK 关在「实验白名单」里的直接原因。

### 2. PanVK 直载 smoke test

被测对象：`Mesa-PanVK-Android-v27.0.0-521d5e60aa.adpkg.zip`（= adrenotools 包内同一
`libvulkan_panfrost.so`，31,221,680 B，SHA-256 `96529f74c4e7d2eb0200c557e50c887157823b50ef68b264abf36a5c70f63388`，
与包内 `MANIFEST.json` / `SHA256SUMS` 一致；Mesa 27.0.0-devel git-521d5e60aa，profile
`universal-v6-v14`，`minApi 35`，release 标记为 `prerelease: true, published: false`）。

```
WARNING: panvk is not a conformant Vulkan implementation, testing use only.
DLOPEN-OK /data/local/tmp/kv/libvulkan_panfrost.so
instanceVersion rc=0 1.4.370
vkCreateInstance rc=0
vkEnumeratePhysicalDevices rc=0 count=1
deviceName=Mali-G925-Immortalis MC12 type=1 api=1.4.370 driverVersion=0x06863063 vendorId=0x13b5 deviceId=0xd8300015
memoryTypes=3 heaps=1
  heap[0] size=8511MB flags=0x1
queueFamilies=2 flags0=0xf count0=2
vkCreateDevice rc=0
vkCreateBuffer rc=0
buffer req size=1048576 align=64 memTypeBits=0x7
vkAllocateMemory rc=0
vkBindBufferMemory rc=0
vkDeviceWaitIdle rc=0
VK-PROBE-END
```

- `vendorId=0x13b5`（Arm）、`deviceId=0xd8300015`、`driverVersion=0x06863063`（Mesa 编码）。
- **不经过 Vulkan loader、不经过 AdrenoTools 包装**，直接 `dlopen` 即完成实例创建到
  显存绑定全链路；`su 2000` 非 root 同样全部 `rc=0`。
- 带 `PANVK_KBASE_TILER_IR=0` 重跑同样全部 `rc=0`（说明该缓解开关在本构建中确实存在且可用；
  `strings` 中 `PANVK_KBASE_*` 共 30+ 个可调项，含 `PANVK_KBASE_TILER_IR`）。
- **未覆盖**（仍 `[待验证-真机]`）：Vulkan loader / AdrenoTools 包装路径下的驱动替换、
  `vkCreateAndroidSurfaceKHR` 真实窗口渲染、长时间高负载下的 GPU hang 复现（1.30 风险带）。

## 纪律

- 这两个探针只证明「内核接口与驱动可初始化」，**不构成任何性能/兼容性结论**，
  更不得据此把 PanVK 改为默认驱动（见 `AI_CONTEXT/DECISIONS.md` ADR-0016）。
- 探针源码随仓库公开，便于复现；被测驱动的 `.so` **不随仓库分发**（体积 + 许可原因，
  仅在实验白名单路径下由用户自行下载并校验 SHA-256）。
