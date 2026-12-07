#Requires -Version 5.1
<#
.SYNOPSIS
    空文件夹 -> 可开工 agent 仓库 的初始化向导。

.DESCRIPTION
    把一个空目录变成带完整 agent 约定的仓库：本地 Markdown 工单系统、
    triage 标签映射与开关状态位回退、领域文档入口、.gitignore 掉
    tmp/ 与 .scratch/、git 初始化与首次提交。

    交互式运行逐阶段确认；加 -NoConfirm 可无人值守。

.PARAMETER Path
    目标目录，默认当前目录。不存在会自动创建。

.PARAMETER Force
    覆盖已存在的文件，不再逐个询问。

.PARAMETER SkipCommit
    跳过首次 git 提交。

.PARAMETER NoConfirm
    不询问任何确认，采用默认答案（保留已有文件、执行提交）。

.PARAMETER NoBanner
    跳过开场横幅。

.EXAMPLE
    ./init-agents-repo.ps1 -Path D:/project/newrepo

.EXAMPLE
    ./init-agents-repo.ps1 -Path . -Force -NoConfirm
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Path = ".",
    [switch]$Force,
    [switch]$SkipCommit,
    [switch]$NoConfirm,
    [switch]$NoBanner
)
#region 库区（请勿手改）
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:TotalStages = 8
$script:StageIndex = 0
$script:NonInteractive = [bool]$NoConfirm
$script:Written = New-Object System.Collections.Generic.List[string]
$script:Skipped = New-Object System.Collections.Generic.List[string]
$script:Decision = @{}
$script:Root = $null

function Clear-Wizard {
    if ([Console]::IsOutputRedirected) { return }
    try { Clear-Host } catch { }
}

function Show-Banner {
    param([string]$Title)
    Clear-Wizard
    Write-Host ""
    Write-Host ("  " + $Title) -ForegroundColor Cyan
    Write-Host ("  " + $script:TotalStages + " 个阶段") -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  你只需确认；脚本负责写文件、建目录、初始化 git。" -ForegroundColor DarkGray
    Write-Host "  随时 Ctrl-C 中断，重跑会记住已经生成的内容。" -ForegroundColor DarkGray
    Pause-Wizard "准备好了吗？"
}

function Write-Stage {
    param([string]$Name)
    Clear-Wizard
    $script:StageIndex = $script:StageIndex + 1
    Write-Host ""
    Write-Host ("  ### 阶段 " + $script:StageIndex + "/" + $script:TotalStages + " · " + $Name) -ForegroundColor Cyan
}

function Write-Say  { param([string]$Text) Write-Host ("  " + $Text) }
function Write-Step { param([string]$Text) Write-Host ("  - " + $Text) -ForegroundColor Cyan }
function Write-Note { param([string]$Text) Write-Host ("  " + $Text) -ForegroundColor DarkGray }
function Write-Warn { param([string]$Text) Write-Host ("  ! " + $Text) -ForegroundColor Yellow }
function Write-Ok   { param([string]$Text) Write-Host ("  + " + $Text) -ForegroundColor Green }

function Pause-Wizard {
    param([string]$Message = "按 Enter 继续")
    if ($script:NonInteractive) { return }
    Write-Host ("  " + $Message + " ") -ForegroundColor DarkGray -NoNewline
    try { [void](Read-Host) } catch { }
}

function Confirm-Action {
    param([string]$Question, [switch]$DefaultYes)
    if ($script:NonInteractive) { return $DefaultYes.IsPresent }
    $hint = "[y/N]"
    if ($DefaultYes) { $hint = "[Y/n]" }
    Write-Host ("  ? " + $Question + " " + $hint + " ") -ForegroundColor Yellow -NoNewline
    $reply = ""
    try { $reply = Read-Host } catch { $reply = "" }
    if ([string]::IsNullOrWhiteSpace($reply)) { return $DefaultYes.IsPresent }
    return ($reply -match '^(y|Y|yes|YES|是)')
}

function Test-CommandAvailable {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Write-TemplateFile {
    param([string]$RelativePath, [string]$Content)
    $full = Join-Path $script:Root $RelativePath
    $dir = Split-Path -Parent $full
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        [void](New-Item -ItemType Directory -Path $dir -Force)
    }
    # 统一补尾换行，保证生成结果与仓库里的正文逐字一致
    $body = $Content
    if (-not $body.EndsWith("`n")) { $body = $body + "`n" }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($full, $body, $encoding)
    $script:Written.Add($RelativePath)
    Write-Ok ("写入 " + $RelativePath)
}

function Resolve-FileDecision {
    param([string]$RelativePath)
    if ($script:Decision.ContainsKey($RelativePath)) { return $script:Decision[$RelativePath] }
    return "write"
}

function Invoke-Git {
    param([string[]]$Arguments, [switch]$Capture)
    $full = @("-C", $script:Root) + $Arguments
    if ($Capture) {
        $out = & git @full 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw ("git " + ($Arguments -join " ") + " 失败：" + [Environment]::NewLine + $out)
        }
        return $out.Trim()
    }
    & git @full
    if ($LASTEXITCODE -ne 0) {
        throw ("git " + ($Arguments -join " ") + " 失败 (exit " + $LASTEXITCODE + ")")
    }
}

function Show-Finish {
    Clear-Wizard
    Write-Host ""
    Write-Host "  === 初始化完成 ===" -ForegroundColor Green
    if ($script:Written.Count -gt 0) {
        Write-Note ("写入 " + $script:Written.Count + " 个文件：" + ($script:Written -join ", "))
    }
    if ($script:Skipped.Count -gt 0) {
        Write-Host ""
        Write-Warn "仍需要手工处理："
        foreach ($s in $script:Skipped) { Write-Note ("  - " + $s) }
    }
    Write-Host ""
    Write-Note ("下一步：cd " + $script:Root)
    Write-Host ""
}
#endregion

#region 模板内容（仓库约定正文）

$GitignoreTemplate = @'
# 临时产物——见 AGENTS.md「临时产物不要乱放」
tmp/

# 本地 Markdown 工单系统——见 AGENTS.md「工单平时不被追踪」
.scratch/

# 常见噪声
node_modules/
*.log
.DS_Store
Thumbs.db
'@

$AgentsMdTemplate = @'
# AGENTS.md

本文件是本仓库的 agent 操作约定（唯一入口，不要另建 CLAUDE.md）。
工程类技能（`to-tickets` / `to-spec` / `to-prd` / `triage` / `wayfinder` / `implement-tickets` 等）在动手前必须先读本文件，以及 `docs/agents/` 下的对应配置。

## Agent skills

### Issue tracker

工单存在本仓库的**本地 Markdown 工单系统**里：`.scratch/<slug>/`，一个功能一个 slug。详见 `docs/agents/issue-tracker.md`。

### Triage labels

分类标签沿用 GitHub 默认标签（`bug`、`enhancement`、`documentation`、`question`、`duplicate`、`invalid`、`wontfix` 等），状态位沿用 `triage` 的五个角色标签（`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`）。工单的开关由显式的 `Status:` 行给出，缺失时按标签回退推断——不允许出现"看不出来开着还是关着"的工单。详见 `docs/agents/triage-labels.md`。

### Domain docs

单上下文（single-context）布局：仓库根目录的 `GLOSSARY.md` + `docs/adr/`。详见 `docs/agents/domain.md`。

## 工作规则

### 1. 工单状态变更，就要提交相关代码

每当工单状态发生变化（`open` → `claimed` → `closed`，或 triage 角色迁移），必须把**与该工单相关的那一部分代码**提交（commit）掉。

- 一次状态变更 = 一次聚焦的提交，不要攒成一坨；
- 提交里不要混入与该工单无关的改动；
- 提交信息里带上工单路径，例如 `feat(.scratch/xxx/issues/03-yyy): ...`。

### 2. 多轮任务用 wayfinder 追踪

凡是**会持续多轮、一个会话装不下**的任务，一律用 `wayfinder` 作为流程追踪工具：

- 把该任务当作一个 **slug**，建立工单地图 `.scratch/<slug>/map.md`；
- 把还没定的决策拆成子工单 `.scratch/<slug>/issues/NN-<slug>.md`，按 frontier 逐个推进；
- 每次会话开始，先读 map（低分辨率视图），再挑工单；挑中后先 `claim` 再动工。

### 3. 工单平时不被追踪

`.scratch/` 默认被 `.gitignore` 忽略，**工单平时不进入版本历史**。
只有当**一个工单 slug 内的全部工单都已完成**，并且**用户明确声明该功能开发完成**时，才提交该 slug 的内容：

```pwsh
git add -f .scratch/<slug>
git add <相关代码路径>
git commit -m "chore(.scratch/<slug>): archive completed tickets"
```

在此之前，不要为了让工单"留痕"而提交它。

### 4. 临时产物不要乱放

草稿、截图、构建输出、日志、一次性脚本、格式转换的中间文件——一律放进仓库根目录的 `tmp/`。`tmp/` 已被 gitignore，不要把它提交上去，也不要在仓库其它地方随手新建临时文件。

## 目录速查

| 路径 | 用途 | 是否入库 |
| --- | --- | --- |
| `.scratch/<slug>/map.md` | wayfinder 工单地图 | 默认否，slug 完成后 `-f` 提交 |
| `.scratch/<slug>/issues/NN-<slug>.md` | 单个工单 | 默认否，同上 |
| `.scratch/<slug>/spec.md` | 该 slug 的规格 | 默认否，同上 |
| `docs/agents/*.md` | 技能读取的仓库配置 | 是 |
| `docs/adr/` | 架构决策记录 | 是 |
| `GLOSSARY.md` | 领域词汇表 | 是 |
| `tmp/` | 临时产物 | 否 |

## 提交前自检

- [ ] 这次改动对应哪个工单？状态位更新了吗？
- [ ] 相关代码是否随状态变更一起提交了？
- [ ] 有没有把临时文件放到了 `tmp/` 以外？
- [ ] 这次提交是否只是"完成并归档"一个 slug（用户已声明完成）？
'@

$IssueTrackerTemplate = @'
# Issue tracker: 本地 Markdown

本仓库的工单、规格、工单地图都存在仓库内的本地 Markdown 文件里，不使用 GitHub / GitLab Issues。

## 位置与命名

- 一个功能一个目录：`.scratch/<slug>/`
- 该功能的规格：`.scratch/<slug>/spec.md`
- 工单：`.scratch/<slug>/issues/<NN>-<slug>.md`，从 `01` 编号，一单一文件，**绝不合并成一个 tickets 文件**
- 多轮任务的工单地图：`.scratch/<slug>/map.md`（见下方「Wayfinding 操作」）

## 每个工单文件的头部

工单必须自带可机读的状态位，避免"看不出开着还是关着"：

```markdown
# <工单标题>

Status: open
Labels: bug, needs-triage
Type: grilling
Blocked by: 01, 02

<正文 / 问题描述>
```

- `Status`：`open`（可开工）/ `claimed`（有人在做）/ `closed`（已关闭）
- `Labels`：一个分类标签 + 至多一个状态标签，取值见 `triage-labels.md`
- `Type`：wayfinder 用，`research` / `prototype` / `grilling` / `task`
- `Blocked by`：阻塞它的工单编号，逗号分隔；全部 `closed` 才算解除阻塞

关闭工单时：在正文末尾补 `## Closing note` 说明关闭原因（已完成 / wontfix / 重复 / 超范围），再把 `Status` 改成 `closed`。

## 评论与历史

新评论追加到文件底部的 `## Comments` 标题下，最新的在最上面。

## 当技能说「发布到 issue tracker」

在 `.scratch/<slug>/` 下新建文件（必要时先建目录），按上面的头部格式写。

## 当技能说「取回相关工单」

读用户给出的那个路径 / 工单编号对应的文件。用户通常会直接给路径或 `<slug>#03` 形式的编号。

## 与 git 的关系

`.scratch/` 已被 `.gitignore` 忽略，工单**平时不进版本历史**。只有当某个 slug 内全部工单完成、且用户声明功能开发完成时，才 `git add -f .scratch/<slug>` 连同相关代码一起提交。详见根目录 `AGENTS.md`。

## Wayfinding 操作

供 `/wayfinder` 使用。**map** 是一个文件，每个工单是它的一个子文件。

- **Map**：`.scratch/<effort>/map.md`，含 Destination / Notes / Decisions so far / Not yet specified / Out of scope 五节
- **子工单**：`.scratch/<effort>/issues/NN-<slug>.md`，从 `01` 编号；`Type:` 记录类型，`Status:` 记录 `open`/`claimed`/`closed`
- **阻塞**：头部 `Blocked by: NN, NN`；所列工单全部 `closed` 才算解除阻塞
- **Frontier（前沿）**：扫 `.scratch/<effort>/issues/`，取 `Status: open`、未被阻塞、未被认领的工单，编号最小者优先
- **认领（claim）**：动工前先把 `Status` 改成 `claimed` 并保存
- **解出（resolve）**：在正文追加 `## Answer` 写出结论，`Status` 改成 `closed`，再到 `map.md` 的 Decisions so far 里追加一行"要点 + 链接"
'@

$TriageLabelsTemplate = @'
# Triage Labels

技能用五个**规范状态角色**说话，实际写进工单 `Labels:` 行的是本表右侧的字符串。

## 一、状态角色（来自 triage）

| 规范角色 | 本仓库写法 | 含义 |
| --- | --- | --- |
| `needs-triage` | `needs-triage` | 待维护者评估 |
| `needs-info` | `needs-info` | 等报告人补充信息 |
| `ready-for-agent` | `ready-for-agent` | 规格完整，可交给 AFK agent |
| `ready-for-human` | `ready-for-human` | 需要人来实现 |
| `wontfix` | `wontfix` | 不予处理 |

## 二、分类标签（沿用 GitHub 默认标签）

| 标签 | 含义 |
| --- | --- |
| `bug` | 有东西坏了 |
| `enhancement` | 新功能或改进 |
| `documentation` | 文档相关 |
| `question` | 需要澄清/答疑 |
| `duplicate` | 与已有工单重复 |
| `invalid` | 不是有效问题 |
| `wontfix` | 不予处理（同时是状态角色） |
| `help wanted` | 欢迎外部贡献 |
| `good first issue` | 适合新手入口 |

一个工单应同时带**恰好一个分类标签**和**至多一个状态标签**。状态标签冲突（例如同时挂 `ready-for-agent` 和 `needs-info`）视为异常：先向维护者确认，再动。

## 三、开/关状态位（本地工单必需）

GitHub 类工单自带 open/closed 状态位，本地 Markdown 工单没有。因此：

1. **首选**：读工单头部的 `Status:` 行（`open` / `claimed` / `closed`）。
2. **缺失时按标签回退推断**：

| 观察到的情况 | 判定 |
| --- | --- |
| 有 `Status:` | 直接采信 |
| 无 `Status:`，且挂 `wontfix` / `invalid` / `duplicate` | 视为 **closed** |
| 无 `Status:`，且正文有 `## Answer` 或 `## Closing note` | 视为 **closed** |
| 无 `Status:`，且挂 `needs-info` | 视为 **open（阻塞在报告人）** |
| 无 `Status:`，其余情况 | 视为 **open，且未 triage** |

3. 一旦按回退规则做出判定，**顺手把 `Status:` 行补上**，让下一个人不用再猜。

## 四、状态迁移

未打标签的工单先走 `needs-triage`，之后可去 `needs-info` / `ready-for-agent` / `ready-for-human` / `wontfix`；`needs-info` 在报告人回复后回到 `needs-triage`。维护者可随时覆盖；看起来反常的迁移先问再动。

每次迁移都要同步更新 `Status:` 行，并按 `AGENTS.md` 的「工单状态变更，就要提交相关代码」提交相关代码。
'@

$DomainDocsTemplate = @'
# Domain Docs

工程类技能在探索代码库之前，应如何消费本仓库的领域文档。

## 探索之前先读

- 仓库根目录的 **`GLOSSARY.md`**，或
- 若存在根目录 **`GLOSSARY-MAP.md`**：它指向每个上下文各自的 `GLOSSARY.md`，读与当前话题相关的那几个。
- **`docs/adr/`**：读与即将改动的区域相关的 ADR。多上下文仓库里还要看 `src/<context>/docs/adr/`。

这些文件不存在时**静默继续**：不要提示缺失，也不要主动建议现在就建。`/domain-modeling` 技能（经 `/grill-with-docs` 和 `/improve-codebase-architecture` 触达）会在术语或决策真正落定时惰性创建它们。

## 文件结构

单上下文仓库（本仓库采用）：

```
/
├── GLOSSARY.md
├── docs/adr/
│   ├── 0001-event-sourced-orders.md
│   └── 0002-postgres-for-write-model.md
└── src/
```

多上下文仓库（根目录存在 `GLOSSARY-MAP.md` 时）：

```
/
├── GLOSSARY-MAP.md
├── docs/adr/                          ← 系统级决策
└── src/
    ├── ordering/
    │   ├── GLOSSARY.md
    │   └── docs/adr/                  ← 上下文级决策
    └── billing/
        ├── GLOSSARY.md
        └── docs/adr/
```

## 使用词汇表的词汇

当输出里出现领域概念（工单标题、重构提案、假设、测试名），使用 `GLOSSARY.md` 中的术语，不要漂移到它明确回避的同义词。

需要的概念还不在词汇表里，这本身是个信号：要么你在发明项目并不使用的说法（重新考虑），要么确实有缺口（记下来交给 `/domain-modeling`）。

## 标记 ADR 冲突

如果输出与既有 ADR 矛盾，明确说出来，而不是悄悄覆盖：

> _Contradicts ADR-0007 (event-sourced orders)，但值得重开，因为……_
'@

# 计划写入的文件清单：相对路径 -> 内容
$script:Plan = [ordered]@{
    '.gitignore'                     = $GitignoreTemplate
    'AGENTS.md'                      = $AgentsMdTemplate
    'docs/agents/issue-tracker.md'   = $IssueTrackerTemplate
    'docs/agents/triage-labels.md'   = $TriageLabelsTemplate
    'docs/agents/domain.md'          = $DomainDocsTemplate
}

# 需要创建并放 .gitkeep 的目录
$script:KeepDirs = @('tmp', 'docs/adr', '.scratch')
#endregion

#region 阶段区（作者编辑这里）
function Invoke-Stage1-Preflight {
    Write-Stage "预检"
    Write-Say "先确认环境，避免写到一半才发现缺东西。"

    if (-not (Test-CommandAvailable "git")) {
        throw "找不到 git，请先安装 Git 并放进 PATH。"
    }
    $gitVersion = (& git --version) 2>&1
    Write-Ok ("git: " + $gitVersion)

    $psVersion = $PSVersionTable.PSVersion.ToString()
    Write-Ok ("PowerShell: " + $psVersion)

    if (-not (Test-Path -LiteralPath $script:Root)) {
        Write-Step ("目标目录不存在，创建：" + $script:Root)
        [void](New-Item -ItemType Directory -Path $script:Root -Force)
    }
    $script:Root = (Resolve-Path -LiteralPath $script:Root).Path
    Write-Ok ("目标目录: " + $script:Root)

    $existing = @(Get-ChildItem -LiteralPath $script:Root -Force)
    if ($existing.Count -eq 0) {
        Write-Note "目录是空的，正是这个脚本的主场。"
    } else {
        Write-Warn ("目录非空，已有 " + $existing.Count + " 个条目；已存在的文件默认保留。")
    }

    $triageSkill = Join-Path $HOME ".agents/skills/triage"
    $wayfinderSkill = Join-Path $HOME ".agents/skills/wayfinder"
    if (Test-Path -LiteralPath $triageSkill) {
        Write-Ok "检测到 triage 技能：会写入标签映射表"
    } else {
        Write-Warn "没检测到 triage 技能，标签映射表仍会写入，但可能用不上。"
    }
    if (Test-Path -LiteralPath $wayfinderSkill) {
        Write-Ok "检测到 wayfinder 技能：多轮任务地图约定已包含"
    } else {
        Write-Warn "没检测到 wayfinder 技能；AGENTS.md 里的地图约定仍然写入。"
    }
    Pause-Wizard
}

function Invoke-Stage2-Plan {
    Write-Stage "确认要写入的文件"
    Write-Say "下面这些文件会被创建或更新。"
    Write-Host ""

    $forceAll = [bool]$Force
    foreach ($rel in $script:Plan.Keys) {
        $full = Join-Path $script:Root $rel
        if (-not (Test-Path -LiteralPath $full)) {
            $script:Decision[$rel] = "write"
            Write-Note ("  [新建] " + $rel)
            continue
        }
        if ($forceAll) {
            $script:Decision[$rel] = "write"
            Write-Note ("  [覆盖] " + $rel)
            continue
        }
        Write-Host ("  [已存在] " + $rel) -ForegroundColor Yellow
        if (Confirm-Action ("覆盖 " + $rel + " 吗？")) {
            $script:Decision[$rel] = "write"
        } else {
            $script:Decision[$rel] = "skip"
            Write-Note ("  保留原文件：" + $rel)
        }
    }

    Write-Host ""
    Write-Note ("目录会创建：" + ($script:KeepDirs -join ", ") + "，各放一个 .gitkeep")
    Pause-Wizard
}

function Invoke-Stage3-Gitignore {
    Write-Stage ".gitignore"
    Write-Say "先把 tmp/ 和 .scratch/ 挡在版本库外面。"
    Write-Step "tmp/          —— 临时产物"
    Write-Step ".scratch/     —— 本地 Markdown 工单，平时不追踪"
    if ((Resolve-FileDecision ".gitignore") -eq "skip") {
        Write-Note "按你的选择保留原 .gitignore。"
    } else {
        Write-TemplateFile ".gitignore" $GitignoreTemplate
    }
    Pause-Wizard
}

function Invoke-Stage4-AgentsMd {
    Write-Stage "AGENTS.md"
    Write-Say "这是 agent 的唯一入口，包含三块技能配置和四条工作规则。"
    Write-Step "工单状态变更 -> 提交相关代码"
    Write-Step "多轮任务 -> 用 wayfinder 建 slug 地图"
    Write-Step "工单平时不追踪 -> slug 全完成且用户声明完成后才提交"
    Write-Step "临时产物 -> 一律放进 tmp/"
    if ((Resolve-FileDecision "AGENTS.md") -eq "skip") {
        Write-Note "按你的选择保留原 AGENTS.md。"
    } else {
        Write-TemplateFile "AGENTS.md" $AgentsMdTemplate
    }
    Pause-Wizard
}

function Invoke-Stage5-AgentDocs {
    Write-Stage "docs/agents/*.md"
    Write-Say "技能在动手前会读这三份配置。"
    Write-Step "issue-tracker.md —— 本地工单位置、头部字段、wayfinder 操作"
    Write-Step "triage-labels.md —— 分类标签 + 五个状态角色 + 开关状态位回退"
    Write-Step "domain.md       —— 单上下文布局（GLOSSARY.md + docs/adr/）"
    foreach ($rel in @('docs/agents/issue-tracker.md', 'docs/agents/triage-labels.md', 'docs/agents/domain.md')) {
        if ((Resolve-FileDecision $rel) -eq "skip") {
            Write-Note ("保留原文件：" + $rel)
        } else {
            Write-TemplateFile $rel $script:Plan[$rel]
        }
    }
    Pause-Wizard
}

function Invoke-Stage6-Directories {
    Write-Stage "目录骨架"
    Write-Say "建好大家默认会去找的目录，并各放一个 .gitkeep。"
    foreach ($rel in $script:KeepDirs) {
        $dir = Join-Path $script:Root $rel
        if (-not (Test-Path -LiteralPath $dir)) {
            [void](New-Item -ItemType Directory -Path $dir -Force)
            Write-Ok ("创建目录 " + $rel)
        } else {
            Write-Note ("目录已存在 " + $rel)
        }
        $keep = Join-Path $dir ".gitkeep"
        if (-not (Test-Path -LiteralPath $keep)) {
            $encoding = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($keep, "", $encoding)
        }
    }
    Write-Note "tmp/ 与 .scratch/ 下的 .gitkeep 本来就被忽略，只为让目录看得见。"
    Pause-Wizard
}

function Invoke-Stage7-InitGit {
    Write-Stage "git 初始化"
    $hasRepo = Test-Path -LiteralPath (Join-Path $script:Root ".git")
    if ($hasRepo) {
        Write-Note "已经是 git 仓库，跳过 git init。"
    } else {
        Write-Say "初始化仓库，默认分支 main。"
        if (-not (Confirm-Action "现在 git init 吗？" -DefaultYes)) {
            $script:Skipped.Add("git init（你跳过了）")
            Write-Warn "跳过 git 初始化。"
            Pause-Wizard
            return
        }
        Invoke-Git -Arguments @("init", "-b", "main") | Out-Null
        Write-Ok "git init -b main"
    }

    Write-Say "验证忽略规则真的生效。"
    $probe = Invoke-Git -Arguments @("check-ignore", "-v", "tmp/probe.txt", ".scratch/probe/map.md") -Capture
    if ($probe -match "tmp/") {
        Write-Ok "tmp/ 已被忽略"
    } else {
        Write-Warn "tmp/ 似乎没被忽略，检查 .gitignore。"
    }
    if ($probe -match ".scratch") {
        Write-Ok ".scratch/ 已被忽略"
    } else {
        Write-Warn ".scratch/ 似乎没被忽略，检查 .gitignore。"
    }
    Pause-Wizard
}

function Invoke-Stage8-FirstCommit {
    Write-Stage "首次提交"
    if (-not (Test-Path -LiteralPath (Join-Path $script:Root ".git"))) {
        Write-Warn "没有 git 仓库，跳过提交。"
        Pause-Wizard
        return
    }
    if ($SkipCommit) {
        Write-Note "按 -SkipCommit 跳过首次提交。"
        Pause-Wizard
        return
    }

    $email = ""
    try { $email = (Invoke-Git -Arguments @("config", "user.email") -Capture) } catch { $email = "" }
    if ([string]::IsNullOrWhiteSpace($email)) {
        $script:Skipped.Add("首次提交（git 未配置 user.name/user.email）")
        Write-Warn "git 还没配置 user.name / user.email，无法提交。"
        Pause-Wizard
        return
    }

    Write-Say "只提交常驻配置；.scratch/ 与 tmp/ 留在版本库外。"
    Invoke-Git -Arguments @("add", "--", ".gitignore", "AGENTS.md", "docs") | Out-Null
    $staged = Invoke-Git -Arguments @("status", "--porcelain") -Capture
    if ([string]::IsNullOrWhiteSpace($staged)) {
        Write-Note "没有需要提交的改动。"
        Pause-Wizard
        return
    }
    if (-not (Confirm-Action "创建首次提交 chore: 初始化仓库约定 吗？" -DefaultYes)) {
        $script:Skipped.Add("首次提交（你跳过了）")
        Pause-Wizard
        return
    }
    Invoke-Git -Arguments @(
        "commit",
        "-m", "chore: 初始化仓库约定",
        "-m", "- AGENTS.md: 本地工单/triage 标签/领域文档入口 + 四条工作规则",
        "-m", "- docs/agents: issue-tracker、triage-labels(含开关状态位回退)、domain",
        "-m", "- .gitignore: 忽略 tmp/ 与 .scratch/"
    ) | Out-Null
    Write-Ok "已创建首次提交"
    Pause-Wizard
}

function Invoke-Wizard {
    $script:Root = [System.IO.Path]::GetFullPath($Path, (Get-Location).Path)

    if (-not $NoBanner) {
        Show-Banner "空文件夹 -> agent 仓库"
    }

    Invoke-Stage1-Preflight
    Invoke-Stage2-Plan
    Invoke-Stage3-Gitignore
    Invoke-Stage4-AgentsMd
    Invoke-Stage5-AgentDocs
    Invoke-Stage6-Directories
    Invoke-Stage7-InitGit
    Invoke-Stage8-FirstCommit

    Show-Finish
}

Invoke-Wizard
#endregion
