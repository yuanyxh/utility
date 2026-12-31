# 规则约束

## 程序化约束

| 规则 | 约束 | 质量门 | 最近验证 |
| --- | --- | --- | --- |
| ENG-01 | verify.format | verify:format | 2026-12-25 |
| ENG-02 | verify.lint | verify:lint | 2026-12-25 |
| ENG-03 | verify.typecheck | verify:typecheck | 2026-12-25 |
| ENG-04 | verify.format | verify:format | 2026-12-25 |
| ENG-05 | verify.install | verify:install | 2026-12-25 |
| ENG-08 | verify.test | verify:test | 2026-12-25 |
| AUD-05 | script:scripts/check-deps.py | verify:audit | 2026-12-25 |
| overfitting.md#程序化检查 | script:scripts/run-tests.sh | verify:test | 2026-12-25 |
| privacy.md#提交前检查 | script:scripts/run-tests.sh | verify:test | 2026-12-25 |
| no-personal-path-fallbacks.md | script:scripts/run-tests.sh | verify:test | 2026-12-25 |
| internal-task-registration.md | script:scripts/run-tests.sh | verify:test | 2026-12-25 |
| config-settings-sync.md | script:scripts/run-tests.sh | verify:test | 2026-12-25 |
| documentation.md#DOC-09 | script:scripts/run-tests.sh | verify:test | 2026-12-27 |
| documentation.md#DOC-10 | script:scripts/run-tests.sh | verify:test | 2026-12-27 |

## 纯文本例外

| 规则 | 理由 | 负责人 | 复核日期 | 待办 |
| --- | --- | --- | --- | --- |
| ENG-06 | 仓库无远程 CI，pre-commit 仅对暂存 Swift 文件执行 lint-staged 子集，暂无本地与 CI 一致门 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| ENG-07 | `.gitignore` 已覆盖生成物，暂无提交时自动拦截生成物的检查 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| ENG-09 | 约束登记完整性由种子仓库 `scripts/verify-instantiation.sh` 校验，本仓暂无等价本地门 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| verification-before-completion.md | 流程性规则，要求执行者实跑命令并贴退出码与输出，无自动化信号可替代 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| code-language.md | 注释、日志与测试命名语言约定，暂无静态检查规则 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| completion-report.md | 汇报口径约定，依赖人工审查输出质量，暂无自动化检查 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| retrieval-no-fitted-thresholds.md | 适用范围在 agent-gateway 仓的检索与排序调参，本仓无对应代码与评测门 | 项目维护者 | 2027-03-31 | todo-20261225-001 |
| interoperability.md (INT-01..INT-05) | 跨仓协议能力矩阵与例外决策在宿主侧无对应自动门，由 build/review 规则读取与用户决策登记约束 | 项目维护者 | 2027-03-31 | todo-20261231-001 |

## 规则

- 每条已确立的规则或约定都必须出现在两张表之一，不得只停留在文本描述中。
- `规则` 使用稳定的规则编号或 `<规则文件>#<规则标题>`。
- `约束` 取 `verify.<key>`（画像命令）、`script:<path>`（可执行检查）、`hook:<path>`（钩子文件）或 `ci:<path>`（流水线文件）。
- `质量门` 取 `verify:<key>`、`hook:<path>` 或 `ci:<path>`，且必须实际运行所登记的约束。
- `最近验证` 记录该约束最近一次运行并按预期失败的日期。
- 纯文本例外记录为什么没有可执行约束、负责人、未来的 `复核日期`，以及 `.agent/backlog.md` 中跟踪转为程序化约束的未关闭待办。
- 新增约束后把规则从例外表移到约束表；`复核日期` 过期时重新转换或写入新的带日期记录。
