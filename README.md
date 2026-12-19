# init_project

给新项目一次性配置好**基于 wayfinder 的任务追踪系统**，也可以理解为一套跨会话的记忆系统。

跑一遍，新仓库就自带工单地图、决策留痕、状态位和临时产物的收纳处。之后每一轮工作都从地图上接着走，而不是从零开始重新解释一遍需求。

## 它等于这段提示词

以前开一个新项目，你得先跟 AI 说这么一段：

```text
/setup-matt-pocock-skills
使用本地工单
使用 AGENTS.md
使用 triage 提供的标签和 github 类工单自带的各种标签，以防没有清晰的状态位表明工单的开启还是关闭
建立一个 tmp/ 文件夹，并 gitignore 它
在 AGENTS.md 中除了技能要求的部分外，还需要有下列意思的表述：
- 每当工单状态变更，都需要提交**相关的代码部分**
- 每当处理一个会持续多轮的任务，使用 wayfinder 作为流程追踪工具，将该任务作为一个 slug 建立工单地图并跟踪
- 工单平时不被追踪，仅当一个工单 slug 内全部完成时，提交 slug 中的内容
- 临时产物不要乱放，放到 tmp/ 当中
```

这个脚本把那一段固化成了代码。不用再口述，也不会漏掉其中某一条。

## 典型用法

### 摸索实现类的一次性任务

源项目就在那里，目标明确但路径不明，需要边做边定：

```text
/wayfinder
这是一个自由探索任务，wayfinder 负责追踪旅程，但不限制轮数，可以无限拓展直到完成目标。
source 下是一个基于 artemis 的文字冒险游戏，我希望使用 /android-cli 相关文档所推荐的 Android 原生框架（如 Jetpack Compose）将其进行完整重写实现，做出一个重现其部分剧情片段的 demo。
搜索参考已有的对 artemis 解析的成熟项目。
原作以其基于 artemis 精妙的演出营造的电影感见长，我们重写的 demo 需要在这部分做到观感一致。
接下来直到达成目标，直到你认为成品质量已经可以交付，不断推进，不要中断。
执行时遵循 /poteto-mode 要求。
```

### 已有项目的 UI 重设计

功能已经跑通，问题在于设计本身：

```text
/wayfinder
这是一个自由探索任务，wayfinder 负责追踪旅程，但不限制轮数，可以无限拓展直到完成目标。
我们已经有一个实现基本功能的 APP 项目，但是其 UI 交互设计比较平庸，用户使用容易迷惑。
基于 /material3expressive 中关于交互 UI 的指导，从需求重新出发，设计你认为最合适的 UI，完成 UI 改造。
接下来直到达成目标，直到你认为成品质量已经可以交付，不断推进，不要中断。
执行时遵循 /poteto-mode 要求。
```

两段提示词都不写实现步骤。步骤由 wayfinder 在地图上逐条决策出来，脚本负责把地图的地基先打好。

## 快速开始

仓库提供两个入口，行为一致：Windows 用 PowerShell，Linux / macOS 用 bash。

### Windows（PowerShell 5.1+）

```powershell
./scripts/init-agents-repo.ps1 -Path D:/project/newrepo
```

交互式运行会逐阶段确认。无人值守：

```powershell
./scripts/init-agents-repo.ps1 -Path D:/project/newrepo -Force -NoConfirm
```

若本机执行策略拦住了脚本：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/init-agents-repo.ps1 -Path D:/project/newrepo
```

### Linux / macOS（bash 3.2+）

```bash
./scripts/init-agents-repo.sh -p ../newrepo
```

交互式运行会逐阶段确认。无人值守：

```bash
./scripts/init-agents-repo.sh -p ../newrepo --force --no-confirm
```

bash 版不依赖 PowerShell，macOS 自带的 bash 3.2 即可运行，写入结果与 Windows 版一致。

## 生成什么

```text
新仓库/
├── AGENTS.md                     agent 的唯一入口
├── .gitignore                    挡掉 tmp/ 与 .scratch/
├── docs/
│   ├── agents/
│   │   ├── issue-tracker.md      本地工单约定 + wayfinder 操作
│   │   ├── triage-labels.md      标签映射 + 开关状态位回退
│   │   └── domain.md             领域文档入口
│   └── adr/
├── .scratch/                     工单地图与子工单（不入库）
└── tmp/                          临时产物（不入库）
```

`.scratch/` 平时不追踪。只有当某个 slug 内全部工单完成，且你明确声明功能开发完成时，才连同相关代码一起提交。

## 写进 AGENTS.md 的四条工作规则

| 规则 | 含义 |
| --- | --- |
| 状态变更即提交 | 工单状态一变，就把与它相关的那部分代码提交掉，一次变更一次聚焦提交 |
| 多轮任务用 wayfinder | 一个 slug 一张地图，每次会话先读 map 再挑工单，先 claim 再动工 |
| 工单平时不追踪 | `.scratch/` 被忽略，slug 全部完成且声明完成后才用 `git add -f` 归档 |
| 临时产物进 tmp/ | 草稿、截图、日志、一次性脚本一律放 `tmp/`，它是被忽略的 |

## 关于状态位

GitHub 类工单自带 open/closed；本地 Markdown 工单没有。所以每个工单头部必须有一个显式的状态位：

```markdown
# <工单标题>

Status: open
Labels: bug, needs-triage
Type: grilling
Blocked by: 01, 02
```

`Status:` 缺失时按标签回退推断：挂 `wontfix`、`invalid`、`duplicate`，或正文已有 `## Answer`、`## Closing note` 的判为关闭，其余判为开启。推断完成后顺手把 `Status:` 行补上，下一个人不用再猜。

标签分两层。分类标签沿用 GitHub 默认的 `bug`、`enhancement`、`documentation`、`question` 等；状态标签用 triage 的五个角色 `needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。

## 八个阶段

| # | 阶段 | 做什么 |
| --- | --- | --- |
| 1 | 预检 | git 与 PowerShell 版本、目标目录、`triage` 和 `wayfinder` 技能是否装了 |
| 2 | 确认文件 | 已存在的文件逐个问覆盖还是保留 |
| 3 | `.gitignore` | 挡掉 `tmp/` 与 `.scratch/` |
| 4 | `AGENTS.md` | 三块技能配置加四条工作规则 |
| 5 | `docs/agents/*.md` | issue-tracker、triage-labels、domain |
| 6 | 目录骨架 | `tmp/`、`docs/adr/`、`.scratch/`，各放一个 `.gitkeep` |
| 7 | git 初始化 | `git init -b main`，并实际验证忽略规则生效 |
| 8 | 首次提交 | 只提交常驻配置，`.scratch/` 与 `tmp/` 留在库外 |

bash 版把第 3–5 阶段合并为「写配置文档」、第 7–8 阶段合并为「git 初始化与首次提交」，共 5 个执行阶段；最终写盘结果与上表一致。

## 参数

两个版本参数对照：

| 作用 | PowerShell | bash |
| --- | --- | --- |
| 目标目录 | `-Path D:/p/newrepo` | `-p ../newrepo` |
| 覆盖已存在的文件 | `-Force` | `--force` |
| 跳过首次 git 提交 | `-SkipCommit` | `--skip-commit` |
| 不询问任何确认 | `-NoConfirm` | `--no-confirm` |
| 跳过开场横幅 | `-NoBanner` | `--no-banner` |
| 显示帮助 | `Get-Help ./scripts/init-agents-repo.ps1` | `--help` |

## 说明

- 脚本是幂等的。重跑不会重复造轮子，已存在的文件默认保留。
- 写入的文件统一 UTF-8 编码；换行随源文件（Windows 版 CRLF、bash 版 LF）。
- 生成内容与手工初始化一致，不使用模板占位符；两版正文内容相同，仅换行符随平台。固化即资产，参数化会让人每次都要重新纠结。
- 需要 Git；Windows 版还需 PowerShell 5.1 以上，bash 版需 bash 3.2 以上（macOS 自带即可）。没有 `gh` 也能用，只是不会自动建远端仓库。
