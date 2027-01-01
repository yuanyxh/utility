# 跨仓契约

Utility 宿主与 Python 能力层 `agent-gateway` 之间通过 JSON 契约协作。契约由 `agent-gateway` 定义并导出，本仓保存副本、生成 Swift 常量并校验自身消费者，不反向修改契约。

## 契约清单

`Sources/Gateway/` 下固定 19 个契约文件，与 `manifest.json` 一一对应：

| 契约 | 文件 | 宿主用途 |
| --- | --- | --- |
| `env` | `env.json` | 启动 Python 子进程时使用的环境变量名 |
| `entries` | `entries.json` | 按模块名启动的进程入口（worker、edge、代理、摘要、图索引、快照） |
| `graph` | `graph.json` | 项目图协议、语言支持与状态常量 |
| `data` | `data.json` | 持久化数据文件清单与 schema 迁移表 |
| `prompts` | `prompts.json` | 提示词清单、语言、分组与指纹 |
| `conventions` | `conventions.json` | 协议版本、错误码与跨仓常量 |
| `config` | `config.json` | 配置键、可写范围、环境变量映射与默认值 |
| `api` | `api.json` | REST、Mesh 与代理路由、方法、错误码与健康端点 |
| `tools` | `tools.json` | MCP 工具名、输入 schema 与错误码 |
| `graph-protocol` | `graph-protocol.json` | 图查询与索引协议、状态目录与路径解析规则 |
| `runtime` | `runtime.json` | 运行态状态文件字段与服务端口规范 |
| `memory` | `memory.json` | 记忆 schema 版本、快照校验字段与记忆常量 |
| `proxy` | `proxy.json` | 模型代理路由、协议转换、用量与配置字段 |
| `quality` | `quality.json` | 内容质量评分输入、输出、形态枚举与日志字段 |
| `summarize` | `summarize.json` | 每日摘要配置、流水线阶段与错误字段 |
| `mesh` | `mesh.json` | Mesh 卡片、消息、路由、错误码与状态映射 |
| `observability` | `observability.json` | 日志渠道、事件字段、隐私约束与 trace 词表 |
| `storage` | `storage.json` | 存储领域类型、按能力端口、预算策略、诊断与观测事件登记 |

每个文件顶层带 `contract_version: 1`；宿主对版本不符或文件缺失直接失败，不做兼容回退。

## 宿主如何使用契约

- `scripts/gen-contracts.py` 包含 8 个生成器，从契约生成 `Sources/Core/` 下的 Swift 常量（配置 schema、工具目录、协议常量、域常量、提示词分组、记忆与运行时契约等）
- 业务代码只引用生成的常量，不手写网关文件名、错误码、路由或服务名
- `contracts/prompts.json` 声明 28 个提示词与 7 个分组，设置页据此展示、校验提示词模板并生成资源副本
- `contracts/data.json` 声明持久化文件与归档范围，`ArchiveScope` 与其双向一致
- `contracts/observability.json` 冻结 8 个日志渠道的事件、字段与隐私约束

生成文件与 `Sources/Gateway/*.json` 副本禁止手改；需要变更时先在 `agent-gateway` 更新并导出，再同步本仓。

## 同步流程

1. 在 `agent-gateway` 修改实现、契约生成源并执行导出与校验
2. 把 `agent-gateway/contracts/` 中的 `*.json` 复制到本仓 `Sources/Gateway/`
3. 运行对应生成器重新生成 Swift 常量
4. 更新受影响的配置、设置界面、i18n 与文档（`docs/zh/configuration.md`、`docs/en/configuration.md`，以及受契约计数约束的其他文档）
5. 运行校验命令与完整测试

## 校验命令

```bash
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json
python3 scripts/check-data-contract.py --contract ../agent-gateway/contracts/data.json
python3 scripts/check-doc-contracts.py
bash scripts/run-tests.sh
```

## 注意事项

- 契约副本必须与 gateway 仓逐字节一致；不一致时修正来源后重新同步，不要手改本仓副本或生成文件
- 新增或修改配置键时，同一次改动内同步默认模板、配置模型、设置界面、i18n 与面向人的配置参考
- 契约变更涉及配置时必须同时运行 `bash scripts/e2e-settings.sh`
- 修改提示词契约后同步 `Sources/Gateway/prompts/` 资源副本并运行 `check-prompts-contract.py`
