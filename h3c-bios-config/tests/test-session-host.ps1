# tests/test-session-host.ps1
# 常驻 worker（scripts/Session-Host.ps1）协议回放测试。
#
# 测试进程扮演 GUI 侧：先建 NamedPipeServerStream 服务端，再用 -SessionPipe <裸名> 拉起
# Session-Host.ps1 子进程（客户端），然后按 JSON Lines 协议逐条发请求、读进度事件与响应。
# host 侧是真实加载（lib + 三个入口脚本各一次 + 假设备），因此这里验的是端到端的会话复用、
# 错误码与进程生命周期，而不是 mock 出来的替身。
#
# 覆盖 17 个场景（末尾汇总打印「通过 N / 失败 M」）：
#   1  正常三连发（会话复用：login:redfish 只打一次）
#   2  进度事件透传（stage/timer 事件 + progress.jsonl 仍然生成）
#   3  会话复用（同一 Base+User 不重复登录）
#   4  非法请求（EBADJSON / EMISSINGID / id 与 action 类型不符 / timeoutMs 类型不符与越界）
#   5  未知动作与空闲 cancel（EBADREQ，且 host 不退出）
#   6  取消（请求与 cancel 同一次写入 → 动作 ECANCELED + cancel 自身 OK）
#   7  会话失效（凭据被拒 → EBADSESSION，host 不退出）
#   8  close（应答后 5s 内退出、退出码 0、无 .tmp 残留）
#   9  同名管道重启自愈（含强杀后重新绑定）
#   10 config / snapshot 动词（bios.ListCatalog / bios.Preview / snapshot.Snapshot，
#      含 result.json 业务断言——协议层 ok 看不出会话态被清空）
#   11 动作耗时 > IdleTimeoutMs 后宿主仍常驻（空闲计时从动作结束起算，P1 回归护栏）
#   12 动作期间 close（close 请求自身回 OK，随后退出码 0）
#   13 动作期间的插队消息（id 不匹配的 cancel 不得被吞 / 同 id 重复投递 EBADREQ /
#      复用会话未传 Base（fru/config/snapshot 三族）/ 动作结束后同 id 可复用 /
#      参数绑定失败 → 框架级 EBADREQ）
#   14 缺入口脚本的安装包（该族 EBADREQ，其它族与 close 仍正常，退出码 0）
#   15 超长行整行丢弃（65537 / 70000 / 200000 三档：行尾与越限同块、错块、跨多块）
#   16 静态护栏（三处 Ensure-HdmSession 同语义 / 白名单与 param() 双向对齐且个数固定 /
#      交互门控覆写保留 Position=0 且每次 dot-source 之后重装）
#   17 跨动词族加载不清会话态（fru → bios → fru，business 结论看 result.json）
#
# 结论只在末尾打印「通过 N / 失败 M」，有失败即以退出码 1 结束。

$ErrorActionPreference = 'Stop'
$script:TestDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:TestDir 'test-helpers.ps1')
. (Join-Path $script:TestDir 'Mock-Redfish-Server.ps1')

$script:HostScript = Join-Path (Split-Path -Parent $script:TestDir) 'scripts\Session-Host.ps1'
$script:MockBase = Get-TestMockBase
$script:Passed = 0
$script:Failed = 0

function Check-Equal {
    param($Actual, $Expected, [string]$Name)
    if ("$Actual" -ceq "$Expected") {
        $script:Passed++
        Write-Output ("  [通过] " + $Name)
    } else {
        $script:Failed++
        Write-Output ("  [失败] " + $Name)
        Write-Output ("    实际: {0}" -f $Actual)
        Write-Output ("    期望: {0}" -f $Expected)
    }
}

function Check-True {
    param([bool]$Condition, [string]$Name)
    Check-Equal ([bool]$Condition) $true $Name
}

# 每个用例独占一个临时目录，便于断言「产物只有预期的那几个文件」；
# 建过的目录都登记下来，finally 里统一删掉（不往 %TEMP% 里留垃圾）
$script:TempDirs = New-Object System.Collections.ArrayList
function New-TestDir {
    $dir = Join-Path $env:TEMP ('session-host-case-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $dir -Force
    [void]$script:TempDirs.Add($dir)
    return $dir
}

function New-TestPipeName {
    # 与 C# SessionProtocol.BuildPipeName 同构，但 pid 用测试进程自己的（测试进程扮演 GUI）
    return ('server-tools-ps-' + $PID + '-' + [guid]::NewGuid().ToString('N'))
}

# 起 host：先建同名管道服务端再启动子进程，最后等它连上来（连不上即判失败，避免挂死）
function Start-TestHost {
    # -HostScript 只为场景 14 存在：那里要从「缺入口脚本的副本目录」起宿主，
    # 默认（空串）仍然跑仓库里的 scripts\Session-Host.ps1。
    param([string]$PipeName, [int]$IdleTimeoutMs = 0, [string]$HostScript = '')
    $hostScriptPath = $script:HostScript
    if (-not [string]::IsNullOrWhiteSpace($HostScript)) { $hostScriptPath = $HostScript }
    $server = New-Object System.IO.Pipes.NamedPipeServerStream(
        $PipeName,
        [System.IO.Pipes.PipeDirection]::InOut,
        1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte,
        [System.IO.Pipes.PipeOptions]::Asynchronous)
    # 不用 Start-Process：PowerShell 5.1 里 Start-Process -PassThru 配上 -RedirectStandard* 后，
    # 返回的 Process 读不到 ExitCode（实测恒为 null，无参 WaitForExit 也救不回来），
    # 而「close 后退出码为 0」是宿主的退出契约，必须能断言。自己 new Process 能正常读到。
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -SessionPipe {1}' -f $hostScriptPath, $PipeName
    if ($IdleTimeoutMs -gt 0) { $psi.Arguments += (' -IdleTimeoutMs ' + $IdleTimeoutMs) }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    # 异步抽干 stdout/stderr：不抽的话子进程写满管道缓冲会自己卡住，抽完也方便失败时回看 stderr
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $wait = $server.WaitForConnectionAsync()
    if (-not $wait.Wait(30000)) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        throw ('宿主未在 30s 内连上管道：' + $PipeName)
    }
    # 写端不带 BOM（协议要求纯 UTF-8），读端按 UTF-8 解码
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    return [pscustomobject]@{
        Server   = $server
        Reader   = (New-Object System.IO.StreamReader($server, $utf8))
        Writer   = (New-Object System.IO.StreamWriter($server, $utf8))
        Proc     = $proc
        OutTask  = $outTask
        ErrTask  = $errTask
        PipeName = $PipeName
    }
}

function Send-HostLine {
    param($Session, [string]$Line)
    $Session.Writer.Write($Line + "`n")
    $Session.Writer.Flush()
}

function Send-HostRequest {
    # 参数名不能叫 $Args：$Args 是 PowerShell 自动变量，声明同名参数后取到的是「未绑定参数数组」，
    # 结果是 args 恒被序列化成 []，宿主侧报 EBADREQ（踩过一次）。
    param($Session, [string]$Id, [string]$Action, $ArgObject = $null, [int]$TimeoutMs = 0)
    $msg = [ordered]@{ id = $Id; action = $Action }
    if ($null -ne $ArgObject) { $msg['args'] = $ArgObject }
    if ($TimeoutMs -gt 0) { $msg['timeoutMs'] = $TimeoutMs }
    Send-HostLine -Session $Session -Line ($msg | ConvertTo-Json -Compress -Depth 8)
}

# 读一行（带超时）：管道同步 Read 不认 ReadTimeout，只能靠 ReadLineAsync + Wait
function Read-HostLine {
    param($Session, [int]$TimeoutMs = 60000)
    $task = $Session.Reader.ReadLineAsync()
    if (-not $task.Wait($TimeoutMs)) { throw ('等待宿主消息超时（{0}ms）' -f $TimeoutMs) }
    return $task.Result
}

# 读到响应用止，中间的 stage/timer 事件收集起来返回（响应必定是最后一条，协议保证不先响应后进度）
function Receive-HostReply {
    param($Session, [int]$TimeoutMs = 60000)
    $events = New-Object System.Collections.ArrayList
    while ($true) {
        $line = Read-HostLine -Session $Session -TimeoutMs $TimeoutMs
        if ($null -eq $line) { throw '管道已关闭：预期还有一条响应' }
        $obj = $line | ConvertFrom-Json
        if ($null -ne $obj.PSObject.Properties['type']) { [void]$events.Add($obj); continue }
        return [pscustomobject]@{ Reply = $obj; Events = $events }
    }
}

function Stop-TestHost {
    param($Session)
    if ($null -eq $Session) { return }
    try { $Session.Writer.Dispose() } catch { }
    try { $Session.Reader.Dispose() } catch { }
    try { $Session.Server.Dispose() } catch { }
    try {
        if ($null -ne $Session.Proc -and -not $Session.Proc.HasExited) {
            Stop-Process -Id $Session.Proc.Id -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

# login:redfish 计数：Connect-HDM 每次真正建 Redfish 会话都会往计时日志写一行 |login:redfish|
function Get-LoginRedfishCount {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    return @([IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8) | Where-Object { $_ -match '\|login:redfish\|' }).Count
}

function Get-StderrTail {
    param($Session)
    try {
        if ($null -eq $Session -or $null -eq $Session.ErrTask) { return '' }
        # 进程还没退出时读流会阻塞，失败诊断只需尽力而为
        if (-not $Session.ErrTask.IsCompleted) { return '' }
        return ([string]$Session.ErrTask.Result).Trim()
    } catch { return '' }
}

$session = $null
$timingLog = Join-Path $env:TEMP ('session-host-timing-' + [guid]::NewGuid().ToString('N') + '.log')
$startedAt = Get-Date

try {
    Start-Mock -AuthMode Basic
    # 计时日志是「会话复用」的唯一客观证据：host 子进程继承下面两个环境变量
    $env:H3C_TIMING = '1'
    $env:H3C_TIMING_LOG = $timingLog

    $fruArgs = @{ Base = $script:MockBase; User = 'admin'; Pass = 'admin' }

    # ---- 场景 1：正常三连发 + 会话复用 ----
    Write-Output '== 场景 1：正常三连发（会话复用，login:redfish 只打一次）'
    $session = Start-TestHost -PipeName (New-TestPipeName)
    Check-True (-not $session.Proc.HasExited) '宿主已启动并连上管道'

    $out1 = New-TestDir
    $a1 = $fruArgs.Clone(); $a1['OutDir'] = $out1
    Send-HostRequest -Session $session -Id 'req1' -Action 'fru.Show' -ArgObject $a1
    $r1 = Receive-HostReply -Session $session
    Check-Equal $r1.Reply.id 'req1' '响应 id 与请求一致'
    Check-True ([bool]$r1.Reply.ok) 'fru.Show 协议层成功（ok=true）'
    Check-Equal $r1.Reply.code 'OK' '成功时 code=OK'
    Check-Equal $r1.Reply.error $null '成功时 error 为空（失败信息就靠这条定位）'
    $expectPath = [IO.Path]::GetFullPath((Join-Path $out1 'result.json'))
    Check-Equal $r1.Reply.resultPath $expectPath 'resultPath 指向 <OutDir>\result.json'
    Check-True (Test-Path -LiteralPath $expectPath) 'result.json 已生成'
    $res1 = ''
    if (Test-Path -LiteralPath $expectPath) { $res1 = [IO.File]::ReadAllText($expectPath, [System.Text.Encoding]::UTF8) }
    Check-True ($res1 -match '"success"\s*:\s*true') 'result.json 业务结论为成功'

    Send-HostRequest -Session $session -Id 'req2' -Action 'fru.List' -ArgObject $fruArgs
    $r2 = Receive-HostReply -Session $session
    Check-True ([bool]$r2.Reply.ok) 'fru.List 协议层成功'
    Check-Equal $r2.Reply.code 'OK' 'fru.List 响应码为 OK'

    Send-HostRequest -Session $session -Id 'req3' -Action 'fru.Show' -ArgObject $fruArgs
    $r3 = Receive-HostReply -Session $session
    Check-True ([bool]$r3.Reply.ok) '第三次 fru.Show 协议层成功'
    Check-True ($null -eq $r3.Reply.resultPath) '无 OutDir 时 resultPath 为空'

    # ---- 场景 2：进度事件透传 ----
    Write-Output '== 场景 2：进度事件透传（stage 事件 + progress.jsonl 原有行为不变）'
    $stageEvents = @($r1.Events | Where-Object { $_.type -eq 'stage' })
    Check-True ($stageEvents.Count -ge 1) '收到至少一条 stage 进度事件'
    Check-True (@($stageEvents | Where-Object { $_.stage -eq 'connect' }).Count -ge 1) '进度事件里包含 connect 阶段'
    Check-True (@($stageEvents | Where-Object { $_.id -eq 'req1' }).Count -ge 1) '进度事件 id 与所属请求一致'
    Check-True (@($r1.Events | Where-Object { $_.type -eq 'timer' }).Count -ge 1) '收到至少一条 timer 进度事件'
    $progFile = Join-Path $out1 'progress.jsonl'
    Check-True (Test-Path -LiteralPath $progFile) 'progress.jsonl 仍然按原样生成'
    $progText = ''
    if (Test-Path -LiteralPath $progFile) { $progText = [IO.File]::ReadAllText($progFile, [System.Text.Encoding]::UTF8) }
    Check-True ($progText -match '"stage"\s*:\s*"connect"') 'progress.jsonl 首个阶段仍是 connect'

    # ---- 场景 3：会话复用 ----
    Write-Output '== 场景 3：会话复用（同一 Base+User 不再重复登录）'
    Check-True (-not $session.Proc.HasExited) '三次动作后宿主进程仍存活'
    Check-Equal (Get-LoginRedfishCount -Path $timingLog) 1 '三次动作只登录了一次（login:redfish 计数为 1）'

    # ---- 场景 4：非法行 ----
    Write-Output '== 场景 4：非法请求（EBADJSON / EMISSINGID / EBADREQ）'
    Send-HostLine -Session $session -Line 'not-a-json-line'
    $bad1 = Receive-HostReply -Session $session
    Check-Equal $bad1.Reply.code 'EBADJSON' '非 JSON 行回 EBADJSON'
    Send-HostLine -Session $session -Line '{"action":"fru.Show"}'
    $bad2 = Receive-HostReply -Session $session
    Check-Equal $bad2.Reply.code 'EMISSINGID' '缺 id 回 EMISSINGID'
    Send-HostLine -Session $session -Line '{"id":"bad id","action":"fru.Show"}'
    $bad3 = Receive-HostReply -Session $session
    Check-Equal $bad3.Reply.code 'EMISSINGID' 'id 含非法字符回 EMISSINGID'
    Send-HostRequest -Session $session -Id 'req4' -Action 'fru.Show' -ArgObject $fruArgs -TimeoutMs 99999999
    $bad4 = Receive-HostReply -Session $session
    Check-Equal $bad4.Reply.code 'EBADREQ' 'timeoutMs 越界回 EBADREQ'
    # 类型不符是「字段类型与协议不符」→ EBADJSON（不是 EBADREQ）
    Send-HostLine -Session $session -Line '{"id":"req4b","action":"fru.Show","timeoutMs":"abc"}'
    $bad5 = Receive-HostReply -Session $session
    Check-Equal $bad5.Reply.code 'EBADJSON' 'timeoutMs 非整数回 EBADJSON'
    # id / action 也必须「先判类型再取值」：强转会把 {"id":123} 当成合法 id 继续执行
    Send-HostLine -Session $session -Line '{"id":123,"action":"fru.Show"}'
    $bad6 = Receive-HostReply -Session $session
    Check-Equal $bad6.Reply.code 'EMISSINGID' 'id 不是字符串回 EMISSINGID'
    Send-HostLine -Session $session -Line '{"id":"req4c","action":123}'
    $bad7 = Receive-HostReply -Session $session
    Check-Equal $bad7.Reply.code 'EBADJSON' 'action 不是字符串回 EBADJSON'
    # 字符串数字与浮点都不算「整数毫秒」（60000.5 不能被静默截断成 60000）
    Send-HostLine -Session $session -Line '{"id":"req4d","action":"fru.Show","timeoutMs":"60000"}'
    $bad8 = Receive-HostReply -Session $session
    Check-Equal $bad8.Reply.code 'EBADJSON' 'timeoutMs 为字符串数字回 EBADJSON'
    Send-HostLine -Session $session -Line '{"id":"req4e","action":"fru.Show","timeoutMs":60000.5}'
    $bad9 = Receive-HostReply -Session $session
    Check-Equal $bad9.Reply.code 'EBADJSON' 'timeoutMs 为浮点回 EBADJSON'
    # 仅 BOM / 空行 / 纯空白 → EEMPTY（不能静默丢弃，GUI 侧要能看出「这条没被执行」）
    Send-HostLine -Session $session -Line ([string][char]0xFEFF)
    $empty1 = Receive-HostReply -Session $session
    Check-Equal $empty1.Reply.code 'EEMPTY' '仅 BOM 的行回 EEMPTY'
    Send-HostLine -Session $session -Line '   '
    $empty2 = Receive-HostReply -Session $session
    Check-Equal $empty2.Reply.code 'EEMPTY' '纯空白行回 EEMPTY'

    # ---- 场景 5：未知动作 / 空闲 cancel ----
    Write-Output '== 场景 5：未知动作与空闲 cancel（EBADREQ，且 host 不退出）'
    Send-HostRequest -Session $session -Id 'req5' -Action 'nope.Nope' -ArgObject $null
    $unknown = Receive-HostReply -Session $session
    Check-Equal $unknown.Reply.code 'EBADREQ' '未知动作回 EBADREQ'
    Send-HostRequest -Session $session -Id 'req5b' -Action 'cancel' -ArgObject $null
    $idleCancel = Receive-HostReply -Session $session
    Check-Equal $idleCancel.Reply.code 'EBADREQ' '空闲时的 cancel 回 EBADREQ'
    Check-True (-not $session.Proc.HasExited) '非法请求后宿主进程仍存活'
    Send-HostRequest -Session $session -Id 'req5c' -Action 'fru.Show' -ArgObject $fruArgs
    $afterBad = Receive-HostReply -Session $session
    Check-True ([bool]$afterBad.Reply.ok) '非法请求之后仍能正常执行动作'

    # ---- 场景 6：取消 ----
    Write-Output '== 场景 6：取消（请求与 cancel 一次写入 → ECANCELED）'
    $out6 = New-TestDir
    $a6 = $fruArgs.Clone(); $a6['OutDir'] = $out6
    $req6 = (@{ id = 'req6'; action = 'fru.Show'; args = $a6 } | ConvertTo-Json -Compress -Depth 8)
    $can6 = (@{ id = 'req6'; action = 'cancel' } | ConvertTo-Json -Compress -Depth 8)
    # 两行一次写入：同一次读把请求与 cancel 一起收下，cancel 留在队列里由安全边界取走，
    # 这样不依赖「动作跑多久」，不会因为设备快而偶发失败。
    Send-HostLine -Session $session -Line ($req6 + "`n" + $can6)
    $r6 = Receive-HostReply -Session $session
    Check-Equal $r6.Reply.code 'ECANCELED' '取消后的应答码为 ECANCELED'
    Check-True (-not [bool]$r6.Reply.ok) '取消时 ok=false'
    # cancel 请求自身也要有一条响应（ok=true，只表示「已受理」）——一条请求恰好一条响应
    $r6c = Receive-HostReply -Session $session -TimeoutMs 30000
    Check-Equal $r6c.Reply.id 'req6' 'cancel 自身响应复用被取消动作的 id'
    Check-Equal $r6c.Reply.code 'OK' 'cancel 自身回 OK（仅表示已受理）'
    Check-True ([bool]$r6c.Reply.ok) 'cancel 自身响应 ok=true'
    Check-True (-not $session.Proc.HasExited) '取消后宿主进程仍存活（可直接复用）'
    Send-HostRequest -Session $session -Id 'req6b' -Action 'fru.Show' -ArgObject $fruArgs
    $afterCancel = Receive-HostReply -Session $session
    Check-True ([bool]$afterCancel.Reply.ok) '取消之后仍能正常执行动作'

    # ---- 场景 7：会话失效 ----
    Write-Output '== 场景 7：会话失效（登录无法建立 → EBADSESSION，host 不退出）'
    # mock 无法模拟「已发 token 后来过期」，也无法让 Basic 模式拒绝错口令（Basic 模式对任何凭据都放行，
    # 只有 -ProtectedAuthRequired 才校验，而它会让 /api/* 网页会话链路 401，影响 FRU 其它用例）。
    # 所以这里用「换成一个没有服务在听的 Base」来构造「登录建立不起来」这一等价场景：
    # 动作失败 → 判会话不可信 → 清会话标记并重登一次 → 仍失败 → EBADSESSION。
    $badArgs = $fruArgs.Clone()
    $badArgs['Base'] = 'http://127.0.0.1:1'
    $out7 = New-TestDir
    $badArgs['OutDir'] = $out7
    Send-HostRequest -Session $session -Id 'req7' -Action 'fru.Show' -ArgObject $badArgs
    $r7 = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r7.Reply.code 'EBADSESSION' '会话不可用回 EBADSESSION（GUI 应冷启动）'
    Check-True (-not [bool]$r7.Reply.ok) '会话失效时 ok=false'
    Check-True (-not $session.Proc.HasExited) '会话失效后宿主进程仍存活'
    # 一次 EBADSESSION 只针对那一条请求，不能污染宿主：回到可用的 Base 应恢复服务（自动重登）
    Send-HostRequest -Session $session -Id 'req7b' -Action 'fru.Show' -ArgObject $fruArgs
    $r7b = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r7b.Reply.code 'OK' '会话失效后重新登录可继续服务'

    # ---- 场景 8：close ----
    Write-Output '== 场景 8：close（应答后自行退出）'
    Send-HostRequest -Session $session -Id 'req8' -Action 'close' -ArgObject $null
    $r8 = Receive-HostReply -Session $session
    Check-True ([bool]$r8.Reply.ok) 'close 应答 ok=true'
    $exited = $session.Proc.WaitForExit(5000)
    Check-True $exited 'close 后 5s 内进程退出'
    # 无参 WaitForExit 才会等输出流收尾；只给超时的重载不等收尾（ExitCode 仍能读，但流可能没读完）
    $session.Proc.WaitForExit()
    Check-Equal ([string]$session.Proc.ExitCode) '0' '宿主退出码为 0'
    Check-True ([string]$session.ErrTask.Result -eq '') '宿主退出时 stderr 为空（没有未处理异常）'
    $leftovers = @(Get-ChildItem -LiteralPath $out1 -Filter '*.tmp' -File -ErrorAction SilentlyContinue)
    Check-True ($leftovers.Count -eq 0) 'OutDir 下没有 .tmp 残留'
    $pipeName = $session.PipeName
    Stop-TestHost -Session $session
    $session = $null

    # ---- 场景 9：同名管道重启自愈 ----
    Write-Output '== 场景 9：同名管道重启自愈'
    $session = Start-TestHost -PipeName $pipeName
    Check-True (-not $session.Proc.HasExited) '同名管道上成功起了新宿主'
    Send-HostRequest -Session $session -Id 'req9' -Action 'fru.Show' -ArgObject $fruArgs
    $r9 = Receive-HostReply -Session $session
    Check-True ([bool]$r9.Reply.ok) '同名管道重启后仍能正常执行动作'
    Check-Equal $r9.Reply.code 'OK' '同名管道重启后响应码为 OK'

    # 顺手验一次「进程被强杀后管道能释放」：杀掉宿主，再用同名管道起一个
    Stop-Process -Id $session.Proc.Id -Force -ErrorAction SilentlyContinue
    $null = $session.Proc.WaitForExit(5000)
    Stop-TestHost -Session $session
    $session = $null
    $session = Start-TestHost -PipeName $pipeName
    Check-True (-not $session.Proc.HasExited) '宿主被强杀后同名管道仍可重新绑定'

    # ---- 场景 10：config / snapshot 动词 ----
    Write-Output '== 场景 10：config / snapshot 动词（bios.ListCatalog / bios.Preview / snapshot.Snapshot）'
    Send-HostRequest -Session $session -Id 'req10a' -Action 'bios.ListCatalog' -ArgObject $fruArgs
    $r10a = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-True ([bool]$r10a.Reply.ok) 'bios.ListCatalog 协议层成功（ok=true，列表不需要额外 Action）'
    Check-Equal $r10a.Reply.code 'OK' 'bios.ListCatalog 响应码为 OK'
    $out10 = New-TestDir
    $a10 = $fruArgs.Clone(); $a10['OutDir'] = $out10
    Send-HostRequest -Session $session -Id 'req10b' -Action 'bios.Preview' -ArgObject $a10
    $r10b = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-True ([bool]$r10b.Reply.ok) 'bios.Preview 协议层成功'
    Check-Equal $r10b.Reply.code 'OK' 'bios.Preview 响应码为 OK'
    # 业务结论只能看 result.json：协议层 ok=true 只代表「动作跑完并有响应」。
    # 跨动词族加载把 lib 的 $script:Base 清成空串时，HTTP 全部打向相对 URL，协议层依然是 ok=true，
    # 只有 result.json 的 success 才能看出业务失败（这一层盲区曾经掩盖过 P1）。
    $res10b = ''
    $path10b = [string]$r10b.Reply.resultPath
    if (Test-Path -LiteralPath $path10b) { $res10b = [IO.File]::ReadAllText($path10b, [System.Text.Encoding]::UTF8) }
    Check-True ($res10b -match '"success"\s*:\s*true') 'bios.Preview 的 result.json 业务结论为成功（跨族加载没清空会话态）'
    # ListCatalog 是独立 switch 且在白名单里：Fixed 里不锁 false 的话 GUI 传 true 就能把 Preview
    # 悄悄变成「只列目录」。这里显式传 true，断言 Preview 的行为没有被切走。
    $a10c = $fruArgs.Clone(); $a10c['OutDir'] = (New-TestDir); $a10c['ListCatalog'] = $true
    Send-HostRequest -Session $session -Id 'req10c' -Action 'bios.Preview' -ArgObject $a10c
    $r10c = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r10c.Reply.code 'OK' 'bios.Preview 传 listCatalog=true 仍可执行（被 Fixed 覆盖）'
    $res10c = ''
    $path10c = [string]$r10c.Reply.resultPath
    if (Test-Path -LiteralPath $path10c) { $res10c = [IO.File]::ReadAllText($path10c, [System.Text.Encoding]::UTF8) }
    Check-True ($res10c -notmatch '"listCatalog"') 'bios.Preview 的 result.json 不含 listCatalog（未被切到目录分支）'
    $a10d = $fruArgs.Clone(); $a10d['OutDir'] = (New-TestDir)
    Send-HostRequest -Session $session -Id 'req10d' -Action 'snapshot.Snapshot' -ArgObject $a10d
    $r10d = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-True ([bool]$r10d.Reply.ok) 'snapshot.Snapshot 协议层成功'
    Check-Equal $r10d.Reply.code 'OK' 'snapshot.Snapshot 响应码为 OK'
    # 这条是 snapshot 族首次加载后的第一个动作：加载 H3C-Bios-Snapshot.ps1 时 param 默认值会把
    # $script:Base 清空，所以必须看 result.json 的业务结论（协议层看不出来）
    $res10d = ''
    $path10d = [string]$r10d.Reply.resultPath
    if (Test-Path -LiteralPath $path10d) { $res10d = [IO.File]::ReadAllText($path10d, [System.Text.Encoding]::UTF8) }
    Check-True ($res10d -match '"success"\s*:\s*true') 'snapshot.Snapshot 的 result.json 业务结论为成功（跨族加载没清空会话态）'

    # ---- 场景 11：动作耗时 > IdleTimeoutMs 后宿主仍常驻 ----
    Write-Output '== 场景 11：动作耗时 > IdleTimeoutMs 后宿主仍常驻（空闲计时从动作结束起算）'
    # mock 每个响应延迟 400ms：一次 fru.Show 要发多条请求，整体远超 -IdleTimeoutMs 2000。
    # 若空闲计时只在动作开始刷新一次，应答发出后主循环会立刻判空闲 break，GUI 却以为会话还活着。
    Stop-TestHost -Session $session
    $session = $null
    Start-Mock -AuthMode Basic -DelayMs 400
    $session = Start-TestHost -PipeName (New-TestPipeName) -IdleTimeoutMs 2000
    $slowStartedAt = Get-Date
    Send-HostRequest -Session $session -Id 'req11' -Action 'fru.Show' -ArgObject $fruArgs
    $r11 = Receive-HostReply -Session $session -TimeoutMs 120000
    $slowSec = [int]((Get-Date) - $slowStartedAt).TotalSeconds
    Check-Equal $r11.Reply.code 'OK' '长动作（> IdleTimeoutMs）正常应答'
    Check-True ($slowSec -ge 2) ('动作确实超过空闲超时（实测 {0}s ≥ 2s）' -f $slowSec)
    # 应答之后稍等（远小于 IdleTimeoutMs）再看进程：修好之前这里进程已经退出
    Start-Sleep -Milliseconds 600
    Check-True (-not $session.Proc.HasExited) '动作耗时 > IdleTimeoutMs 后宿主仍常驻'
    Send-HostRequest -Session $session -Id 'req11b' -Action 'fru.List' -ArgObject $fruArgs
    $r11b = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r11b.Reply.code 'OK' '常驻宿主还能继续执行动作'

    # ---- 场景 12：动作期间 close ----
    Write-Output '== 场景 12：动作期间 close（close 自身回 OK，随后退出码 0）'
    Send-HostRequest -Session $session -Id 'req12' -Action 'fru.Show' -ArgObject $fruArgs
    Start-Sleep -Milliseconds 1000   # 长动作还在跑（mock 每个响应 400ms，fru.Show 整体约 10s）
    Send-HostRequest -Session $session -Id 'req12close' -Action 'close' -ArgObject $null
    $r12a = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r12a.Reply.id 'req12' '动作先应答（id=req12）'
    Check-Equal $r12a.Reply.code 'ECANCELED' '动作期间收到 close → 动作回 ECANCELED'
    $r12b = Receive-HostReply -Session $session -TimeoutMs 30000
    Check-Equal $r12b.Reply.id 'req12close' 'close 请求自身也收到响应（不被静默丢弃）'
    Check-True ([bool]$r12b.Reply.ok) 'close 自身应答 ok=true'
    Check-True ($session.Proc.WaitForExit(5000)) 'close 后 5s 内进程退出'
    $session.Proc.WaitForExit()
    Check-Equal ([string]$session.Proc.ExitCode) '0' '动作期间 close 的退出码为 0'

    # ---- 场景 13：动作期间的插队消息 ----
    Write-Output '== 场景 13：动作期间的插队消息（不匹配的 cancel / 同 id 重复投递 / 未传 Base / 绑定失败）'
    Stop-TestHost -Session $session
    $session = $null
    $session = Start-TestHost -PipeName (New-TestPipeName)
    $out13 = New-TestDir
    $a13 = $fruArgs.Clone(); $a13['OutDir'] = $out13
    Send-HostRequest -Session $session -Id 'req13a' -Action 'fru.Show' -ArgObject $a13
    Start-Sleep -Milliseconds 1500   # 长动作还在跑（mock 每个响应 400ms，fru.Show 整体约 10s）
    # 两条一次性写入：
    #   ① 与当前动作同 id 的重复动作 —— 必须当场 EBADREQ，绝不能排队到动作结束后再执行一次（写动作就是重复写入）；
    #   ② id 与当前动作不匹配的 cancel —— 必须留在队列里，动作结束后由主循环回一条应答（不许被静默吃掉）。
    $dup13 = (@{ id = 'req13a'; action = 'fru.Show'; args = $a13 } | ConvertTo-Json -Compress -Depth 8)
    $mis13 = (@{ id = 'req13x'; action = 'cancel' } | ConvertTo-Json -Compress -Depth 8)
    Send-HostLine -Session $session -Line ($dup13 + "`n" + $mis13)
    $replies13 = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt 3; $i++) { [void]$replies13.Add((Receive-HostReply -Session $session -TimeoutMs 120000).Reply) }
    $dup13Replies = @($replies13 | Where-Object { $_.id -eq 'req13a' -and $_.code -eq 'EBADREQ' })
    $ok13Replies = @($replies13 | Where-Object { $_.id -eq 'req13a' -and $_.code -eq 'OK' })
    Check-Equal $dup13Replies.Count 1 '同 id 重复投递只回 1 条 EBADREQ'
    Check-True ($dup13Replies.Count -ge 1 -and ([string]$dup13Replies[0].error) -match '已在执行') '重复投递的错误文案点名「已在执行」'
    Check-Equal $ok13Replies.Count 1 '原动作不受影响（仍只有 1 条 OK，没有被重放）'
    $mis13Replies = @($replies13 | Where-Object { $_.id -eq 'req13x' })
    Check-Equal $mis13Replies.Count 1 'id 不匹配的 cancel 最终收到 1 条应答（不被静默丢弃）'
    Check-Equal $mis13Replies[0].code 'EBADREQ' 'id 不匹配的 cancel 回 EBADREQ（此刻没有可取消的动作）'
    Check-True (-not $session.Proc.HasExited) '插队消息处理完宿主仍存活'
    # 复用已有会话时必须显式传 Base：不强转、不沿用上一次连接的主机（写动作会打到错设备）
    $loginsBefore = Get-LoginRedfishCount -Path $timingLog
    Send-HostRequest -Session $session -Id 'req13b' -Action 'fru.Show' -ArgObject @{ User = 'admin'; Pass = 'admin' }
    $r13b = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13b.Reply.code 'EBADREQ' '会话已复用但未传 Base 回 EBADREQ'
    Check-True (([string]$r13b.Reply.error) -match '未传 Base') '未传 Base 的错误文案可动作（点名缺哪个参数）'
    Check-Equal (Get-LoginRedfishCount -Path $timingLog) $loginsBefore '被拒的请求没有触发任何登录（挡在入口脚本之前）'
    # 守卫覆盖所有需要连主机的动词：bios.Apply / snapshot.Restore 这类写动作打错主机比读更危险，
    # 只拦 fru 族等于给写动作留了口子
    Send-HostRequest -Session $session -Id 'req13b2' -Action 'bios.Preview' -ArgObject @{ User = 'admin'; Pass = 'admin' }
    $r13b2 = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13b2.Reply.code 'EBADREQ' 'config 族复用会话但未传 Base 同样回 EBADREQ（守卫不只覆盖 fru）'
    Check-True (([string]$r13b2.Reply.error) -match '未传 Base') 'config 族未传 Base 的文案与 fru 族一致'
    Send-HostRequest -Session $session -Id 'req13b3' -Action 'snapshot.Snapshot' -ArgObject @{ User = 'admin'; Pass = 'admin' }
    $r13b3 = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13b3.Reply.code 'EBADREQ' 'snapshot 族复用会话但未传 Base 同样回 EBADREQ'
    # 不需要连主机的纯本地动词（bios.ListCatalog）不受守卫影响：它没有「打到错主机」的风险
    Send-HostRequest -Session $session -Id 'req13b4' -Action 'bios.ListCatalog' -ArgObject @{ User = 'admin'; Pass = 'admin' }
    $r13b4 = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13b4.Reply.code 'OK' '纯本地的 bios.ListCatalog 不传 Base 也能执行（守卫只拦 NeedsHost 动词）'
    Send-HostRequest -Session $session -Id 'req13c' -Action 'fru.List' -ArgObject $fruArgs
    $r13c = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13c.Reply.code 'OK' '显式传 Base 后仍可正常执行（护栏只针对缺 Base）'
    # 动作结束后同一个 id 可以再用：重复投递的拦截窗口只覆盖「该 id 的动作仍在执行」（设计稿 §6.1）
    Send-HostRequest -Session $session -Id 'req13c' -Action 'fru.List' -ArgObject $fruArgs
    $r13c2 = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13c2.Reply.code 'OK' '上一动作已结束后用同一个 id 再发动作能正常执行（不再判「已在执行」）'
    Check-True (([string]$r13c2.Reply.error) -notmatch '已在执行') '同 id 复用的应答里没有「已在执行」的误导文案'
    # 参数过得了白名单但绑不上 param 类型（DeviceId 是 [int]）：属于「GUI 传错参数」，必须 EBADREQ 而不是 ok=true
    $badType13 = $fruArgs.Clone(); $badType13['DeviceId'] = 'abc'
    Send-HostRequest -Session $session -Id 'req13d' -Action 'fru.Show' -ArgObject $badType13
    $r13d = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r13d.Reply.code 'EBADREQ' '参数绑定失败回 EBADREQ（不能回 ok=true 让 GUI 读旧 result.json）'
    Check-True (([string]$r13d.Reply.error) -match '框架级异常') '绑定失败的 error 标明是框架级异常'
    Check-True (-not [bool]$r13d.Reply.ok) '绑定失败时 ok=false'

    # ---- 场景 14：缺入口脚本的安装包 ----
    Write-Output '== 场景 14：缺入口脚本（该族 EBADREQ，其它族仍可用，close 正常）'
    Stop-TestHost -Session $session
    $session = $null
    $slimRoot = New-TestDir
    # 整目录复制后删掉一个入口脚本：模拟「解压后的安装包少文件」，而不是仓库里真缺文件
    Copy-Item -Path (Join-Path (Split-Path -Parent $script:TestDir) 'scripts') -Destination $slimRoot -Recurse -Force
    $slimScripts = Join-Path $slimRoot 'scripts'
    Remove-Item -LiteralPath (Join-Path $slimScripts 'H3C-Config.ps1') -Force
    $session = Start-TestHost -PipeName (New-TestPipeName) -HostScript (Join-Path $slimScripts 'Session-Host.ps1')
    Check-True (-not $session.Proc.HasExited) '缺入口脚本时宿主仍能起来并连上管道（不会整包挂掉）'
    Send-HostRequest -Session $session -Id 'req14a' -Action 'bios.ListCatalog' -ArgObject $fruArgs
    $r14a = Receive-HostReply -Session $session -TimeoutMs 60000
    Check-Equal $r14a.Reply.code 'EBADREQ' '缺 H3C-Config.ps1 时 bios.* 回 EBADREQ'
    Check-True (([string]$r14a.Reply.error) -match '未包含 H3C-Config\.ps1') '缺失原因点名具体脚本（GUI 能提示换完整包）'
    Send-HostRequest -Session $session -Id 'req14b' -Action 'fru.List' -ArgObject $fruArgs
    $r14b = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r14b.Reply.code 'OK' '同一宿主里 fru.* 不受影响'
    Check-True (-not $session.Proc.HasExited) '缺族的 EBADREQ 之后宿主仍存活'
    Send-HostRequest -Session $session -Id 'req14c' -Action 'close' -ArgObject $null
    $r14c = Receive-HostReply -Session $session -TimeoutMs 30000
    Check-True ([bool]$r14c.Reply.ok) '缺族场景下 close 仍正常应答'
    Check-True ($session.Proc.WaitForExit(5000)) '缺族场景下 close 后 5s 内退出'
    $session.Proc.WaitForExit()
    Check-Equal ([string]$session.Proc.ExitCode) '0' '缺族场景下退出码为 0（不是异常退出）'
    Stop-TestHost -Session $session
    $session = $null

    # ---- 场景 15：超长行整行丢弃 ----
    Write-Output '== 场景 15：超长行整行丢弃（不执行、不多回应答、stderr 留痕；两档边界各由不同分支拦下）'
    $session = Start-TestHost -PipeName (New-TestPipeName)
    $a15 = $fruArgs.Clone()
    $normal15a = (@{ id = 'req15a'; action = 'fru.List'; args = $a15 } | ConvertTo-Json -Compress -Depth 8)
    # 分块边界实测结论（宿主读块 4096 字节，见 Get-PsiLines 注释）：
    #   行长 65537 → 行尾落在「累积刚越过 65536」的那一块里，逐行长度检查拦下（carry 分支看不到这一行，
    #               因为它先把这一块里的 \n 切走了）——这一档是「逐行检查不可删」的实测证据；
    #   行长 70000 / 73727 → 行尾在越限之后才到，carry 分支拦下并进入丢弃模式。
    # 两档行为断言相同（整行丢弃 + 一条 stderr），所以即使平台分块大小变化，用例也不会假失败。
    $big15a = '{"id":"big15a","action":"fru.List","args":{"Base":"' + ('z' * 65483) + '"}}'   # 行长 65537
    Check-Equal $big15a.Length 65537 '边界档用例①的行长确实是 65537（注释里的实测结论不能随拼接漂移）'
    Send-HostLine -Session $session -Line ($big15a + "`n" + $normal15a)
    $r15a = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r15a.Reply.id 'req15a' '超长行之后的第一条应答就来自正常请求（超长行没有回 EBADJSON）'
    Check-Equal $r15a.Reply.code 'OK' '超长行被丢弃后正常请求照常执行'
    # ①b 行长 70000：与「carry 累积超限」错开一块，改由 carry 分支拦下。
    # 填充个数由「目标行长 - 骨架长度」算出来，不手数：手数会跟着 id 长度变化错位（上轮多填了 1 个字符，
    # 65537→70000 这一档就漂到 70001，落在另一侧边界上，用例覆盖的分支就变了）。
    $big15abHead = '{"id":"big15ab","action":"fru.List","args":{"Base":"'
    $big15abTail = '"}}'
    $big15ab = $big15abHead + ('x' * (70000 - $big15abHead.Length - $big15abTail.Length)) + $big15abTail
    Check-Equal $big15ab.Length 70000 '边界档用例①b的行长确实是 70000（骨架加减一就会红，防止覆盖分支漂移）'
    $normal15ab = (@{ id = 'req15ab'; action = 'fru.List'; args = $a15 } | ConvertTo-Json -Compress -Depth 8)
    Send-HostLine -Session $session -Line ($big15ab + "`n" + $normal15ab)
    $r15ab = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r15ab.Reply.id 'req15ab' '70000 字符的超长行被整行丢弃（没有回 EBADJSON）'
    # ② 跨多块仍未见行尾：进入「丢弃到下个 \n」模式，残行尾部不能变成一条 id='' 的新请求
    $big15b = '{"id":"big15b","action":"fru.List","args":{"Base":"' + ('y' * 200000) + '"}}'
    $normal15b = (@{ id = 'req15b'; action = 'fru.List'; args = $a15 } | ConvertTo-Json -Compress -Depth 8)
    Send-HostLine -Session $session -Line ($big15b + "`n" + $normal15b)
    $r15b = Receive-HostReply -Session $session -TimeoutMs 120000
    Check-Equal $r15b.Reply.id 'req15b' '跨块超长行被整行丢弃（残行没有被当成新请求）'
    Send-HostRequest -Session $session -Id 'req15close' -Action 'close' -ArgObject $null
    $r15c = Receive-HostReply -Session $session -TimeoutMs 30000
    Check-True ([bool]$r15c.Reply.ok) '超长行之后 close 仍正常应答'
    Check-True ($session.Proc.WaitForExit(5000)) '超长行之后 close 后 5s 内退出'
    $session.Proc.WaitForExit()
    Check-Equal ([string]$session.Proc.ExitCode) '0' '超长行场景退出码为 0'
    $stderrHits = @((Get-StderrTail -Session $session) -split "`r?`n" | Where-Object { $_ -match '65536' })
    Check-Equal $stderrHits.Count 3 '三条超长行各在 stderr 留了一条记录（含上限 65536），且没有重复记录'
    Stop-TestHost -Session $session
    $session = $null

    # ---- 场景 16：静态护栏 ----
    Write-Output '== 场景 16：静态护栏（Ensure-HdmSession 同语义 / 参数白名单对齐 / 交互门控）'
    $scriptsRoot = Split-Path -Parent $script:HostScript
    $entryByTool = @{ fru = 'H3C-FRU.ps1'; config = 'H3C-Config.ps1'; snapshot = 'H3C-Bios-Snapshot.ps1' }
    $tokens = $null
    $parseErrors = $null
    # host 会依次 dot-source 三份同名 Ensure-HdmSession，后定义的覆盖先定义的：
    # 只要有一份漏维护 $script:HdmSessionReused，FRU 的「复用 + 未传 Base」护栏就静默失效。
    foreach ($tool in @('fru', 'config', 'snapshot')) {
        $entryPath = Join-Path $scriptsRoot $entryByTool[$tool]
        $entryAst = [System.Management.Automation.Language.Parser]::ParseFile($entryPath, [ref]$tokens, [ref]$parseErrors)
        $fn = @($entryAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Ensure-HdmSession' }, $true)) | Select-Object -First 1
        $fnText = ''
        if ($null -ne $fn) { $fnText = $fn.Extent.Text }
        Check-True ($fnText -match '\$script:HdmSessionReused\s*=\s*\$false') ($tool + ' 的 Ensure-HdmSession 先清复用标记')
        Check-True ($fnText -match '\$script:HdmSessionReused\s*=\s*\$true') ($tool + ' 的 Ensure-HdmSession 复用命中时置标记')
    }
    # $script:PsiParamNames 是参数定义的「第二处」：与入口脚本 param() 漂移会让合法参数被判 EBADREQ
    $hostAst = [System.Management.Automation.Language.Parser]::ParseFile($script:HostScript, [ref]$tokens, [ref]$parseErrors)
    $namesAssign = @($hostAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:PsiParamNames' }, $true)) | Select-Object -First 1
    Check-True ($null -ne $namesAssign) '宿主里能找到 $script:PsiParamNames 定义'
    $nameTable = @{}
    if ($null -ne $namesAssign) {
        $hashAst = $namesAssign.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)
        foreach ($kv in $hashAst.KeyValuePairs) {
            $nameTable[[string]$kv.Item1.Value] = @($kv.Item2.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
        }
    }
    # 目标状态是两侧完全相等：白名单缺参数会被 EBADREQ，param() 多参数会被静默过滤掉（GUI 传了也不生效），
    # 两个方向都要挡，并且用个数把「两边同时多/少一个」的漂移也钉住。
    $expectedParamCount = @{ fru = 21; config = 21; snapshot = 17 }
    foreach ($tool in @('fru', 'config', 'snapshot')) {
        $whitelist = @()
        if ($nameTable.ContainsKey($tool)) { $whitelist = @($nameTable[$tool]) }
        Check-True ($whitelist.Count -gt 0) ($tool + ' 的白名单非空')
        $entryPath = Join-Path $scriptsRoot $entryByTool[$tool]
        $entryAst = [System.Management.Automation.Language.Parser]::ParseFile($entryPath, [ref]$tokens, [ref]$parseErrors)
        $paramNames = @($entryAst.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        $missingParams = @($whitelist | Where-Object { $paramNames -notcontains $_ })
        Check-Equal ($missingParams -join ',') '' ($tool + ' 白名单里的参数都能在入口脚本 param() 找到')
        # 反向漂移：param() 里有、白名单里没有 → GUI 传了这个参数会被静默过滤，行为与用户预期不符
        $extraParams = @($paramNames | Where-Object { $whitelist -notcontains $_ })
        Check-Equal ($extraParams -join ',') '' ($tool + ' 入口脚本 param() 的参数都在白名单里（否则 GUI 传了会被静默过滤）')
        Check-Equal $paramNames.Count ([int]$expectedParamCount[$tool]) ($tool + ' 入口脚本 param() 参数个数与约定一致')
        Check-Equal $whitelist.Count ([int]$expectedParamCount[$tool]) ($tool + ' 白名单参数个数与约定一致')
    }
    # 交互门控（不许放宽）：库里存在位置化调用（Read-Host "请输入序号 ..."），丢了 Position=0
    # 提示词会被绑成空串而不报错，异常文案从「不支持交互」变成「用户拒绝」，排查方向全错。
    foreach ($shimName in @('Read-YesNo', 'Read-Host')) {
        $shim = @($hostAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $shimName }, $true)) | Select-Object -First 1
        $shimText = ''
        if ($null -ne $shim) { $shimText = $shim.Extent.Text }
        Check-True ($shimText -match 'Parameter\(Position\s*=\s*0') ($shimName + ' 覆写保留了位置参数（Position=0）')
    }
    # 受控覆盖必须「每次 dot-source 之后重装」：lib（lib:2528 等）与入口脚本都在同一作用域定义同名
    # Read-YesNo/Read-Host，后定义者胜 → 只在开头装一次的话，lib 版会吃掉确认类提示（文案变成
    # 「请通过 args 传 Pass」，对确认提示是误导），且 lib 版命中 $env:H3C_AUTO_YES 时直接返回、不置标志
    # → 继承该环境变量的宿主会把写动作静默自动确认。
    $guardAssign = @($hostAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:PsiInstallInteractionGuards' }, $true)) | Select-Object -First 1
    Check-True ($null -ne $guardAssign) '受控交互覆盖被装在可重复安装的脚本块里'
    $guardText = ''
    if ($null -ne $guardAssign) { $guardText = $guardAssign.Right.Extent.Text }
    Check-True ($guardText -match '\$script:PsiInteractionBlocked\s*=\s*\$true') '受控覆盖仍置 PsiInteractionBlocked（异常路径据此回 EBADREQ）'
    Check-True ($guardText -match 'Read-YesNo' -and $guardText -match 'Read-Host') '受控覆盖同时含 Read-YesNo 与 Read-Host'
    $hostText = [IO.File]::ReadAllText($script:HostScript, [System.Text.Encoding]::UTF8)
    $dotIdx = $hostText.IndexOf('. $scriptPath')
    # 必须从 $dotIdx 往后找：文件里有两处安装（开头一次 + 加载循环 finally 一次），
    # 从头 IndexOf 会命中开头那次，位置必然早于 dot-source，断言恒假（上轮就是这样假失败的）。
    $reIdx = $hostText.IndexOf('. $script:PsiInstallInteractionGuards', $dotIdx)
    Check-True ($dotIdx -ge 0) '宿主仍用 dot-source 加载入口脚本'
    # 删掉加载分支里的重装 → $reIdx 为 -1，这里即红；距离窗口防「往后挪到无关位置」
    Check-True (($reIdx -gt $dotIdx) -and (($reIdx - $dotIdx) -lt 1200)) '加载分支的 finally 里重装受控覆盖（不是只在开头装一次）'

    # ---- 场景 17：跨动词族加载不清会话态（P1 回归）----
    Write-Output '== 场景 17：同一宿主先 fru.Show 再 bios.Preview（跨族 dot-source 不得清空 lib 的会话态）'
    $session = Start-TestHost -PipeName (New-TestPipeName)
    $out17a = New-TestDir
    $a17a = $fruArgs.Clone(); $a17a['OutDir'] = $out17a
    Send-HostRequest -Session $session -Id 'req17a' -Action 'fru.Show' -ArgObject $a17a
    $r17a = Receive-HostReply -Session $session -TimeoutMs 180000
    Check-Equal $r17a.Reply.code 'OK' '同一宿主的第一个动词族（fru.Show）成功'
    $loginsBefore17 = Get-LoginRedfishCount -Path $timingLog
    # 第二个动词族首次加载：入口脚本的 param([string]$Base = '') 与 lib 共享脚本作用域，没有「加载前后
    # 保存/恢复」时这里会把 lib 的 $script:Base 清成空串；随后 Ensure-HdmSession 因为宿主显式传了 Base
    # 就判定「会话已就绪」直接 return（Test-HdmSessionReadyFor 只在入参为空时才回落到 $script:Base），
    # 于是 $url = $script:Base + $Path 变成相对 URL → 业务全失败，而协议层仍然 ok=true。
    # 所以这一条必须看 result.json，不能只看 ok/code。
    $out17b = New-TestDir
    $a17b = $fruArgs.Clone(); $a17b['OutDir'] = $out17b
    Send-HostRequest -Session $session -Id 'req17b' -Action 'bios.Preview' -ArgObject $a17b
    $r17b = Receive-HostReply -Session $session -TimeoutMs 180000
    Check-Equal $r17b.Reply.code 'OK' '第二个动词族（bios.Preview）协议层成功'
    $res17b = ''
    $path17b = [string]$r17b.Reply.resultPath
    if (Test-Path -LiteralPath $path17b) { $res17b = [IO.File]::ReadAllText($path17b, [System.Text.Encoding]::UTF8) }
    Check-True ($res17b -match '"success"\s*:\s*true') 'bios.Preview 的 result.json 业务结论为成功（第二个族的 param 默认值没清空 $script:Base）'
    Check-Equal (Get-LoginRedfishCount -Path $timingLog) $loginsBefore17 '跨族加载后仍复用同一登录态（状态没丢，不必重新登录）'
    # 再回到第一个族：两次跨族加载往返都要保住会话态
    $out17c = New-TestDir
    $a17c = $fruArgs.Clone(); $a17c['OutDir'] = $out17c
    Send-HostRequest -Session $session -Id 'req17c' -Action 'fru.Show' -ArgObject $a17c
    $r17c = Receive-HostReply -Session $session -TimeoutMs 180000
    Check-Equal $r17c.Reply.code 'OK' '第二个族加载后再回第一个族仍协议层成功'
    $res17c = ''
    $path17c = [string]$r17c.Reply.resultPath
    if (Test-Path -LiteralPath $path17c) { $res17c = [IO.File]::ReadAllText($path17c, [System.Text.Encoding]::UTF8) }
    Check-True ($res17c -match '"success"\s*:\s*true') '回到 fru 族后 result.json 业务结论仍为成功（往返都没清会话态）'
    Send-HostRequest -Session $session -Id 'req17close' -Action 'close' -ArgObject $null
    $r17close = Receive-HostReply -Session $session -TimeoutMs 30000
    Check-True ([bool]$r17close.Reply.ok) '跨族场景 close 正常应答'
    Stop-TestHost -Session $session
    $session = $null
} catch {
    $script:Failed++
    Write-Output ('  [异常] ' + $_.Exception.Message)
    $tail = Get-StderrTail -Session $session
    if ($tail) { Write-Output ('  宿主 stderr: ' + $tail) }
} finally {
    Stop-TestHost -Session $session
    try { Stop-Mock } catch { }
    # 清干净本轮自己占用的 %TEMP% 资源：用例目录 + 计时日志 + mock 的状态/日志/重定向文件。
    # 留着会让下一次全量测试读到上一次的残留（run-all.ps1 -Serial 里出现过顺序相关的假失败）。
    foreach ($d in @($script:TempDirs)) {
        try { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
    }
    foreach ($f in @($timingLog, $script:MockStateFile, $script:MockLogFile, $script:MockStdOut, $script:MockStdErr)) {
        if (-not $f) { continue }
        try { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
    }
}

$elapsed = [int]((Get-Date) - $startedAt).TotalSeconds
Write-Output ''
Write-Output ('耗时 {0}s' -f $elapsed)
Write-Output ('通过 {0} / 失败 {1}' -f $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
