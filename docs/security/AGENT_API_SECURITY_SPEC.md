# AI Agent 本地 HTTP / WebSocket API 安全规范

状态：仅安全契约与接口规范，未实现服务端（第九阶段主体，安全底座届时按本文测试先行）。关联 `REQ-API-01/02`、风险 R-17。

## 1. 网络绑定与传输边界（默认仅 localhost）

- **只绑定 loopback**：服务端 socket 显式绑定 `InetAddress.getByName("127.0.0.1")`（如需 IPv6 再单独显式绑定 `::1`），**代码中硬编码拒绝 `0.0.0.0`、`::`（通配地址）、`10.*`、`192.168.*` 或主机名解析出的非 loopback 地址**。不允许用户填自定义监听 IP（未来若确需局域网，须单独高危架构评审，不在总纲默认范围内）。
- 端口：默认动态选择空闲 loopback 端口（避免固定端口冲突与扫描猜测），写入私有配置文件 `<files>/agent-api/endpoint.json`（权限 0600）；UI 展示“本地 Agent 接口：运行中/已停止”。
- 默认**关闭**：首次使用由用户在设置页手动开启，并显示安全风险说明。主进程被回收或用户关闭开关时立即关闭 `ServerSocket` 与所有活动 WebSocket 会话（`close` + 客户端断开事件推送）。
- TLS：loopback 上默认可用 HTTP，但 Token 必须有 Bearer 认证；若未来允许非 loopback 必须强制 TLS+双向认证（当前阶段明确不支持非 loopback）。响应头设置 `Cache-Control: no-store`，防代理/调试器缓存实例数据。

## 2. 随机 Token 与每个 Agent 独立授权

- 首次启用用 `SecureRandom` 生成 **≥32 字节（256 bit）** 随机 Token；每个 Agent 一份独立凭证：
  ```json
  {
    "agentId": "uuid-per-agent",
    "displayName": "User-created label",
    "tokenSha256": "<Token 明文的 SHA-256（服务端只存哈希，不落明文 Token）>",
    "scopes": ["status:read", "instances:read"],
    "createdAt": 0,
    "expiresAt": 0,
    "enabled": true
  }
  ```
  - Token 明文只在创建/轮换时通过原生 UI 展示一次（可复制或扫码），绝不写普通日志、崩溃报告或 URL query（防浏览器历史与访问日志泄露）。客户端必须用请求头 `Authorization: Bearer <token>`。
  - 服务端用常量时间比较（`MessageDigest.isEqual`）比对哈希，防时序侧信道。
- **每 Agent 独立 scope 与撤销**：
  - 撤销 Agent A 只把 A 的 `enabled=false` 或删除 A 的记录，并使 A 的所有长连接立即关闭，**不影响 Agent B**；
  - Token 支持设置过期时间（默认建议 7 天，用户可改）与手动轮换；连续 10 次认证失败对该来源/凭证临时限速（如指数退避 1s→60s），防止暴力枚举。
- 请求限流：普通读取每 Agent ≤30 req/s；危险写请求无论频率都走确认流程，队列中同一 Agent 最多 3 个待确认请求，防弹窗轰炸（denial of interaction）。

## 3. 端点、Scope 与危险确认矩阵

统一响应包络：`{"requestId": "<uuid>", "ok": true/false, "data": ..., "error": {"code": "...", "message": "..."}}`。未认证返回 `401`，scope 不足返回 `403`，路径越界/参数非法返回 `400`，资源不存在返回 `404`，待确认超时/拒绝返回 `409`（或 `202` 表示已提交确认等待，客户端轮询票据状态——推荐 `202` + 查询票据结果接口，避免 HTTP 长连接挂 60s 超时）。

| 方法 / 路径 | 所需 Scope | 默认危险确认 | 参数安全规则 |
| --- | --- | --- | --- |
| `GET /api/status` | `status:read` | 否 | 无路径参数；只返回服务状态、当前活跃会话摘要、API 安全状态 |
| `GET /api/instances` | `instances:read` | 否 | 只返回实例 `id`、名称、MC 版本、Loader、安装状态（含 `PENDING_REPAIR` 数）与图标资源 ID；**不返回内部绝对文件路径** |
| `GET /api/performance` | `performance:read` | 否 | 可选参数 `instanceId`（注册 ID）；返回最近 10s 汇总指标 |
| `POST /api/instances/launch` | `launch:write` | **是（每次或 5 分钟同实例票据）** | 请求体只含 `instanceId`（必须在已注册实例集合内）与可选 `mode`（`A`/`B`）；禁止传 `javaArgs` 任意字符串或 `workingDir` |
| `POST /api/drivers/select` | `drivers:write` | **是** | 只含 `instanceId` 与已入库 `driverId`（或特殊值 `"system"`）；禁止直接传任意 `.so` 路径 |
| `POST /api/plugins/install` | `plugins:install` | **是 + 插件完整签名链校验** | 只含市场索引内 `pluginId` + `version`（或受信索引的固定 ID）；禁止传任意本地 APK 路径或任意外链 URL 直接下载执行 |
| `POST /api/downloads/repair` | `downloads:repair` | 单实例常规修复**可配置免确认**（默认免确认限频）；大批量/强制重下全部文件需确认 | 只含 `instanceId` 与 `scope: "PENDING_ONLY"`（默认只修 `PENDING_REPAIR` 项）或 `"ALL"`（后者触发危险确认） |
| `GET /ws`（或 `/api/events/ws`） | 握手时 `Authorization` 认证 + 至少任一 `*:read` scope | 握手不弹确认，但只推送已授权 scope 对应事件（无 `performance:read` 则不给性能事件） | WebSocket Origin 头若存在非本机来源记录审计；防止普通浏览器网页跨站滥用（见下） |
| `POST /api/admin/revoke`（管理面） | 仅原生 UI 内部接口 | 不走外部 Token | **外部 HTTP 不开放**；外部 Agent 永远不能用 API 修改其他 Agent 权限或把自己加入白名单 |

> **防浏览器 CSRF / DNS Rebinding**：恶意网页可能向 `http://127.0.0.1:<port>` 发请求。因为必须带自定义头 `Authorization: Bearer` 且服务端**不设置 `Access-Control-Allow-Origin: *`**、**不支持 Cookie 认证**、对非简单请求（带 `Authorization` 头会触发 preflight `OPTIONS`）拒绝跨源 CORS preflight（返回 403 且无 CORS 允许头），浏览器网页脚本无法读取 Token 也无法成功发出带认证的跨域请求。同时校验 `Host` 头只接受 `127.0.0.1:<port>` 或 `localhost:<port>` 或 `[::1]:<port>`（拒绝攻击者域名解析到 127.0.0.1 的 DNS Rebinding Host 头）。

## 4. 危险操作用户确认（防 Prompt Injection 的核心）

Agent 可能被恶意网页、README 或工具返回文本注入指令，诱导它调用 `drivers/select` 或 `plugins/install`。因此确认弹窗的展示内容**必须由服务端根据已校验参数自己生成**，绝不直接把 Agent 提交的 `reason`/`description` 文本当作确认依据。

流程：
1. 请求到达，通过 Token、scope、参数 schema 与资源 ID 校验（若资源不存在立即返回 `404`，不弹窗骚扰用户）。
2. 创建 `ConfirmationTicket`（UUID 随机 128-bit，绑定 `agentId` + HTTP 请求体 SHA-256 + 参数摘要 + 过期时间默认 60s，状态 `PENDING`）。
3. 原生 UI（或游戏内原生悬浮确认框，模式 A 无 UI 时发送前台高优先级通知+点击打开确认页）弹出固定模板：
   - 示例驱动切换：“Agent「<用户为该 Agent 起的名字>」请求把实例「<服务端查出的实例名，MC x.x>」的驱动从「系统驱动」切换为「Turnip 24.x（SHA-256 前 12 位 abcd…）」。风险：自定义驱动可能导致游戏黑屏或崩溃；失败将自动回滚。”
   - 示例插件安装：“安装插件「<Manifest displayName>」v1.2.0，作者 <author>，公钥指纹 <SHA-256 前 16 位>，权限：加载原生库（高危）、修改实例配置（高危）。”
   - 界面上把 Agent 提交的 `note` 放在次要折叠区并标注“以下为 Agent 自述，仅供参考，不作为安全承诺”。
4. 用户点击“允许一次”后生成一次性 `confirmationTicket`（内部保存票据已消费标记，UI 回调给确认 broker 时附带请求体 SHA-256；执行前再核对**当前待执行请求参数哈希 == 用户确认时的参数哈希**，防止 Agent 中途换参数）。票据默认单次有效（TTL 60s，用后立即作废）。用户点“拒绝”或超时返回拒绝状态。
5. “信任此操作类型 10 分钟”可选开关：默认不提供或仅对 `launch` 提供（驱动/插件安装类高危默认每次都确认）。

## 5. 文件系统隔离与审计

- **零任意路径 API**：公开路由表中没有 `/api/files`、没有 `path`/`zipPath`/`soPath` 参数。所有对象通过注册 ID（`instanceId`、`driverId`、`pluginId`）解析；服务端内部解析到路径后统一做 `canonicalPath.startsWith(allowedRootCanonical + File.separator)` 校验（并防符号链接指向外部），校验失败记安全审计事件并返回 `403`。
- 输出脱敏：实例配置/性能数据不返回微软 access token、refresh token、Agent 自己的 Token 或其他 Agent 列表详情。
- 审计日志：每条请求写滚动环形日志（如最近 10,000 条或 7 天，存应用私有目录）：`timestamp, agentId, remotePort, method, path, scopesRequired, resultCode, confirmationTicketId, durationMs`。日志记录 Token 哈希前 8 位用于排障或干脆只记 `agentId`，**绝不记明文 Token 和完整请求敏感体**。
- 一键断开：UI 提供“立即停止所有 Agent 连接并关闭端口”按钮（同步关闭 listener、取消所有 pending confirmation、关闭 WebSocket），状态页实时显示连接中的 Agent 数量与最近调用记录。
