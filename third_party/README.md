# `third_party` 合规目录

本目录用于存放：
- `licenses/`：每个引入第三方组件的**原始 LICENSE 全文**（文件名约定 `LICENSE-<component>-<spdx>.txt`）；
- `THIRD_PARTY_MANIFEST.json`：机器可读组件登记表（在 T-19 源码与二进制闭环、正式引入二进制前填充并接入 CI）。

当前为第一阶段：仓库尚未引入或分发第三方二进制库，`tests/phase1` 中的真实 Turnip 样本通过环境变量或绝对路径指向外部只读研究样本，**不复制进本仓库**。完整策略、初始登记表与 NOTICE 模板见 [`../docs/security/THIRD_PARTY_LICENSE_POLICY.md`](../docs/security/THIRD_PARTY_LICENSE_POLICY.md)。

## `licenses/` 当前内容说明
`licenses/README.md` 占位说明用途；在本阶段不分发第三方代码/二进制，故不预填伪造的组件许可证全文。T-19 每确认一项引入组件即加入原始 LICENSE 文件。
