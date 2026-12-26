# `driver-manager` — GPU 驱动导入、绑定、验证与回滚

当前状态：第一阶段完成静态 ELF/16KB `PT_LOAD`/`DT_NEEDED`/SHA-256 PoC（`tests/phase1/elf_check`，已实测真实 Turnip 库为 4KB 对齐且依赖 `libcutils`/`libhardware`）。免 root 动态加载尚未真机验证。

## 职责
- 驱动来源类型：Android System Driver（默认与兜底）、Adreno/Turnip、Mali/PanVK（实验性、绑 `mali_kbase` 内核版本白名单，绝不承诺通用）、自定义驱动包、后续第三方 Driver Backend SPI。
- 驱动包导入：ZIP 防路径穿越/解压炸弹、`meta.json` 与许可证文件检查、SHA-256 内容寻址不可变目录存储。
- ELF 静态预检：ELF32/64、`e_machine` ABI 匹配、程序头边界、`PT_LOAD` 4KB/16KB 对齐与同余条件、`DT_DYNAMIC`/`DT_STRTAB`/`DT_NEEDED` 解析与公开 NDK / vendor 系统库 / 包内私有库 / 未知缺失库分类。
- 自动识别：SoC 属性与 Vulkan 物理设备 `vendorID`/`deviceName` 双路交叉，防 `SOC_MANUFACTURER` 误判。
- 实例绑定 `DriverBinding` 持久化、启动前配置快照（`lastKnownGood` / `candidate`）、在 `:probe` 中执行动态 namespace 加载验证（`driverLoadState` + 物理设备 `driverUUID` 匹配，而非只看 `dlopen` 句柄非空）与失败自动回滚/隔离名单。
- 研究并验证 FCL `androidnsbypass`/linkerhook 与 libadrenotools 两条主线（含 `useLegacyPackaging` 与 16KB 打包取舍，风险 R-07）。

## 硬红线
- `.so` 只存应用内部私有目录（禁止 sdcard）；native hook 库隐藏默认符号、严禁导出 `android_*` 同名数据符号；运行时不硬编码 4096 页大小；驱动 turbo 不绕过厂商温控。
- 详细设计：[`docs/drivers/DRIVER_MANAGER_DESIGN.md`](../docs/drivers/DRIVER_MANAGER_DESIGN.md)、`REQ-DRV-01..06`。
