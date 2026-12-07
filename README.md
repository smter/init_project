# init_project

把**空文件夹**变成**可开工的 agent 仓库**的初始化脚本。

跑一次，得到：本地 Markdown 工单系统、`triage` 标签映射与开关状态位回退规则、
领域文档入口、`.gitignore` 掉 `tmp/` 与 `.scratch/`、git 初始化与首次提交。

## 用法

```powershell
# 交互式，逐步确认
./scripts/init-agents-repo.ps1 -Path D:/project/newrepo

# 无人值守，覆盖已存在文件
./scripts/init-agents-repo.ps1 -Path D:/project/newrepo -Force -NoConfirm
```

若本机执行策略拦住了脚本：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/init-agents-repo.ps1 -Path D:/project/newrepo
```

## 参数

| 参数 | 说明 |
| --- | --- |
| `-Path` | 目标目录，默认当前目录；不存在会创建 |
| `-Force` | 覆盖已存在的文件，不再逐个询问 |
| `-SkipCommit` | 跳过首次 git 提交 |
| `-NoConfirm` | 不询问任何确认，采用默认答案 |
| `-NoBanner` | 跳过开场横幅 |

## 八个阶段

1. 预检 —— git / PowerShell 版本、目标目录、`triage`、`wayfinder` 技能
2. 确认要写入的文件 —— 已存在的逐个问「覆盖 / 保留」
3. `.gitignore` —— `tmp/`、`.scratch/`
4. `AGENTS.md` —— agent skills 三段 + 四条工作规则
5. `docs/agents/*.md` —— issue-tracker / triage-labels / domain
6. 目录骨架 —— `tmp/`、`docs/adr/`、`.scratch/` 各放 `.gitkeep`
7. git 初始化 —— `git init -b main` 并**验证**忽略规则真的生效
8. 首次提交 —— 只提交常驻配置，`.scratch/` 与 `tmp/` 留在库外

## 生成的四条工作规则

- 工单状态变更，就提交**相关的代码部分**
- 会持续多轮的任务，用 `wayfinder` 以 slug 建工单地图并跟踪
- 工单平时不被追踪，仅当 slug 内全部完成且用户声明功能完成时提交
- 临时产物不要乱放，放到 `tmp/`

## 说明

- 脚本是**幂等**的：重跑不会重复造轮子，已存在的文件默认保留。
- 脚本落盘为 **UTF-8 with BOM**，Windows PowerShell 5.1 与 PowerShell 7 都能正确显示中文。
- 生成的内容与手工初始化逐字一致，不使用模板占位符——固化即资产。
