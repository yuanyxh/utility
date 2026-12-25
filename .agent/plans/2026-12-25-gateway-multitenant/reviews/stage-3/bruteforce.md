# 阶段 3 暴力测试

## 用例

文件：`agent-gateway/tests/bruteforce/test_stage3_project_llm.py`（6 个用例）。

- 路径 fuzz：随机组合 `sub`、`a.py`、`escape`、`deep`、`..` 等 120 次，验证只有登记根目录内真实路径可通过；空串、NUL、相对路径、`..` 逃逸、符号链接文件与嵌套符号链接均 `project_path_denied`。
- 注册表 fuzz 与并发：24 个项目 + 8 线程并发注册 24 个，最终 48 个 project_id 全部保留；损坏 JSON（字符串、数字、`projects` 非列表）移入废纸篓并抛 `ProjectPathDenied`；子项含 `None`/数字/空 id/相对 root 被跳过。
- 租户隔离与配置列表：另一租户无法按路径或 id 访问；租户配置 `projects` 列表可解析。
- 项目配置与敏感键：带 `apiKey` 的配置被整体拒绝且不泄漏值；非法 `memory.scope` 回退默认；非法 `retrievalMode` 回退 `personal`；合法配置读取 `providerProfile`。
- LLM profile fuzz：`apiKeyEnv` 优先、anthropic endpoint 拼接、未知 profile 回退 legacy、日志与 target 摘要不含 env 密钥和 endpoint。
- proxy profile：profile 匹配优先于 model 与默认 provider；未登记项目根不生效，登记后读取项目 `llm.providerProfile`。

## 发现并修复

首轮并发注册用例暴露 `register_project` 在共享锁读取与独占锁写回之间分离，导致并发注册可能丢条目；已重构为在同一独占锁内读取、去重、追加并原子写入，8 线程并发注册 48 条全部保留。

## 实跑记录

```bash
cd <repo-root>/agent-gateway
PYTHONPATH=src .venv/bin/python -m unittest tests.bruteforce.test_stage3_project_llm -v
```

结果：

```text
Ran 6 tests in 0.115s
OK
```

VM 内同用例包含于 22 个阶段 3 测试，结果 `Ran 22 tests in 2.001s OK`。
