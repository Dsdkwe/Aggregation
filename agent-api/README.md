# `agent-api` — 本地 HTTP / WebSocket Agent 接口

当前状态：仅安全与接口契约，**未实现服务端代码**（计划第九阶段；安全红线届时按本文先行写测试）。

## 职责
- 提供本地 HTTP REST 与事件 WebSocket：
  - `GET /api/status`（`status:read`）
  - `GET /api/instances`（`instances:read`）
  - `GET /api/performance`（`performance:read`）
  - `POST /api/instances/launch`（`launch:write` + 危险确认）
  - `POST /api/drivers/select`（`drivers:write` + 危险确认）
  - `POST /api/plugins/install`（`plugins:install` + 危险确认 + 插件签名强校验）
  - `POST /api/downloads/repair`（`downloads:repair`，普通待修复修复可配置免确认，强制全量重下需确认）
- **默认且强制仅绑 loopback**（`127.0.0.1`/`::1`），硬拒绝 `0.0.0.0`/通配/局域网地址；默认关闭，由用户手动启用，端口动态分配并写入私有 0600 端点文件。拒绝恶意 CORS 跨域 preflight 与非本机 Host 头（防网页 CSRF 与 DNS Rebinding）。
- **随机 Token 与独立授权**：`SecureRandom` ≥256-bit Token（仅创建时展示一次明文，服务端存哈希常量时间比对）；每个 Agent 独立 `agentId`、scope 列表、过期时间与单独撤销/一键断开全部；限速防暴力枚举与确认弹窗轰炸。
- **危险确认防 Prompt Injection**：确认弹窗文本由服务端用固定模板和校验后的参数生成，不信任 Agent 自报说明；确认票据一次性、限时（如 60s）并绑定请求参数哈希，执行前复核哈希未变。
- 审计日志（不记明文 Token）与参数脱敏；调用应用层 UseCase 接口完成实际操作。

## 硬红线
- **永不提供任意文件系统路径接口**（无 `path` 参数、无文件读取路由）；只接受注册 `instanceId`/`driverId`/`pluginId`，内部解析后仍做 canonical path 包含校验。
- 外部 API 不能修改其他 Agent 权限或撤销/授权管理（管理操作只限原生 UI）。
- 详细设计：[`docs/security/AGENT_API_SECURITY_SPEC.md`](../docs/security/AGENT_API_SECURITY_SPEC.md)、`REQ-API-01/02`。
