#Requires -Version 5.1
<#
.SYNOPSIS
    空文件夹 -> 可开工 agent 仓库 的初始化向导。

.DESCRIPTION
    把一个空目录变成带完整 agent 约定的仓库：本地 Markdown 票与探索地图系统、
    自主探索/旅程/质量闸门约定、普通工单标签与开关状态位回退、
    领域文档入口、.gitignore 掉 tmp/ 与 .scratch/、git 初始化与首次提交。
    生成物不依赖任何已安装技能。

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
# 临时产物——见 AGENTS.md「临时产物进 tmp/」
tmp/

# 本地票与探索地图——见 AGENTS.md「票平时不被追踪，slug 做完才归档」
.scratch/

# 常见噪声
node_modules/
*.log
.DS_Store
Thumbs.db
'@

$AgentsMdTemplate = @'
# AGENTS.md

本文件是 agent 的唯一入口。**票**（ticket，即工单）都存在 `.scratch/` 里；常驻规则在下面，细节在 `docs/agents/`，用得到时按指针读。

## 探索地图与自主探索

会跨多个会话、且下一步取决于还没定下来的问题，或用户让你自由探索、放手做到可交付的任务，先读 `docs/agents/map.md`，建一张**探索地图**再动工。

- 用户说「探索地图」「建图」「用探索地图追踪」，或提示第一行就是「探索地图」 → 读文档，按它建图或续行。
- 用户明确把整次探索的取舍交给你（如「自由探索」「放手做」「由你决定」「整次交给你」「设计你认为最合适的」） → 把授权记进地图：头部写 `Autonomy: delegated`，`Notes` 记下用户原话、质量门槛与停止条件；按文档的自主模式持续推进，不再逐票等用户确认。只在某一张票上说「你定」只影响该票。
- 一次会话能做完、或做法已经清楚 → 直接动手；拿不准值不值得建图 → 用一句话问用户。
- 做到一半才发现会跨会话、路看不清 → 回到第一步。

## 工作规则

### 1. 改了代码的票，状态变更时一起提交

一张票带来代码改动时（`build` 票、普通工单），票的状态一变（`open` → `claimed` → `closed`，或标签迁移），就把**与这张票相关的代码**提交掉。

- 一次状态变更一次聚焦提交；
- 提交信息带上票的路径，例如 `feat(.scratch/<slug>/issues/03-<slug>): ...`。

只定决策、没改代码的票（`research`、`decision`、`prototype`、只做准备的 `task`）没有代码可提交，把票和地图落盘即可。

### 2. 票平时不被追踪，slug 做完才归档

`.scratch/` 默认不进版本历史：票状态变更时提交的是代码，票本身留在库外。一个 slug 的全部票关闭、该 slug 若有地图则地图 `Status` 为 `closed`，并且用户当场明确说这个功能做完/可以交付/可以归档（或地图 `Notes` 记了「完成后归档」）后，才归档这个 slug。归档的做法见 `docs/agents/issue-tracker.md` 的「归档」。

### 3. 临时产物进 tmp/

草稿、截图、构建输出、日志、一次性脚本、格式转换的中间文件、一次性原型，一律放进仓库根目录的 `tmp/`（已被 gitignore）；项目文件按项目结构存放。

## 仓库约定在哪

- 票写在哪、长什么样、怎么认领、怎么关闭、怎么归档：`docs/agents/issue-tracker.md`
- 探索地图、自主探索、票型、旅程与质量闸门：`docs/agents/map.md`
- 标签与开关状态位：`docs/agents/triage-labels.md`
- 领域术语与架构决策：`docs/agents/domain.md`

## 目录速查

| 路径 | 用途 | 入库 |
| --- | --- | --- |
| `.scratch/<slug>/map.md` | 探索地图（索引与 Journey） | 默认否，归档时提交 |
| `.scratch/<slug>/issues/NN-<slug>.md` | 票 | 默认否，归档时提交 |
| `.scratch/<slug>/spec.md` | 规格/设计规范（可选） | 默认否，归档时提交 |
| `.scratch/<slug>/journey.md` | 完整旅程叙事（可选，Journey 过长时） | 默认否，归档时提交 |
| `docs/agents/*.md` | 仓库约定 | 是 |
| `docs/adr/` | 架构决策记录 | 是 |
| `GLOSSARY.md` | 领域词汇表 | 存在时是 |
| `tmp/` | 临时产物 | 否 |
'@

$IssueTrackerTemplate = @'
# Issue tracker: 本地 Markdown

本仓库的**票**（ticket，即工单）都存放在仓库内的本地 Markdown 文件里；票系统只使用本地文件。

## 位置与命名

- 一个功能或一个 effort 一个目录：`.scratch/<slug>/`
- 该 slug 的规格或用户给的设计规范（可选）：`.scratch/<slug>/spec.md`
- 票：`.scratch/<slug>/issues/NN-<slug>.md`，从 `01` 编号，一票一文件，方便按票领、按票关、按票追溯
- 探索地图：`.scratch/<slug>/map.md`；建法、票的类型和推进规则见 `map.md`

**两种票。** 带 `Type:` 的票是地图上的票（决策票或执行票）；不带 `Type:` 的是普通工单。一个 slug 建了 `map.md` 后，新开的票都是地图上的票；建图前已有的普通工单保持原样。地图上的票用 `Type` 区分类型，`Labels` 只用于可选的分类标签；普通工单的 `Labels` 按 `triage-labels.md` 带分类标签和状态角色。旧票 `Type: grilling` 按 `decision` 读。

## 票的头部

票必须自带可机读的状态位，任何人打开都能看出它开着还是关着。地图上的票：

```markdown
# <票名>

Status: open
Type: decision
Labels: enhancement
Blocked by: 01, 02

## Question

<这张票要回答的问题、要定的事或要做的活>
```

普通工单只写 `Status` 和 `Labels`（带一个分类标签和一个状态角色）：

```markdown
# <工单标题>

Status: open
Labels: bug, needs-triage

## Question

<问题或要做的事>
```

字段含义：

- `Status`：`open`（可开工）/ `claimed`（有人在做）/ `closed`（已关闭）
- `Type`：地图上的票必填，取值 `research` / `decision` / `prototype` / `task` / `build`，含义见 `map.md`；旧票 `grilling` 按 `decision` 读
- `Labels`：取值见 `triage-labels.md`；地图上的票只用于可选的分类标签，不套 triage 状态角色
- `Blocked by`：阻塞这张票的票的编号，逗号分隔；所列票全部 `closed` 才算解除阻塞
- `Claimed by`：认领时在头部加一行 `Claimed by: <人名或会话标识>`；`Status: open` 时省略。动工前先重读票头，把 `Status` 改成 `claimed` 并写上它——这是并发会话之间的软锁（本地文件不是原子锁），写后再读确认。释放认领（`Status` 改回 `open`）时删掉这一行。旧票 `Status: claimed` 但没有 `Claimed by` 时仍视为已认领；回收按 `map.md`「领票」规则（`Autonomy: delegated` 记录接管说明后自取，协同模式问用户）。

## 正文、答案与评论

- `## Question`：开票时写，问题或要做的事。
- `## Answer`：解票时写，结论、决定或做了什么；是这张票的**唯一权威结论**。地图上只放它的一行摘要。
- `## Closing note`：没有解的票被关闭时写（`wontfix`、重复、超出范围），说明原因。
- `## Comments`：可选的讨论与过程记录，新的一条追加在最上面。结论最后落进 `## Answer`。

关闭一张票：解出答案就把 `## Answer` 写好、`Status` 改成 `closed`；不解就写 `## Closing note`、`Status` 改成 `closed`。

当地图是 `Autonomy: delegated` 时，agent 自行解出的 `decision` / `prototype` 票必须在 `## Answer` 里标明「决定者：agent（授权见 map Notes）」；如果只是用户对某张票说了「你定」，标「决定者：agent（用户授权，见本票 ## Comments/对话）」。两种情况都写清理由、备选与依据；不得写成用户拍板或用户原话。协同模式其他情况仍由用户拍板，`## Answer` 记下用户的选择和理由。

## 写一张新票 / 找一张票

- 写新票：在 `.scratch/<slug>/issues/` 下按编号新建文件，按上面的格式写。用户报 bug、提需求这类具体事项，先开一张普通工单；探索性任务按 `AGENTS.md`「探索地图与自主探索」判断是否建图。
- 找票：用户通常直接给路径，或给 `<slug>#03` 形式的编号；按路径或编号读对应文件。给人看时用票名，链接包在名字里（见 `map.md`「按名字引用票」）。

## 归档

`.scratch/` 默认被 `.gitignore` 忽略，票不进版本历史。归档一个 slug 要同时满足：

1. 该 slug 下所有票都是 `closed`（没有 `open` 或 `claimed`）；
2. 该 slug 有地图时，地图 `Status` 为 `closed`（旧地图没有该字段时先补写）；
3. 用户当场明确说这个功能做完了/可以交付/可以归档，或地图 `Notes` 预先写明「完成后归档」/「完成即归档」。如果用户只授权 agent 判断「什么时候可以交付」但没有授权归档，停在可交付状态并告诉用户可以归档，不自动归档。

满足后，把该 slug 的 `.scratch/<slug>/` 和该 slug 尚未提交的相关代码一起提交：

```bash
git add -f .scratch/<slug>
git add <相关代码路径>
git commit -m "chore(.scratch/<slug>): archive completed tickets"
```

相关代码已经随票的状态变更提交过时，归档提交只带 `.scratch/<slug>/` 即可。票与旅程的留痕发生在归档这一刻；归档之前，版本历史里只有代码。
'@

$MapTemplate = @'
# 探索地图（Exploration Map）

**探索地图**（map）是给会跨多个会话、路线还没看清的任务用的低分辨率索引与旅程记录：记下目的地、定下的决定、一路做过的里程碑、还看不清的迷雾和超出范围的事。每次开工先读地图，挑一张**票**（ticket）领下来解掉；探索与执行都记在同一张地图上。

一个 slug 一张地图：`.scratch/<slug>/map.md`；票在 `.scratch/<slug>/issues/NN-<slug>.md`。地图上的票都带 `Type:`，没有 `Type:` 的普通工单不归地图管，按 `issue-tracker.md` 处理。票的头部字段、答案与关闭格式、归档规则见 `issue-tracker.md`，本文只讲地图、票的类型和推进规则。

## 什么时候建图

默认直接做。以下情形建图：

| 情形 | 做法 |
| --- | --- |
| 一次会话能做完，或者做法已经清楚 | 直接动手；要留痕就开一张普通工单（见 `issue-tracker.md`），不建图 |
| 会跨多个会话完成，且下一步取决于还没定下来的问题 | 建图 |
| 用户明确把整次探索的取舍交给你（如自由探索/放手做/由你决定/整次交给你/设计你认为最合适的） | 建图，并在地图头部写 `Autonomy: delegated`；把用户原话、质量门槛、停止条件与完成/归档授权记进 `Notes` |
| 用户说「探索地图」「建图」「用探索地图追踪」，或提示第一行就是「探索地图」 | 直接进入建图/续行流程；摊开发现没有雾（一个会话能完成）时告诉用户不需要地图，用户仍要图就照建 |
| 做到一半才发现会跨多个会话、路看不清 | 停下来，把已经弄清的部分写进 `Destination` / `Decisions so far` / `Journey`，再建图 |
| 拿不准值不值得建图 | 用一句话问用户，用户说建就建 |

用户不在场时，只有 Destination 已由用户明确说出的任务才自主建图；Destination 还只能靠问来定，就先做能做的并列出要问的问题。`Autonomy: delegated` 时，只要用户给了设计规范/质量门槛并要求放手做，Destination 可以由你按 brief 写下（记清是推定的），无需先问。

## 地图文件

`.scratch/<slug>/map.md`，头部写 `Status` 与可选的 `Autonomy`，内容六节；旧地图可能缺 `Journey`、`Status`、`Autonomy`，按文末的兼容说明读。

```markdown
# <旅程的名字>

Status: open
Autonomy: delegated          # 仅在被授权自主探索时写；不写 = 用户参与模式

## Destination

<走到哪里算完成：要交付的东西、要定下的决定或要落地的改变；加上质量门槛/完成标准。每次开工先看它。>

## Notes

<领域、约束、用户偏好、设计规范与参考资料的路径或摘要。Autonomy: delegated 时还要写：用户授权原话、停止条件、完成与归档授权。>

## Decisions so far

<!-- 已关闭的决策票：一行一张，票名链接 + 一句话结论。全文在票里。 -->

- [<票名>](issues/NN-<slug>.md)：<一句话结论>

## Journey

<!-- 旅程记录：按时间顺序追加已解出的票与里程碑；只留一行，细节/证据在票或产物里。 -->

- [<票名>](issues/NN-<slug>.md)：<做了什么 / 结果 / 验证 / 下一步>

## Not yet specified

<!-- 迷雾：在范围内、还说不清楚的问题。前沿推进后再拆成票。 -->

## Out of scope

<!-- 超出目的地的事：要点 + 为什么不做 + 已关闭的票链接。 -->
```

- `Status`：`open` / `closed`；旧地图缺这一行时按 `open` 读。
- `Autonomy`：只有用户明确委托时才写 `delegated`；不写（或写 `collaborative`）表示用户参与模式。
- `Journey`：每解出一张票追加一行（包括 `research` / `build` / `prototype` / `task`），失败尝试、方向改变、质量闸门结果也各记一行；`Decisions so far` 仍只放决策票。地图保持低分辨率：一个里程碑只留一行；若需要完整叙事，把明细写到 `.scratch/<slug>/journey.md`，在 `Journey` 留一行链接，不把长文贴进地图。

### Destination（目的地）

目的地决定范围，建图的第一件事就是把它写下来。`Destination` 要包含质量门槛/完成标准：做到什么程度才算可交付。每次开工先看它；开票、定范围、判超范围、收工都围着它。

- 协同模式下用户没有明说 Destination：把拟定的写进地图并请用户确认。`Autonomy: delegated` 时根据用户的设计规范/质量门槛写下拟定的 Destination，注明推定依据，然后继续；用户可事后纠正。
- 用户没有给出质量门槛：协同模式下请用户补；`Autonomy: delegated` 时由你按 brief 写一版可判定的门槛（可测量/可对照的验收项）并注明是拟定的，然后继续，不因此停下。
- 目的地变了：先改 `Destination`，再按新范围调整迷雾和超范围；变化大到等于另一件事时，新建一张地图和 slug，旧图保留/归档。

### Notes

- 写领域、约束、偏好、用户给的设计规范与参考资料（路径或摘要）；长规范放 `.scratch/<slug>/spec.md`，这里链接它。
- 用户点名的外部文档/技能/工作方式只是可选参考资料：能读到就按它做，读不到就记下缺口并按可得信息继续；需要用户专属权限/资料导致无法开始时，按「自主探索与人的位置」停下并写清缺什么。
- `Autonomy: delegated` 时写清：用户授权原话、质量门槛、停止条件、完成授权与归档授权、授权撤销方式。

### Decisions so far（已解出的决策票）

- 记已关闭的**决策票**（`research` / `decision` / `prototype` / `task`）的结论，一行一张；`research` 的事实结论与 `decision` / `prototype` / `task` 的决定、原型结论、前置结果都算。`build` 执行票的产出不进这一节，只记在票与 `Journey` 里。
- 一行一张：`- [<票名>](issues/NN-<slug>.md)：<一句话结论>`。
- 地图是**索引**，不是仓库：答案全文只写在票的 `## Answer` 里，这里只留够判断相关性的摘要和链接。
- 决定改变了旧决定：新开一张决策票，`## Answer` 写明取代哪张旧票；旧行保留并标注「（已被 <新票标题> 取代）」。

### Journey（旅程记录）

- 每解出一张票，就在 `Journey` 末尾追加一行：`- [<票名>](issues/NN-<slug>.md)：<做了什么/发现了什么/改了什么；结果、验证、下一步>`。失败的尝试、放弃的方向、被证明不成立的假设、质量闸门结果也各记一行，写清为什么/下次不重复什么。
- 已关闭但出界的票不进 `Journey` 的工作记录（在 `Out of scope` 有一行）；但映射到它的目的地重画/后续关系可以在 `Journey` 记一行。
- `Journey` 是给下一次会话和用户看的旅程；它只放里程碑与链接。细节/证据在票的 `## Answer`、产物或 `tmp/`；如果完整叙事太长，移到 `.scratch/<slug>/journey.md`，地图里只留一行摘要链接。

### Not yet specified（迷雾）

地图**故意不完整**：只开现在就能说清楚的问题；只说得出大概方向的留在迷雾里，等前沿推进后再拆成票。

- 判据是**现在能不能把问题精确说出来**，不是现在能不能答上来。
- 能说清：开票，哪怕它还被别的票阻塞着。
- 说不清：写进 `Not yet specified`，记下怀疑的问题、以后要回来看的地方；它可以粗，等前沿推进后再拆成一张或多张票。
- 每解一张票回头看一次迷雾：答案让哪块能说清楚了，就把它从这一节移出去，开成票。
- 迷雾只放范围内、还没定的事；已经定下的、已经开票的、超出目的地的都在别处。

### Out of scope（超范围）

范围由目的地决定。超出目的地的工作记在这里：

- 一行一条：要点 + 为什么超出范围 + 已关闭票的链接。
- 超范围的事只在目的地重画时重新考虑；届时应作为一张新地图，而不是接着这张图。
- 已经开出的票如果发现超出范围：关掉它（`## Closing note` 写明「超出范围」），在 `Out of scope` 记一行。`Decisions so far` 只收未出界的决策票；范围边界不是路线的一步。

### 按名字引用票

给人看的文字里（汇报、地图、提交说明），提到票就写**票名**，链接包在名字里，例如 `[用 Compose 还是 Views 重写开场场景？](issues/03-compose-or-views.md)`。票名就是票的标题，写成能独立看懂的问句或短语；编号和路径只作为链接目标出现。

## 自主探索与人的位置

地图默认是**用户参与（协同）模式**：`decision`、`prototype` 和需要人动手的 `task` 等用户回答；agent 不替用户作答。用户不在场时，先做前沿里 AFK 能解的票（`research`、`build`、agent 能做的 `task`），需要用户的票留着。用户只对某一张票说「你定」时，只在那张票的 `## Answer` 记「决定者：agent（用户授权，见本票 ## Comments/对话）」，不改变地图模式。

**`Autonomy: delegated`（自主探索模式）**只在用户明确把整次探索的判断交给你时进入：如「自由探索」「放手做」「由你决定」「整次交给你」「设计你认为最合适的」等。把用户原话写进 `Notes`；不要把普通任务擅自改成这种模式。规则：

- 只说了「不要中断/继续做/直到完成/直到你认为可以交付」但没有把取舍交给你：不要设 `Autonomy: delegated`；可在 `Notes` 记下持续推进的意愿。按协同模式继续做能做的 AFK/已定票，`decision`/`prototype` 仍留给用户。
- 只针对某一张票说「你定/你决定」：只影响那张票（见单票规则），不改变整张地图的模式。

规则：

- **自行决策**：可以自行解 `decision` / `prototype` 票：用调研、原型、对照质量门槛来选；在 `## Answer` 写清决定/方案、理由、备选、依据或验证证据，并标明「决定者：agent（授权见 map Notes）」。这是 agent 的授权决定，不是用户拍板，不得写成用户的选择或原话。
- **持续推进**：每解完一张票先落盘，直接继续下一张，不逐票等用户确认。新会话/新上下文读到 `Autonomy: delegated` 与 `Notes` 里的授权后继续，不重新征求同意；跨会话的授权持续有效，直到用户撤销或停止条件触发。
- **仍需用户的事**：需要用户权限/凭据/付费/不可逆外部操作；目标、规范或质量门槛自相矛盾；用户撤销或改变授权。除此之外的未定事项由你选最符合 Destination 的做法，把假设与理由记进票/`Notes`，继续做。
- **停止条件**：所有地图票关闭、`Not yet specified` 为空且质量闸门通过（见「质量闸门与收工」）；上述用户专属阻塞（写清需要什么）；同一障碍连续两次尝试都没有可验证进展（把情况记进 `Journey` 后停下报告）；并发修改冲突无法用重读 + 追加解决；用户撤销委托或改了 Destination。没有人为的轮数上限。
- **完成与归档授权**：用户说「由你判断什么时候可以交付」「直到你认为可以交付」是**完成授权**，由你按质量门槛判定是否收工。**归档授权**另算：只有用户当场明确说完成/可以交付/归档，或 `Notes` 预记「完成后归档」/「完成即归档」时才归档 `.scratch/<slug>`；只给了「完成授权」时，停在可交付状态并告诉用户可以归档。
- **撤销或变更**：改地图的 `Autonomy` / `Notes`；已经由 agent 做出的决定保留来源标注，不改写成用户的选择。

## 票的类型

地图上的票必填 `Type:`，五选一：`research` / `decision` / `prototype` / `task` / `build`。前四种是**决策票**，让路线看清；`build` 是**执行票**，把已定路线或独立工作落成代码/产物。旧票 `Type: grilling` 按 `decision` 读。

| `Type` | 谁来做 | 这张票解决什么 | 解票的完成标准 |
| --- | --- | --- | --- |
| `research` | AFK | 查清一个决定所依赖的事实：读文档、看代码、查外部资料、跑小实验 | `## Answer` 写下结论和出处（链接或文件路径） |
| `decision` | 协同模式由用户拍板；`Autonomy: delegated` 时由 agent 自决 | 需要用户偏好/授权，或需要定下来的决定 | 协同：`## Answer` 记下用户的选择和理由（用户的原话或所选选项，不是 agent 的推断）；delegated：记决定、理由、备选、依据或验证证据，并标明决定者 |
| `prototype` | 协同模式由用户试用后拍板；`Autonomy: delegated` 时由 agent 自做自评 | 快速做一个一次性原型，回答「长什么样、怎么动」 | 原型放 `tmp/` 或独立分支并链接；`## Answer` 记下试用/验证结论与依据 |
| `task` | 能做的人/agent 做；需要用户的给精确清单 | 为了解锁一个决定必须先做的准备：注册服务、拿权限、迁数据 | 事情做完；`## Answer` 记下做了什么，以及后续票要用的事实（凭据在哪、新 URL、数据量） |
| `build` | AFK | 把已定路线，或独立于未决决定的工作，落成代码或产物 | 产物完成并通过项目自己的检查（构建、测试、跑起来）；`## Answer` 记下改了什么、验证了什么、相关提交 |

- 每一类都要把票的 `Status` 改成 `closed`、按「开工」第 5 步更新地图，才算解完。
- **决策票 vs 执行票。** 决定还没定、或工作怎么做取决于未决决定的，开决策票；独立于未决决定的执行工作可以随时开 `build` 票，不必等所有决策关闭。施工中发现未定问题，先开一张决策票把它问清；路线看清（没有还开着的决策票）之后新开的票默认是 `build` 票。
- **先查事实再定的事。** 一个决定要先查清事实才能谈：把查事实开成 `research` 票，让那张决策票的 `Blocked by` 写它。
- **HITL 与 AFK。** `research` 和 `build` 由 agent 自己做；`decision`、`prototype` 在协同模式需要用户在场，在 `Autonomy: delegated` 时由 agent 自决并记录依据；`task` 看这件事由谁动手。
- **地图票的标签。** 地图票可以用分类标签（`Labels` 可省），但不使用 triage 状态角色；普通工单的标签规则见 `triage-labels.md`。
- **资产用链接。** 原型、截图、日志等产物放 `tmp/` 或仓库里合适的位置，票里放链接；原始内容留在产物所在的位置。

### 每一类票怎么做

- **research**：直接查。查完把结论和出处写进 `## Answer`；结论相互矛盾或悬而未决时，把分歧写清楚，需要的话再开一张 `decision` 票。
- **decision**：协同模式下一次问一组问题，每个问题带上选项和代价；等用户回答后把选择写进 `## Answer`，用户只答了一部分时把已定的写进 `## Comments`、票保持 `open`。在 `Autonomy: delegated` 时，先用 research/prototype 或现有证据比较备选，选最符合 Destination 的方案，写清决定、理由、备选、依据/验证与决定者；用户只对某张票说「你定」时，写「决定者：agent（用户授权，见本票 ## Comments/对话）」，不改变地图模式。
- **prototype**：先想清楚要回答「看起来怎样」还是「用起来怎样」，做一个能回答它的最小原型。协同模式交给用户试，把用户结论写进 `## Answer`；delegated 模式自己运行/观察/对照质量门槛评估，记下结论、证据与它支持的 decision 票。
- **task**：agent 能做的自己做；需要用户的，给用户一份精确的清单（做什么、在哪里做、做完回什么）。用户不在场时先做其他能推进的票；完成后记下后续票要用的事实。
- **build**：按项目已有的工程约定做，跑项目自己的检查。完成后在 `## Answer` 记下改动、验证方式和相关提交，方便事后追溯。

## 建图

建图本身是一轮工作：把地图和前沿票摆出来。协同模式默认建完停在这里，等用户看过再开工；用户已经明确要求连续推进，或地图是 `Autonomy: delegated` 时，建完向用户报一句地图和前沿票，就可以直接开始第一张票。

1. **写目的地。** 用一两句话写清「走到哪里算完成」，连同可判定的质量门槛/完成标准写进 `Destination`。协同模式想不清楚时先问用户；`Autonomy: delegated` 时按用户 brief 写下拟定的 Destination（记清推定），然后继续。
2. **摊开前沿。** 先广后深：把现在就能问清楚的问题列出来，分成能马上做的和被别的票挡着的；说不清的方向记进 `Not yet specified`。候选可以同时包括研究、决策、原型和 build。目的地清楚、路也清楚、一个会话做得完时，告诉用户不需要地图；用户仍要图就照建。
3. **写地图。** 建 `.scratch/<slug>/map.md`：头部写 `Status: open`；若用户委托了自主探索，写 `Autonomy: delegated`，并在 `Notes` 记授权原话、质量门槛、停止条件、完成/归档授权；填好 `Destination` 和 `Notes`，`Decisions so far` 与 `Journey` 留空，`Not yet specified` 写上看出来的方向。
4. **开票。** 把现在就能精确表述的问题写成票，放进 `.scratch/<slug>/issues/`，从 `01` 编号，一票一文件。先定编号，再单独过一遍给票补 `Blocked by` 和相互引用，填真实编号，检查没有互相阻塞的环；被尚未成票的雾挡住的问题先留在雾里。
5. **收尾。** 把地图和前沿票（现在能开工的票）报给用户，讲清哪些能马上做、哪些被挡住、哪些还在迷雾里。协同模式停在这里等用户；`Autonomy: delegated` 或用户已要求连续推进时，可以接着开始第一张票。

建图完成的标志：`Destination`（含质量门槛）写好了；`issues/` 里至少有一张前沿票（一张都不该有的时候说明不需要地图，回到第 2 步）；`Blocked by` 都是真实编号且无环；协同模式下用户已经看到地图。

## 开工：沿地图推进

每次会话开始，或者用户把任务交给你时：

1. **读地图。** 先只读 `.scratch/<slug>/map.md`（低分辨率视图）：头部 `Status` 与 `Autonomy`、`Destination`、`Notes`、`Decisions so far`、`Journey`、`Not yet specified`、`Out of scope`。**地图不列未关闭票；接着扫描 `.scratch/<slug>/issues/` 下所有票的头部（只读头部字段，不读正文），找出所有带 `Type:` 的 `open` / `claimed` / 被阻塞票**，这是计算前沿与质量闸门的依据。需要某张票的背景时再打开那张票的正文。若上次中断，先对照 `issues/` 里已写 `## Answer`、未判出界且尚未索引的已关闭决策票（`research` / `decision` / `prototype` / `task`）补齐 `Decisions so far`，并补齐 `Journey` 缺的里程碑（出界票不补进索引）。
2. **挑一张票。**
   - 用户点了票：就用那张；它被阻塞或已被认领时，先告诉用户，由用户决定（`Autonomy: delegated` 且用户不在场时，改选下一张可做的票）。
   - 协同模式：默认取**前沿**里编号最小的一张。**前沿** = 扫描 `issues/` 得到的带 `Type:` 的票里，`Status: open`、`Blocked by` 里的票全部 `closed`、且没有被认领的票。用户不在场时先把前沿里 AFK 能解的票做掉（`research`、`build`、agent 能做的 `task`）。
   - `Autonomy: delegated`：按「先减少关键不确定性、先拿可验证增量、按 Destination 的优先级」选一张前沿票，并在汇报/`Journey` 里说明理由；编号只作为默认顺序。`decision`/`prototype` 在这里不需要等用户。
   - 前沿为空而 `Not yet specified` 非空：协同模式与用户把它拆成票；delegated 模式由你判断哪些能说清，开成票，其余继续留雾。前沿为空且雾也空时，先确认没有任何 `open` 或 `claimed` 的地图票（包括被阻塞的）：若还有，把 `claimed` 票与阻塞情况报给用户/由你处理；确认没有才进入「质量闸门与收工」。
3. **领票。** 动工前先重读票头；把 `Status: open` 改成 `claimed`，写上 `Claimed by: <人名或会话标识>`，保存；再重读一次确认没有被别人抢先。已被别人 `claimed` 的票跳过；例外见下面的接管规则。会话结束仍未解出或主动中止：把 `Status` 改回 `open`，删掉 `Claimed by`，在 `## Comments` 写一句停在哪、下一步是什么。旧票 `claimed` 但没有 `Claimed by` 时仍视为已认领；跨两个会话仍 `claimed` 且无新 `## Comments`、无文件变化时：协同模式问用户是否回收；`Autonomy: delegated` 时由你在 `## Comments` 记原认领人、停滞依据、新认领会话与时间，把 `Claimed by` 改为自己后接管继续，不必等用户。
4. **解票。** 看票的 `Type:`，按「票的类型」里对应的一类做；需要背景时再打开相关票的正文（地图上只有摘要），或读 `Notes` 里点名的文档。`decision`/`prototype` 按当前模式（协同或 delegated/单票「你定」）决定谁拍板，见「自主探索与人的位置」。
5. **落票。** 这是解票的完成标准，下面几项都做完才算解完：
   - 在票里写 `## Answer`（按类型的要求写），把 `Status` 改成 `closed`；
   - 如果这是一张决策票（`research` / `decision` / `prototype` / `task`，且不属出界关闭），在地图的 `Decisions so far` 追加一行：`- [<票名>](issues/NN-<slug>.md)：<一句话结论>`；
   - 每张已解出的票都在 `Journey` 末尾追加一行里程碑（做了什么/结果/验证/下一步）；
   - 把答案带出的新问题开成新票；答案让迷雾里某块能说清了，就把它从 `Not yet specified` 移成票；发现超出目的地的票，关掉并记进 `Out of scope`。新开的票先定编号，再补 `Blocked by`，检查无环。
6. **继续或停。** 协同模式默认向用户汇报，停在下一张票开始前；用户要求连续推进时接着做。`Autonomy: delegated` 时按「自主探索与人的位置」持续，直到停止条件触发；每解完一张先把落盘做完，再开下一张。写操作遵循「并行会话」的避让规则。

## 一次会话做多少、什么时候停

- 协同模式：默认**一次一票**（决策票；`research`/`build`/agent 能做的 `task` 可按需要）；解完一张把答案、状态、地图索引/旅程落盘，向用户汇报，由用户决定是否继续。用户明确说「继续」「直到完成」「不要停」时可以连续做多张。需要用户的票（`decision`、`prototype`、需要人动手的 `task`）以用户回答为完成条件；用户不在场时先做 AFK 票，其余留到用户回来，不代答。
- `Autonomy: delegated`：用户已授权持续推进，不再按「一张票停一次」；每解完一张落盘后继续下一张，可跨会话。停止条件见「自主探索与人的位置」；没有轮数上限，但同一障碍连续两次尝试无新进展就必须停下来报告。
- 地图是跨会话记忆：每解一张票都要先落盘再继续；上下文快用完时在 `Journey`/票 `## Comments` 留下当前进度和下一步，新会话从地图接上。
- `research` 票可以成批、并行；同时有多个会话时按「并行会话」处理，不重复认领同一张票。

## 质量闸门与收工

当**没有任何 `open` 或 `claimed` 的地图票**（带 `Type:` 的票，含被阻塞的，需先处理；以「开工」第 1 步扫描 `issues/` 的结果为准）、且 **`Not yet specified` 为空**时，不是立刻收工，而是先过质量闸门：

1. 对照 `Destination` 与 `Notes` 里的质量门槛逐项检查交付物；把证据（可运行 demo、截图、测试结果、对照结论、限制）写进 `Journey` 或链接到票/产物。
2. 有未达标项：把它们开成 `build` / `decision` / `research` 票，继续推进；不要用「票都关了」当成交付。
3. 全部达标：把结论与证据写进 `Journey`，关图（`Status: closed`）。协同模式由用户确认可以交付；`Autonomy: delegated` 由你按质量门槛判定，不需要用户逐项确认，但必须留下证据。
4. 归档 `.scratch/<slug>`：仍需用户当场明确说完成/可以交付/归档，或 `Notes` 已预记「完成后归档」/「完成即归档」；只有完成授权而没有归档授权时，停在可交付状态并告诉用户可以归档。
5. 完工后又发现新问题/新决策：把地图 `Status` 改回 `open`，新开票继续；旧票保持关闭，新票写清取代/后续关系。

## 并行会话与中断恢复

- 用户可能同时开几个会话做同一张图上的不同票：开工前重新读票和地图；只动自己认领的票；改地图时只追加自己的索引/`Journey` 行；写前先重读，写后再读确认。发现他人改动冲突：重新读取最新内容，把自己的追加行重新落在末尾；无法用重读 + 追加解决时停下报告用户。
- 领了票但本轮解不完/会话结束：把 `Status` 改回 `open`，删掉 `Claimed by`，在 `## Comments` 写一句停在哪、下一步是什么，避免僵死 `claimed`。
- 旧地图没有 `Status:` 时按 `open` 读；没有 `Autonomy` 时按用户参与模式读；没有 `Journey` 段落时按需补上，不要求批量迁移。旧票 `Type: grilling` 按 `decision` 读；旧票 `Status: claimed` 但没有 `Claimed by` 时仍视为已认领，回收按「领票」规则（`Autonomy: delegated` 记接管说明后自取，协同模式问用户）。
'@

$TriageLabelsTemplate = @'
# Triage Labels

本表是**普通工单**（没有 `Type:` 的票）的标签约定；`Labels:` 行里写的是本表的字符串。地图上的票只用分类标签，用 `Type` / `Status` / `Blocked by` 推进，见 `issue-tracker.md`。

## 一、状态角色

| 规范角色 | 本仓库写法 | 含义 |
| --- | --- | --- |
| `needs-triage` | `needs-triage` | 待用户评估 |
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

普通工单应同时带**恰好一个分类标签**和**至多一个状态标签**。状态标签冲突（例如同时挂 `ready-for-agent` 和 `needs-info`）视为异常：先向用户确认，再动。

## 三、开/关状态位

GitHub 类工单自带 open/closed 状态位，本地 Markdown 票没有。因此：

1. **首选**：读票头部的 `Status:` 行（`open` / `claimed` / `closed`）。
2. **缺失时按标签回退推断**：

| 观察到的情况 | 判定 |
| --- | --- |
| 有 `Status:` | 直接采信 |
| 无 `Status:`，且挂 `wontfix` / `invalid` / `duplicate` | 视为 **closed** |
| 无 `Status:`，且正文有 `## Answer` 或 `## Closing note` | 视为 **closed** |
| 无 `Status:`，且挂 `needs-info` | 视为 **open（阻塞在报告人）** |
| 无 `Status:`，其余情况 | 视为 **open；标签保持现状（尚未进入状态迁移）** |

3. 一旦按回退规则做出判定，**顺手把 `Status:` 行补上**，让下一个人不用再猜。

## 四、状态迁移

普通工单：未打标签的票先挂 `needs-triage`，之后可去 `needs-info` / `ready-for-agent` / `ready-for-human` / `wontfix`；`needs-info` 在报告人回复后回到 `needs-triage`。用户可随时覆盖；看起来反常的迁移先问再动。

每次迁移都同步更新 `Status:` 行；涉及代码改动时，按 `AGENTS.md` 工作规则 1 提交相关代码。

地图上的票不走这套状态角色：它们在 `Status` / `Blocked by` / `Type` 上推进，见 `map.md`。
'@

$DomainDocsTemplate = @'
# Domain Docs

本仓库的领域文档：术语查 `GLOSSARY.md`，架构决定查 `docs/adr/`。动手改代码前，读与当前话题相关的部分。

## 探索之前先读

- 仓库根目录的 **`GLOSSARY.md`**，或
- 若存在根目录 **`GLOSSARY-MAP.md`**：它指向每个上下文各自的 `GLOSSARY.md`，读与当前话题相关的那几个。
- **`docs/adr/`**：读与即将改动的区域相关的 ADR。多上下文仓库里还要看 `src/<context>/docs/adr/`。

这些文件不存在时**静默继续**。术语或架构决定真正落定时再创建它们；能落定一件就补一件。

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

当输出里出现领域概念（票名、重构提案、假设、测试名），使用 `GLOSSARY.md` 中的术语；它明确回避的同义词一律换成表里的说法。

需要的概念还不在词汇表里，这本身是个信号：要么你在发明项目并不使用的说法（重新考虑），要么确实有缺口——记下来，等术语定下时补进 `GLOSSARY.md`。

## 写 ADR 与词汇表

- 术语定下来：在 `GLOSSARY.md` 加一行，写清它的意思和不用什么同义词。
- 架构决定定下来：在 `docs/adr/` 新建 `NNNN-<slug>.md`（四位编号递增），一份 ADR 只记一个决定：背景、决定、后果。

## 标记 ADR 冲突

如果输出与既有 ADR 矛盾，明确说出来并说明理由，让重开成为一次有记录的决定：

> _Contradicts ADR-0007 (event-sourced orders)，但值得重开，因为……_
'@

# 计划写入的文件清单：相对路径 -> 内容
$script:Plan = [ordered]@{
    '.gitignore'                     = $GitignoreTemplate
    'AGENTS.md'                      = $AgentsMdTemplate
    'docs/agents/issue-tracker.md'   = $IssueTrackerTemplate
    'docs/agents/map.md'              = $MapTemplate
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

    Write-Note "本约定自包含：不检查任何已安装技能。"
    $oldAgentsPath = Join-Path $script:Root "AGENTS.md"
    $oldIssuePath = Join-Path $script:Root "docs/agents/issue-tracker.md"
    if ((Test-Path -LiteralPath $oldAgentsPath) -and ((Get-Content -LiteralPath $oldAgentsPath -Raw) -match 'wayfinder')) {
        Write-Warn "目标仓库的 AGENTS.md 仍含旧版 wayfinder 约定；请参考 README 的「从旧版迁移」更新。"
    }
    if ((Test-Path -LiteralPath $oldIssuePath) -and ((Get-Content -LiteralPath $oldIssuePath -Raw) -match 'Wayfinding 操作')) {
        Write-Warn "目标仓库的 docs/agents/issue-tracker.md 是旧版；请参考 README 的「从旧版迁移」更新。"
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
    Write-Step ".scratch/     —— 本地票与探索地图，平时不追踪"
    if ((Resolve-FileDecision ".gitignore") -eq "skip") {
        Write-Note "按你的选择保留原 .gitignore。"
    } else {
        Write-TemplateFile ".gitignore" $GitignoreTemplate
    }
    Pause-Wizard
}

function Invoke-Stage4-AgentsMd {
    Write-Stage "AGENTS.md"
    Write-Say "这是 agent 的唯一入口，包含探索地图触发、三条工作规则和约定指针。"
    Write-Step "改了代码的票 -> 状态变更时提交相关代码"
    Write-Step "多轮探索 / 自主探索 -> 读 docs/agents/map.md，建探索地图"
    Write-Step "票平时不追踪 -> slug 全完成并有完成/归档授权后归档"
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
    Write-Say "这四份约定文档随仓库走，agent 按 AGENTS.md 的指针读。"
    Write-Step "issue-tracker.md —— 票的头部字段、认领、关闭与归档"
    Write-Step "map.md           —— 探索地图：自主探索、Journey、质量闸门"
    Write-Step "triage-labels.md —— 普通工单分类标签 + 状态角色 + 状态位回退"
    Write-Step "domain.md        —— 单上下文布局（GLOSSARY.md + docs/adr/）"
    foreach ($rel in @('docs/agents/issue-tracker.md', 'docs/agents/map.md', 'docs/agents/triage-labels.md', 'docs/agents/domain.md')) {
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
        "-m", "- AGENTS.md: 探索地图与自主探索触发 + 三条工作规则 + 约定指针",
        "-m", "- docs/agents: issue-tracker、map、triage-labels(含开关状态位回退)、domain",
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
