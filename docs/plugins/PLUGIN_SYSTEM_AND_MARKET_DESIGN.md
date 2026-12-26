# 插件系统与 GitHub 市场设计

状态：Manifest 校验、SHA-256、Ed25519 真签验、权限门控与信任/回滚核心模型已在 `tests/phase1/plugin` 实现并通过 PoC；GitHub 市场客户端与 Android APK 插件加载未实现。关联 `REQ-PLG-01..06`、ADR-0010、风险 R-16。

## 1. 插件类型与市场拓扑

支持 7 类插件：
`DRIVER`（驱动）、`RENDERER`（渲染）、`UPSCALE`（超分）、`FRAMEGEN`（帧生成）、`LWJGL_PATCH`（LWJGL 兼容补丁）、`MOD_COMPAT`（模组兼容扩展）、`OVERLAY_OR_OTHER`（Bongo Cat、鼠标指针、悬浮面板等其它扩展）。

市场形态：一个独立的 GitHub 仓库托管：
- `index.json`（索引 schemaVersion、单调递增 `sequence`、签发时间、插件条目列表与每个版本 Manifest 的 SHA-256）+ `index.json.sig`（市场索引 Ed25519 签名）；
- 插件包通过该仓库或各插件仓库的 GitHub Releases 分发（URL 记录在索引中，但**下载 URL 与 GitHub 域名不构成信任**）。

## 2. Manifest 契约（总纲 11 项 + 基础标识字段）

`manifest.json`（UTF-8，JSON Schema 严格校验，未知危险字段告警）：

```json
{
  "schemaVersion": 1,
  "id": "dev.example.bongo-cat",
  "type": "OVERLAY_OR_OTHER",
  "displayName": "Bongo Cat Overlay",
  "version": "1.2.0",
  "author": { "name": "Example Author", "url": "https://github.com/example" },
  "license": "MIT",
  "minecraftVersions": ["1.20.1", ">=1.21 <1.22"],
  "loaders": ["fabric", "forge"],
  "dependencies": {
    "launcher": ">=0.2.0",
    "androidApi": ">=26",
    "plugins": []
  },
  "gpuCompatibility": {
    "gpuFamilies": ["any"],
    "drivers": ["any"],
    "blockedDrivers": ["experimental-panvk-unknown"]
  },
  "abi": ["arm64-v8a"],
  "sha256": "<64-hex-char 插件载荷包 payload.zip 的 SHA-256>",
  "signature": {
    "algorithm": "Ed25519",
    "publicKeySha256": "<发布者 Ed25519 公钥的 SHA-256 指纹>",
    "detachedSignatureBase64": "<对 canonical manifest 字段（不含 signature）或 payload.zip 的签名>"
  },
  "permissions": ["overlay:render_in_game", "read:input_events"],
  "entry": { "kind": "script_sandbox|apk|native_library|declarative", "path": "..." }
}
```

### 签名的确切字节范围（防字段篡改）
为避免“只签了 payload 没签 Manifest，攻击者把权限列表改大或把版本/兼容范围改宽”的漏洞，签名对象采用**规范化（canonical）签名文档**的 UTF-8 字节：
- 规则：固定键顺序（按字典序）、UTF-8 无多余空白、字符串原样（不做 Unicode 归一化差异）、整数不带前导零；内容 = `manifest` 中除 `signature.detachedSignatureBase64` 之外的全部字段（保留 `signature.algorithm` 与 `signature.publicKeySha256` 及 `sha256` 字段），再加上 `"\nPAYLOAD_SHA256=" + sha256`。
- 验证步骤：① 校验 Manifest schema 与 SemVer；② 用发布者公钥验 Ed25519 签名；③ 下载/读取 `payload.zip` 计算 SHA-256 并与 Manifest `sha256` 比对；④ 任一不符立即拒绝。PoC 使用 Python 标准库 `json.dumps(..., sort_keys=True, separators=(',', ':'), ensure_ascii=False)` 并调用本机 OpenSSL 3 `pkeyutl -sign/-verify -rawin` 完成真实 Ed25519 签名与验签。

## 3. 信任模型：GitHub 来源 ≠ 自动可信

参考 ZL `VerifiedPluginLoad`（VPL）的安全思想（封禁优先、信任列表版本防回滚、加载前复查、fail-closed），结合 ZIP 型资源/原生扩展做两层信任：

1. **发布者公钥信任锚**：
   - `TRUSTED_BUILTIN`：随启动器发行版内置的审核公钥指纹集；
   - `TRUSTED_USER`：用户手动确认过指纹与权限的公钥（持久记录公钥指纹、作者名、授权时间）；
   - `BANNED`：被签名信任列表封禁的公钥指纹或插件 ID。**`BANNED` 优先级高于一切用户确认**，界面不提供“忽略风险继续安装”按钮（被泄露/恶意密钥即使以前加白也立即失效）。
   - 信任列表 `trust-list.json` 自身带维护者签名与单调递增 `sequence`；本地记录 `lastSeenSequence`，拒绝低于已见版本的列表（防回滚到含未封禁旧密钥的信任表）。
2. **未知公钥首次安装**：
   - 即使签名和密码学哈希全部通过，只要 `publicKeySha256` 不在信任集内，状态为 `NEEDS_TRUST_CONFIRMATION`；
   - 弹窗展示公钥 SHA-256 指纹（分组十六进制便于人工核对）、作者、SPDX 许可证、精确权限清单与风险等级、GitHub 仓库链接与 Release tag。用户必须显式勾选“我已核对作者指纹”并确认，才把公钥加入 `TRUSTED_USER`。仅核对 GitHub star 数不算可信证明。
3. **APK 型原生插件（后续阶段）**：
   - 评估引入 VPL（LGPL-3.0）或借鉴其证书链 + 签名信任列表机制校验 APK 签名证书与插件证书绑定，防“同包名伪造升级”。自有 ZIP 型插件则用上面的 Ed25519 模型。

## 4. 权限分级与执行门禁

| 权限 | 等级 | 含义与边界 | 授予规则 |
| --- | --- | --- | --- |
| `read:basic_status` / `read:telemetry` | LOW | 读取实例状态、FPS/温度快照 | 首次安装展示摘要后随包授权 |
| `read:input_events` | MEDIUM | 非阻塞观察按键动作/鼠标点击（不读取文本字符内容） | 明确提示并默认勾选可取消 |
| `net:download` | MEDIUM | 访问声明范围内的网络资源（模型/皮肤） | 明示域名范围 |
| `overlay:render_in_game` | LOW | 在游戏 `:game` 窗口内绘制覆盖层 | 随包授权 |
| `overlay:modify_pointer` | MEDIUM | 修改系统 `PointerIcon` 或游戏内指针 | 明示作用层级 |
| `instance:write_config` | HIGH | 修改实例 JVM/图形配置（不直接给任意路径写权限） | **必须用户显式勾选确认**；Agent API 调用还需二次确认 |
| `native:load_library` | HIGH | 加载插件自带 `.so` / 替换 LWJGL 或 Mod native 搜索路径 | 必须用户显式确认；加载前立即重算哈希 + 复检签名（防 TOCTOU） |
| `jvm:javaagent_inject` | HIGH | 以 Java agent / Mixin 配置注入游戏 JVM | 必须用户显式确认；每次实例启动可见提示 |
| `system:modify_perf` | HIGH | 请求 `system-access` 调频事务（仍受七步门禁与温控红线约束） | 必须用户显式确认；永不授予温控修改能力 |

权限扩大规则：插件更新时若新版权限集合是旧版的超集，沿用已授权项；新增 HIGH（或 MEDIUM）权限必须重新进入确认流程，未确认前只能保留旧版本运行，不能自动提权。

## 5. 安装、更新、依赖解析与回滚

### 目录布局与原子切换（禁止半更新状态）
```text
<files>/plugins/<pluginId>/
├── versions/
│   ├── <versionA-shaPrefix>/   # 不可变版本目录（含 manifest、payload 解包文件、.verified 标记）
│   └── <versionB-shaPrefix>/
├── current -> versions/...     # 原子 symlink 或原子写指针文件 active.json（Android 跨目录 symlink 需注意 SELinux，默认用 active.json 原子 rename）
├── previous.json               # 上一个已知良好版本
└── plugin-state.json           # 权限授予记录、崩溃计数、禁用原因、BANNED 状态
```

安装流程：
1. 下载到私有 `staging/<uuid>/`（不在下载目录直接加载 `.so`）；校验 ZIP 路径安全、Manifest schema、Ed25519 签名、`payload.zip` 或包内文件哈希、ABI 与设备页大小兼容、GPU/驱动约束。
2. 校验信任锚点与权限确认票据；依赖解析检查：插件依赖的版本区间有非空交集、无循环依赖（DFS 检测环，发现 A→B→A 报可读错误）、前置插件已安装（或同批安装顺序拓扑排序）、不与其他已启用插件冲突（如两个 `javaagent_inject` 声明修改同一目标）。
3. 移动到 `versions/<key>/` 并写 `.verified`（含 manifestSha256、payloadSha256、verifiedAt）；原子更新 `active.json` 指向新版本，旧版本保留在 `previous` 供回滚。卸载只清理该插件私有目录，**绝不触碰实例 `saves/` 用户存档**。

### 故障回滚与防 TOCTOU
- **加载前复检（每次加载 native / javaagent 前执行，非仅安装时）**：读取 `active.json` → 核对目标版本目录文件未变动（`.so`/入口 jar 实时重算 SHA-256 与 `.verified` 中锁定的哈希比对）→ 查 `BANNED` 列表（包含运行时收到新签名封禁列表后拒绝加载）→ 核对信任快照 `trustEpoch` 未失效。任一失败拒绝加载并隔离该插件。
- **运行期熔断**：宿主捕获插件抛出未捕获异常、native 崩溃关联标记（插件加载会话期间 `:game` 异常退出）或初始化超时 → 计数器累加；单次启动内崩溃达阈值（默认 2 次，防把普通驱动问题算给插件时结合隔离测试）→ 自动把 `active.json` 切回 `previous` 版本并在 UI 弹出“插件 X 已回滚到版本 Y”。若上一版本也不可用则禁用插件（`DISABLED_FAULT`），不删除用户配置以便手动恢复。
- 模组本体不盗链：Create/Valkyrien Skies 等开源 Mod 只提供官方来源引导与兼容标签；Axiom 等限制性许可模组只读取用户本地已安装 jar 做兼容识别，不提供重打包下载。
