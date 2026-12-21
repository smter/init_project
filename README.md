# init_project

给新项目一次性配置好**不依赖已安装技能的探索地图与任务追踪约定**，也可以理解为一套跨会话的记忆系统。

跑一遍，新仓库就自带探索地图（`map.md`）、票与旅程记录（`Journey`）、状态位、标签约定和临时产物收纳处。遇到没想清楚的大任务，用户只给设计规范或质量门槛，就可以让 agent 放手探索到可交付；地图负责记录旅程、授权和跨会话恢复点。

## 它等于这段提示词

以前开一个新项目，你得先跟 AI 说这么一段：

```text
探索地图
这是一个自由探索任务，探索地图负责记录旅程；直到你认为达到质量门槛。
授权：整次探索的取舍与推进都由你决定；持续自主推进，不要中断。
质量门槛：……
完成后归档：达到质量门槛后归档探索记录（含 .scratch/<slug>）；不需要自动归档就删掉这一行。
```

这个脚本把这段约定固化成了仓库里的常驻文档与规则。生成物**不依赖任何已安装技能**，不再要求 `/wayfinder` 或其他斜杠命令。

## 典型用法

### 摸索实现类的一次性任务

源项目就在那里，目标明确但路径不明，需要边做边定：

```text
探索地图
这是一个自由探索任务，探索地图负责追踪旅程；不限制轮数，直到你认为成品质量已经可以交付。
授权：设计和实现取舍由你决定并记录理由与备选；持续自主推进，不要中途停下来等我逐张确认。
source 下是一个基于 artemis 的文字冒险游戏，我希望使用 Android 原生框架（如 Jetpack Compose）将其完整重写实现，做出一个重现其部分剧情片段的 demo。
搜索参考已有的对 artemis 解析的成熟项目。
原作以其基于 artemis 精妙的演出营造的电影感见长，我们重写的 demo 需要在这部分做到观感一致。
质量门槛：demo 能运行；开场片段的文字、镜头与节奏观感接近原作；……
完成后归档：达到质量门槛后归档探索记录（含 `.scratch/<slug>`）；不需要自动归档就删掉这一行。
参考：可用的 Android/Compose 文档与 Material 设计指导；资料或领域技能不可用时就记录缺口，按可得信息继续。
```

### 已有项目的 UI 重设计

功能已经跑通，问题在于设计本身：

```text
探索地图
这是一个自由探索任务，探索地图负责追踪旅程；不限制轮数，直到你认为成品质量已经可以交付。
授权：设计和实现取舍由你决定并记录理由与备选；持续自主推进，不要中途停下来等我逐张确认。
我们已经有一个实现基本功能的 APP 项目，但是其 UI 交互设计比较平庸，用户使用容易迷惑。
参考 Material 3 Expressive 的交互 UI 指导，从需求重新出发，设计你认为最合适的 UI，完成 UI 改造。
质量门槛：核心流程可用、视觉与交互符合所引用的设计指导；……
完成后归档：达到质量门槛后归档探索记录（含 `.scratch/<slug>`）；不需要自动归档就删掉这一行。
```

两段提示词都不写实现步骤：步骤由探索地图逐张决策出来，脚本负责把地图与约定的地基先打好。第一行的「探索地图」或「放手做」「自由探索」等授权信号会让 agent 进入探索地图模式；默认是用户参与模式，用户明确委托后写 `Autonomy: delegated`。

如果环境里有风格/领域类技能（例如 `poteto-mode`），可以在提示词里另行点名；它们只是可选输入，不是这套约定的前提，也不写入生成物的依赖。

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
├── AGENTS.md                     agent 的唯一入口：探索地图触发、三条规则、约定指针
├── .gitignore                    挡掉 tmp/ 与 .scratch/
├── docs/
│   ├── agents/
│   │   ├── issue-tracker.md      票的头部字段、认领、答案、关闭与归档
│   │   ├── map.md                探索地图协议：建图、自主探索、Journey、质量闸门
│   │   ├── triage-labels.md      普通工单的分类标签、状态角色与状态位回退
│   │   └── domain.md             领域文档入口（GLOSSARY.md + docs/adr/）
│   └── adr/
├── .scratch/                     探索地图与票（不入库，归档时提交）
│   └── <slug>/
│       ├── map.md                每个探索一张地图（索引 + Decisions so far + Journey）
│       └── issues/NN-<slug>.md   每张票一个文件
└── tmp/                          临时产物（不入库）
```

`.scratch/` 平时不追踪；只有当一个 slug 内全部票关闭、地图关闭，并且有完成/归档授权后，才连同相关代码提交。

## 触发与三条工作规则

| 约定 | 含义 |
| --- | --- |
| 探索地图与自主探索 | 会跨多个会话且路径未定，或用户把整次探索交给你（如「自由探索」「放手做」「由你决定」「整次交给你」）时，读 `docs/agents/map.md` 建探索地图。默认一次一票、等用户参与；`Autonomy: delegated` 时 agent 可自行解 `decision`/`prototype` 票、持续跨会话推进。 |
| 状态变更即提交 | 改了代码的票（`build` 票、普通工单）状态一变，就把与它相关的代码提交掉，一次变更一次聚焦提交。 |
| 票平时不追踪 | `.scratch/` 被忽略；slug 内全部票关闭、地图关闭且用户明确完成/归档（或 Notes 预记「完成后归档」）后，才用 `git add -f` 归档。 |
| 临时产物进 tmp/ | 草稿、截图、日志、一次性脚本、一次性原型一律放 `tmp/`，它是被忽略的。 |

补充约定：

- **不做技能依赖**：生成物不要求调用任何已安装技能；`triage-labels.md` 等只是本地词汇。用户提示里提到的外部文档/技能是可选参考，读不到就记缺口继续。
- **Journey 是旅程记录**：每解出一张票追加一行里程碑（做了什么/结果/验证），失败尝试和转向也记录；细节在票或产物里。
- **质量闸门**：所有地图票关闭且迷雾为空后，要对照 `Destination` 与质量门槛验证交付物；未达标继续开票，达标才关图。完成判定可以委托给 agent，归档 `.scratch` 仍需明确授权。

## 关于状态位

探索地图头部有状态和可选授权：

```markdown
# <旅程的名字>

Status: open
Autonomy: delegated          # 可选；不写 = 用户参与模式
```

每张地图票头部也有显式状态与类型：

```markdown
# <票标题>

Status: open
Type: decision
Labels: enhancement
Blocked by: 01, 02
```

- `Status`：`open` / `claimed` / `closed`；认领时加 `Claimed by: <人名或会话标识>`，释放认领时删掉它。
- `Type`：`research` / `decision` / `prototype` / `task` / `build`；旧票的 `grilling` 按 `decision` 读。
- `Blocked by`：阻塞这张票的票编号，逗号分隔；所列票全部 `closed` 才算解除阻塞。
- `Decisions so far` 只索引已关闭的决策票；`Journey` 记录每张已解出的票与里程碑；`build` 的执行结果只进 `Journey`。

普通工单没有 `Type:`，用分类标签和状态标签（`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`）。`Labels:` 缺失时按标签和正文回退推断 `Status:`。地图上的票只用可选的分类标签，不套普通工单的状态迁移。旧地图没有 `Status` 时按 `open` 读，没有 `Autonomy` 时按用户参与模式读。

## 八个阶段

| # | 阶段 | 做什么 |
| --- | --- | --- |
| 1 | 预检 | git 与脚本运行环境、目标目录；不再检测任何已安装技能；发现旧版约定只警告 |
| 2 | 确认文件 | 已存在的文件逐个问覆盖还是保留；6 个常驻文件 |
| 3 | `.gitignore` | 挡掉 `tmp/` 与 `.scratch/` |
| 4 | `AGENTS.md` | 探索地图触发 + 三条工作规则 + 约定指针 + 目录速查 |
| 5 | `docs/agents/*.md` | issue-tracker、map、triage-labels、domain |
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

## 从旧版迁移

旧版（wayfinder 版）生成仓库里的 `.scratch/` 数据可以直接继续用，不需要批量迁移；地图五节、票的 `Status` / `Labels` / `Type` / `Blocked by` / `## Answer` / `## Closing note` 保持兼容。

1. 备份并检查旧 `AGENTS.md` 与 `docs/agents/` 里的本地自定义内容。
2. 在同一目标目录重跑新版脚本，按交互选择只覆盖需要更新的文件（`AGENTS.md` 与 `docs/agents/`），或备份后用 `--force` / `-Force`。脚本不会触碰 `.scratch/` 与 `tmp/`。
3. 确认 `docs/agents/map.md` 已生成，四份约定文档与 AGENTS 不再出现 `wayfinder` 或技能调用。旧提示词里的 `/wayfinder` 改为「探索地图」触发，或改为「自由探索/放手做」。
4. 可选：旧地图补 `Status: open`；旧票的 `Type: grilling` 可按 `decision` 继续读；旧票 `Status: claimed` 但没有 `Claimed by` 仍视为已认领。
5. 提交更新后的常驻约定文档。旧 `.scratch/` 仍按原来的完成与归档规则处理。

脚本发现旧版约定时只警告，不会自动删除或改写用户内容。

## 说明

- 脚本是幂等的。重跑不会重复造轮子，已存在的文件默认保留。
- 写入的文件统一 UTF-8 编码；换行随源文件（Windows 版 CRLF、bash 版 LF）。
- 生成内容与手工初始化一致，不使用模板占位符；两版正文内容相同，仅换行符随平台。固化即资产，参数化会让人每次都要重新纠结。
- 生成物不依赖任何已安装技能；`AGENTS.md` 与 `docs/agents/` 是权威，技能与外部资料只是可选加速器。
- 需要 Git；Windows 版还需 PowerShell 5.1 以上，bash 版需 bash 3.2 以上（macOS 自带即可）。没有 `gh` 也能用，只是不会自动建远端仓库。
