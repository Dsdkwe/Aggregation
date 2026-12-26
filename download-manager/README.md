# `download-manager` — 下载、多源校验与增量修复

当前状态：Range 续传、源切换哈希与“待修复 vs 阻断”状态机已在 `tests/phase1/download` 以本地故障 HTTP 服务器完成 PoC；正式网络库与 FCLCore 集成待第二阶段。

## 职责
- **Range 与多线程续传**：启动分段前发 1 字节 `Range: bytes=0-0` 探测；服务端回 200 不支持 Range 时回退单流不卡死。分段请求严格校验 `206 Partial Content`、`Content-Range` 起始偏移等于请求偏移、总大小一致；ETag/Last-Modified 或总长变化时废弃旧 `.part` 重下，防新旧字节拼接。
- **动态并发与断网恢复**：根据吞吐变化、失败率与 RTT 在 1–16 连接间动态调整；指数退避断流恢复；`.part` + 原子写元数据 + 完成区间位图持久化，网络切换不丢已落盘分块；下载前检查磁盘空间。
- **多源与 GitHub 镜像路由**：官方源（Mojang piston-meta/piston-data、libraries、resources）+ 社区镜像 + 可配置 GitHub 加速镜像模板；源优先级、测速、故障切换与冷却。
- **双轨哈希**：上游官方元数据哈希（Mojang 常为 SHA-1，支持 SHA-256）首下校验 + 本地 `integrity-lock.json` SHA-256 锁定。镜像传输字节只有哈希通过才接受；绝不采用镜像自报未签名哈希当唯一依据。
- **ZIP/整合包安全与增量修复**：防 `../`、绝对路径和符号链接逃逸，仅重下缺失/损坏文件。
- **关键 vs 非关键文件终态审计**：关键缺失/损坏 → `BLOCKED`（严禁显示安装成功或允许正常启动）；非关键缺失可收尾但持久标记 **`PENDING_REPAIR`**，安装结果状态为 `READY_WITH_PENDING_REPAIRS`，UI 显示待修复角标并提供一键修复。

## 边界
- 与 `runtime-manager` 的实例目录锁协作，不在游戏运行中覆盖正在被读取的关键 jar；不依赖 UI 模块。
- 详细设计：`docs/architecture/03_TECHNICAL_ARCHITECTURE_DRAFT.md` §3.7、`REQ-DL-01..06`、PoC `tests/phase1/download/`。
