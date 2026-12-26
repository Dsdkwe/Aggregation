# `launcher-ui` — Flutter 启动器主界面模块

当前状态：**第一阶段仅定义职责与边界，未生成 Flutter 业务工程**（本机 Flutter 3.0.0 过旧，需 T-11 升级稳定版）。

## 职责
- 实例列表、实例详情/设置、账号登录引导、下载与修复进度（含醒目的 **`待修复（N 项）`** 角标与 `BLOCKED` 阻断原因）、驱动与图形后端配置页、系统访问授权管理、插件市场与权限确认页、Agent 授权与确认票据弹窗。
- 消费不可变 `ViewState`，通过版本化 `ControlApi`（MethodChannel 调用 + EventChannel 订阅）与原生应用层通信。
- 维护 Design Tokens（颜色、8dp 间距阶梯、圆角、字号、动效曲线与时长）与主题接口；视觉结构与主题分离，未来可选液态玻璃主题用 Flutter 自绘/shader 实现并提供低性能降级开关。

## 明确禁止（硬边界）
- **不写** JVM 参数拼接、`-Xmx` 计算、GC 探针执行、ELF 解析、sysfs 读写、Vulkan 实例创建或 SHA/Ed25519 签名验证代码（只展示底层返回的校验结果）。
- 不渲染游戏画面，不处理游戏触控/鼠标映射；游戏输入与高帧率画面完全在原生 `:game` 进程（ADR-0002）。
- 不把“GitHub 下载”“签名通过”直接渲染成“安全已认证”——必须展示公钥指纹、信任级别与权限确认态（BANNED 不显示忽略按钮）。
- 游戏强杀后不显示“运行中”僵尸状态；未验证的 ZGC/超分/PanVK 开关必须显示“当前运行时未支持/未验证”而非可点假开关。

## 计划依赖方向
`launcher-ui` → 平台通道 `ControlApi` DTO → `runtime-manager` 应用层。不直接依赖其它 9 个底层模块的内部实现。
设计参考：`docs/architecture/01_REQUIREMENTS_SPECIFICATION.md`（`REQ-UI-*`）、`DEVELOPMENT_RULES.md`、T-18 `docs/ui/DESIGN_TOKENS.md`（待草图确认）。
