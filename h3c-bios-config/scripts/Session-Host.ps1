# 常驻 PowerShell 会话宿主（T4.2）
#
# 为什么需要它：GUI 每次动作都起一个新 powershell + 重新 dot-source lib + 重新登录 HDM，
# 冷启动抖动与重复登录是延迟的主要来源。这里让一个进程活下来，动作之间复用 Redfish 登录态。
#
# 关键约束（踩过坑，别改）：
#   1) lib 全进程只允许 dot-source 一次：它会把自己的 $script:Base/Token/HdmSessionReady 重置为 $null，
#      再加载一次等于把会话态清空。
#   2) 三个入口脚本按动词族惰性 dot-source（该族第一次被用到时才加载），每个也只做一次；
#      host 只调用它们「已经定义好的函数」，不再重复求值脚本。不得改成启动时无条件加载：
#      不同工具的安装包带不同入口脚本，缺一个会让整个宿主起不来（GUI 只能回退冷启动）。
#   3) host 自己的状态变量一律用 Psi 前缀：入口脚本的 param() 会以默认值覆盖同名变量
#      （$Base/$User/$Pass/$Action/$Json/$OutDir/...），用这些名字会被悄悄清掉。
#   4) 写端必须 UTF8Encoding($false)（无 BOM），否则 GUI 侧逐行解码第一条消息就带 BOM。
#
# 协议字段与错误码与 shared\gui\ServerTools.Gui.Core\Session\SessionMessages.cs 逐字对齐
# （schema / 错误码 / 保留动作名见 docs\superpowers\specs\2026-12-17-ps-session-protocol-design.md）。
[CmdletBinding()]
param(
    # 裸管道名（不含 \\.\pipe\ 前缀）：由 GUI 用 SessionProtocol.BuildPipeName 生成，
    # 两侧都不得自行拼前缀，NamedPipeClientStream 构造函数会补。
    [Parameter(Mandatory = $true)][string]$SessionPipe,
    # 空闲超时：这段时间没有新请求就自行退出，避免长期占着登录态与凭据（与 C# 侧常量一致）
    [int]$IdleTimeoutMs = 600000
)

$ErrorActionPreference = 'Stop'
# 输出编码必须是 UTF-8：管道按行传中文时，控制台代码页会污染 Write-Host 的编码设置
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

# ---- 协议常量（与 SessionMessages.cs 的 SessionProtocol / SessionErrorCodes 对齐）----
$script:PsiMaxLineChars = 65536        # 按「字符数」判，不是字节数（全中文时字节数是 3 倍）
$script:PsiMaxTimeoutMs = 1800000      # 30 分钟；必须大于重启轮询上限 900s
$script:PsiUtf8 = New-Object System.Text.UTF8Encoding($false)

# ---- host 状态（Psi 前缀）----
$script:PsiHostLoad = $true            # 入口脚本靠它判断「只定义函数、不执行主流程」
$script:PsiPipe = $null
$script:PsiWriter = $null
$script:PsiBytes = New-Object byte[] 8192
$script:PsiChars = New-Object char[] 8192
$script:PsiDecoder = [System.Text.Encoding]::UTF8.GetDecoder()
$script:PsiCarry = New-Object System.Text.StringBuilder
$script:PsiReadTask = $null
$script:PsiEof = $false
$script:PsiQueue = New-Object System.Collections.ArrayList
$script:PsiCancel = $false             # 本动作已收到 cancel
$script:PsiCancelId = $null            # 本动作 cancel 请求的 id（cancel 自身回 OK，被取消的动作回 ECANCELED）
$script:PsiClose = $false              # 收到 close：应答后退出
$script:PsiCloseIds = New-Object System.Collections.ArrayList   # 动作期间收到的 close id（可能多条，逐条补应答）
$script:PsiLoaded = @{}                # 已经 dot-source 过的脚本名（入口脚本按动词族惰性加载，只有一次）
$script:PsiDiscardLine = $false        # 正在丢弃一条超长行的剩余部分（一直丢到下一个 \n）
$script:PsiRunning = $true
$script:PsiLastActivity = Get-Date
$script:PsiCurrentId = $null
$script:PsiInAction = $false
$script:PsiEventId = $null             # 进度事件用的 id（=当前动作 id）
$script:PsiInteractionBlocked = $false # 本动作内调用过 Read-YesNo/Read-Host（无窗口会话不支持交互）

# 每个工具允许的参数名（大小写不敏感匹配 JSON args 的键）。
# 这张表就是 ps1 侧对 args 的契约：不在表里的键直接判 EBADREQ，避免「GUI 传了但被静默忽略」。
$script:PsiParamNames = @{
    fru = @('Base', 'User', 'Pass', 'PasswordFile', 'Action', 'Set', 'JsonFile', 'DeviceId', 'Force', 'Json',
        'Yes', 'OutDir', 'BackupFile', 'IpmiTool', 'IpmiUser', 'IpmiPass', 'IpmiPort', 'NoIpmi', 'IpmiPreferred',
        'BackupDir', 'RestoreImage')
    config = @('Action', 'ConfigPath', 'Base', 'User', 'Pass', 'PasswordFile', 'Brand', 'MapPath', 'Reboot', 'Yes',
        'Json', 'OutDir', 'BackupPath', 'RebootTimeoutSec', 'TargetPath', 'CatalogPath', 'Items', 'Groups',
        'RiskMax', 'AllowNeedsConfirm', 'ListCatalog')
    snapshot = @('Action', 'Base', 'User', 'Pass', 'PasswordFile', 'SnapshotPath', 'OutDir', 'Json',
        'IncludeNetwork', 'IncludeAccounts', 'AllowIrreversible', 'Reboot', 'RebootTimeoutSec',
        'WriteRetrySleepSec', 'RebootPollIntervalSec', 'Force', 'Yes')
}

# ---- 管道收发 ----

# 发送一条 JSON Lines 消息（-Compress + 显式 \n + Flush：GUI 是按行读的，不 Flush 会一直等）
function Send-PsiMessage {
    param($Message)
    if ($null -eq $script:PsiWriter) { return }
    $json = ConvertTo-Json -InputObject $Message -Depth 6 -Compress
    $script:PsiWriter.Write($json)
    $script:PsiWriter.Write("`n")
    $script:PsiWriter.Flush()
}

# 回响应：一条请求恰好一条响应（ok 只表达协议层成功，业务结论仍看 resultPath）
# ResultPath/ErrorText 故意不加 [string] 类型：加类型会把 null 转成空串，线格式上与协议约定（null）不一致
function Send-PsiResponse {
    param(
        [string]$Id,
        [bool]$Ok,
        [string]$Code = 'OK',
        $ResultPath = $null,
        $ErrorText = $null
    )
    Send-PsiMessage ([ordered]@{
            id         = $Id
            ok         = $Ok
            code       = $Code
            resultPath = $ResultPath
            error      = $ErrorText
        })
}

# 进度事件：一条响应之前可有任意多条（progress.jsonl 仍是权威记录）
function Send-PsiProgress {
    param([string]$Type, [string]$Stage, $Data)
    if ([string]::IsNullOrWhiteSpace($script:PsiEventId)) { return }
    Send-PsiMessage ([ordered]@{
            id    = $script:PsiEventId
            type  = $Type
            stage = $Stage
            data  = $Data
        })
}

# 取消检查钩子：只允许在「安全边界」调用（连接前、连接后、各阶段之间）。
# 这里只做非阻塞读 + 置标志，绝不 throw / Stop-Process：已进入写主机阶段的动作必须跑完。
function Test-PsiCancelRequested {
    if ($script:PsiCancel) { return $true }
    if ($null -eq $script:PsiPipe) { return $false }
    if (-not $script:PsiInAction) { return $false }
    # ① 队列里已经读到的行：GUI 把「动作请求 + cancel」一次性写进管道时，两行在同一次读里一起到齐，
    #    请求被取走后 cancel 还留在队列里，光看管道是看不见的。
    if ($script:PsiQueue.Count -gt 0) {
        $keep = New-Object System.Collections.ArrayList
        foreach ($q in @($script:PsiQueue)) {
            # 只有「已被消化」的行才丢；没消化的（例如 id 对不上当前动作的 cancel）必须留在队列里，
            # 否则会在这里被静默吃掉，GUI 只能等超时（违反一条请求恰好一条响应）。
            if (-not (Handle-PsiInterruptLine -Line ([string]$q))) { [void]$keep.Add([string]$q) }
        }
        $script:PsiQueue.Clear()
        foreach ($k in $keep) { [void]$script:PsiQueue.Add($k) }
        if ($script:PsiCancel) { return $true }
    }
    # ② 管道里新到的字节（GUI 在动作执行期间追加的 cancel）
    foreach ($line in @(Get-PsiLines -WaitMs 0)) {
        if (-not (Handle-PsiInterruptLine -Line $line)) { [void]$script:PsiQueue.Add($line) }
    }
    return [bool]$script:PsiCancel
}

# 动作执行期间的「插队」消息：cancel/close 就地处理（cancel 的 id 必须与当前动作一致）。
# 返回 $true = 这条行已被消化（已应答或已置标志），调用方不得再入队；
# 返回 $false = 与当前动作无关，由调用方排队到动作结束后交给主循环处理。
# 区分「消化 / 未消化」是必需的：只看 action 是不是 cancel 就丢，会让 id 对不上的 cancel 彻底消失。
# 非法 JSON 行只能丢弃：动作期间无法可靠应答一条连 id 都读不出的请求。
function Handle-PsiInterruptLine {
    param([string]$Line)
    if ([string]::IsNullOrWhiteSpace($Line)) { return $true }
    $obj = $null
    try { $obj = ConvertFrom-Json -InputObject $Line -ErrorAction Stop } catch { return $true }
    if ($null -eq $obj) { return $true }
    $act = ''
    if ($null -ne $obj.PSObject.Properties['action']) { $act = [string]$obj.action }
    $id = ''
    if ($null -ne $obj.PSObject.Properties['id']) { $id = [string]$obj.id }
    if ($act -eq 'close') {
        # 逐条记下 close 的 id：动作应答之后由主循环补发各自的应答再退出（可能不止一条）
        [void]$script:PsiCloseIds.Add($id)
        $script:PsiClose = $true
        $script:PsiCancel = $true
        return $true
    }
    if ($act -eq 'cancel') {
        if ($id -eq [string]$script:PsiCurrentId) {
            $script:PsiCancel = $true
            $script:PsiCancelId = $id
            return $true
        }
        return $false
    }
    # 与当前动作同 id 的重复投递：入队等于动作结束后再执行一次（写动作就是重复写入），必须挡在入队之前
    if (-not [string]::IsNullOrWhiteSpace($id) -and $id -eq [string]$script:PsiCurrentId) {
        Send-PsiResponse -Id $id -Ok $false -Code 'EBADREQ' -ErrorText '同一 id 的动作请求已在执行，拒绝重复投递'
        return $true
    }
    return $false
}

# 非阻塞/短等待读取管道里的完整行。
# 用 ReadAsync + Wait 分片等待：NamedPipeClientStream 的同步 Read 不认 ReadTimeout，
# 直接同步读会让「空闲超时」与「动作中收 cancel」都没法实现。
function Get-PsiLines {
    param([int]$WaitMs = 0)
    $lines = New-Object System.Collections.ArrayList
    if ($script:PsiEof) { return $lines }
    $deadline = (Get-Date).AddMilliseconds($WaitMs)
    while ($true) {
        if ($null -eq $script:PsiReadTask) {
            try {
                $script:PsiReadTask = $script:PsiPipe.ReadAsync($script:PsiBytes, 0, $script:PsiBytes.Length)
            } catch {
                $script:PsiEof = $true
                return $lines
            }
        }
        $remain = 0
        if ($WaitMs -gt 0) {
            $remain = [int][Math]::Max(0, ($deadline - (Get-Date)).TotalMilliseconds)
        }
        $done = $false
        try { $done = $script:PsiReadTask.Wait($remain) } catch { $done = $true }
        if (-not $done) { return $lines }
        $n = 0
        try { $n = $script:PsiReadTask.Result } catch { $n = 0 }
        $script:PsiReadTask = $null
        if ($n -le 0) { $script:PsiEof = $true; return $lines }
        # Decoder 而不是 GetString：一条中文消息可能跨两次读，按块解码会把多字节字符拆坏。
        # 注：Decoder 没有 GetChars(byte[],int,int) 三参重载（只有返回 char[] 的 Encoding.GetString），
        # 所以必须自己给 char[] 目标缓冲区，用四参重载。
        $cnt = $script:PsiDecoder.GetChars($script:PsiBytes, 0, $n, $script:PsiChars, 0)
        [void]$script:PsiCarry.Append($script:PsiChars, 0, $cnt)
        $text = $script:PsiCarry.ToString()
        # 正在丢超长行：整段丢到下一个 \n 为止，否则残行尾部会被当成一条新行，多回一条 id='' 的 EBADJSON。
        if ($script:PsiDiscardLine) {
            $cut = $text.IndexOf("`n")
            if ($cut -lt 0) {
                [void]$script:PsiCarry.Clear()
                if ($WaitMs -le 0) { return $lines }
                if ((Get-Date) -ge $deadline) { return $lines }
                continue
            }
            $text = $text.Substring($cut + 1)
            $script:PsiDiscardLine = $false
        }
        $idx = $text.IndexOf("`n")
        while ($idx -ge 0) {
            $one = $text.Substring(0, $idx)
            $text = $text.Substring($idx + 1)
            $one = $one.TrimEnd("`r")
            # 完整行也要按字符数挡一次：实测管道每次读到手的是 4096 字节（不是 PsiBytes 的 8192），
            # 所以「行尾恰好与累积越限落在同一块」是真实存在的一档（行长 65537 实测走这里，carry 分支
            # 看不到这一行）——少了这道检查，超长行会被原样交给主循环执行。丢弃同样往 stderr 留一线索。
            if ($one.Length -gt $script:PsiMaxLineChars) {
                try { [Console]::Error.WriteLine(('请求行超过 {0} 个字符，已整行丢弃' -f $script:PsiMaxLineChars)) } catch { }
            } else {
                # 行首 BOM 一律剥掉：某些写端每行都重复写 BOM（§3 容忍规则），留着会让 JSON 解析直接失败。
                # 剥完仍为空（空行 / 纯空白 / 仅 BOM）时由 ConvertFrom-PsiLine 回 EEMPTY。
                if ($one.Length -gt 0 -and $one[0] -eq [char]0xFEFF) { $one = $one.Substring(1) }
                [void]$lines.Add($one)
            }
            $idx = $text.IndexOf("`n")
        }
        [void]$script:PsiCarry.Clear()
        [void]$script:PsiCarry.Append($text)
        # 单行上限按字符数判（与 C# 侧一致）；超长行连同后续残余整行丢弃，避免异常大行拖死读循环。
        # 这一支管的是「一块读完之后还没见到 \n」（实测行长 70000/73727 走这里，逐行分支看不到），
        # 与上面逐行检查互补，二者都不可删。
        # 丢弃时往 stderr 留一行（设计稿 §3）：GUI 只看退出码，没有这行就分不清「对端写超长行」与「对端乱写」。
        if ($script:PsiCarry.Length -gt $script:PsiMaxLineChars) {
            [void]$script:PsiCarry.Clear()
            $script:PsiDiscardLine = $true
            try { [Console]::Error.WriteLine(('请求行超过 {0} 个字符，已整行丢弃' -f $script:PsiMaxLineChars)) } catch { }
        }
        if ($lines.Count -gt 0) { return $lines }
        if ($WaitMs -le 0) { return $lines }
        if ((Get-Date) -ge $deadline) { return $lines }
    }
}

# ---- 请求分派 ----

# 动词 → (要调用的函数, 参数表所属工具, 固定参数)。动词逐字对应设计稿 §2.1，不得改名。
# NeedsHost = 该动作要连主机（决定「已复用会话但没传 Base」要不要拦，见 Invoke-PsiAction）。
function Get-PsiVerbSpec {
    param([string]$Action)
    switch ($Action) {
        'fru.Show' { return @{ Fn = 'Invoke-FruAction'; Tool = 'fru'; Fixed = @{ Action = 'Show' }; ReadOnly = $true; NeedsHost = $true } }
        'fru.Set' { return @{ Fn = 'Invoke-FruAction'; Tool = 'fru'; Fixed = @{ Action = 'Set' }; ReadOnly = $false; NeedsHost = $true } }
        'fru.List' { return @{ Fn = 'Invoke-FruAction'; Tool = 'fru'; Fixed = @{ Action = 'List' }; ReadOnly = $true; NeedsHost = $true } }
        # bios.Preview/bios.Apply 必须显式锁 ListCatalog=$false：它是独立 switch 且在白名单里，
        # 不锁的话 GUI 传 listCatalog=true 就能把 Preview 变成「只列目录」而 GUI 以为改了配置。
        'bios.Preview' { return @{ Fn = 'Invoke-ConfigAction'; Tool = 'config'; Fixed = @{ Action = 'Preview'; ListCatalog = $false }; ReadOnly = $true; NeedsHost = $true } }
        'bios.Apply' { return @{ Fn = 'Invoke-ConfigAction'; Tool = 'config'; Fixed = @{ Action = 'Apply'; ListCatalog = $false }; ReadOnly = $false; NeedsHost = $true } }
        # Action 给显式缺省值（与 param 默认一致）：走目录分支不读 Action，但固定参数表必须字段自洽
        # ListCatalog 是纯本地动作（只读配置目录、不连主机），因此不参与 Base 守卫：它连会话都不需要
        'bios.ListCatalog' { return @{ Fn = 'Invoke-ConfigAction'; Tool = 'config'; Fixed = @{ Action = 'Preview'; ListCatalog = $true }; ReadOnly = $true; NeedsHost = $false } }
        # snapshot.Snapshot 对设备是只读动作：会话过期后允许宿主自动重试一次
        'snapshot.Snapshot' { return @{ Fn = 'Invoke-BiosSnapshotAction'; Tool = 'snapshot'; Fixed = @{ Action = 'Snapshot' }; ReadOnly = $true; NeedsHost = $true } }
        'snapshot.Restore' { return @{ Fn = 'Invoke-BiosSnapshotAction'; Tool = 'snapshot'; Fixed = @{ Action = 'Restore' }; ReadOnly = $false; NeedsHost = $true } }
        'snapshot.Verify' { return @{ Fn = 'Invoke-BiosSnapshotAction'; Tool = 'snapshot'; Fixed = @{ Action = 'Verify' }; ReadOnly = $true; NeedsHost = $true } }
    }
    return $null
}

# args → splat 表：键名大小写不敏感对应到脚本 param 名；未知键判 EBADREQ（不静默忽略）
# 参数名不能叫 $Args：$Args 是 PowerShell 自动变量，声明同名参数后函数内对它做类型判断会失效。
function ConvertFrom-PsiArgs {
    param([string]$Tool, $ArgObject)
    $ht = @{}
    if ($null -eq $ArgObject) { return $ht }
    # [pscustomobject] 对数组也返回 True（都是 PSObject 包装），因此必须显式排除非对象的 JSON 值
    if ($ArgObject -is [System.Array] -or $ArgObject -is [string] -or $ArgObject -is [ValueType]) {
        throw 'args 必须是 JSON 对象'
    }
    $names = $script:PsiParamNames[$Tool]
    foreach ($p in @($ArgObject.PSObject.Properties)) {
        $hit = @($names | Where-Object { $_ -ieq $p.Name })
        if ($hit.Count -eq 0) { throw ("未知参数 {0}（{1}）" -f $p.Name, $Tool) }
        $ht[$hit[0]] = $p.Value
    }
    return $ht
}

# JSON 数字在 PS 5.1 里反序列化成 Int32/Int64/Double：只有整数才认。
# 浮点（60000.5）/字符串（"60000"）/布尔都算「字段类型与协议不符」→ EBADJSON（设计稿 §2.4），
# 与 C# SessionMessages.cs 的反序列化行为一致；不能用 [int] 强转，那会把浮点静默截断。
function Test-PsiJsonInteger {
    param($Value)
    if ($null -eq $Value) { return $false }
    if ($Value -is [bool] -or $Value -is [double] -or $Value -is [single] -or $Value -is [decimal]) { return $false }
    return ($Value -is [System.ValueType])
}

# 结果文件路径：脚本在 -OutDir 下写 result.json（无 -OutDir 时没有文件产物）
function Get-PsiResultPath {
    param([string]$OutDir)
    if ([string]::IsNullOrWhiteSpace($OutDir)) { return $null }
    $p = Join-Path $OutDir 'result.json'
    if (Test-Path -LiteralPath $p) { return [IO.Path]::GetFullPath($p) }
    return $null
}

# 读 result.json 里的 error 文本（只有脚本自己知道失败原因）
function Get-PsiResultError {
    param([string]$ResultPath)
    if ([string]::IsNullOrWhiteSpace($ResultPath)) { return '' }
    try {
        $doc = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($ResultPath, [System.Text.Encoding]::UTF8)) -ErrorAction Stop
        if ($null -ne $doc.PSObject.Properties['error']) { return [string]$doc.error }
    } catch { }
    return ''
}

# 会话过期/凭据被拒的迹象（用于内部重登一次；同样的话术也出现在「密码错误」上，
# 那种情况最终回 EBADSESSION 正是协议要求：凭据已被主机拒绝 → GUI 冷启动）
function Test-PsiSessionExpiredHint {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    return ($Text -match '401|Unauthorized|未授权|认证失败|会话.{0,4}(过期|失效)|session|登录')
}

# 执行一个动作：统一收口退出码、取消、会话过期与异常，绝不让 host 退出
function Invoke-PsiAction {
    param([string]$Id, [string]$Action, $ArgObject)

    $spec = Get-PsiVerbSpec -Action $Action
    if ($null -eq $spec) {
        Send-PsiResponse -Id $Id -Ok $false -Code 'EBADREQ' -ErrorText ("未知动作：{0}" -f $Action)
        return
    }
    # 同一 id 的重复投递只在「该 id 的动作仍在执行」这一窗口内拦（设计稿 §6.1），由
    # Handle-PsiInterruptLine 就地拒绝——动作结束后 PsiCurrentId 已复位，同一个 id 再来就是一次新请求。
    $ht = @{}
    try {
        $ht = ConvertFrom-PsiArgs -Tool $spec.Tool -ArgObject $ArgObject
    } catch {
        Send-PsiResponse -Id $Id -Ok $false -Code 'EBADREQ' -ErrorText $_.Exception.Message
        return
    }
    foreach ($k in @($spec.Fixed.Keys)) { $ht[$k] = $spec.Fixed[$k] }

    $outDir = ''
    if ($ht.ContainsKey('OutDir')) { $outDir = [string]$ht['OutDir'] }
    $baseArg = ''
    if ($ht.ContainsKey('Base')) { $baseArg = [string]$ht['Base'] }
    $userArg = ''
    if ($ht.ContainsKey('User')) { $userArg = [string]$ht['User'] }
    $passArg = ''
    if ($ht.ContainsKey('Pass')) { $passArg = [string]$ht['Pass'] }

    # 复用已有登录态时 Base 必须显式传：入口脚本在「复用 + 未传 Base」时会回填 $script:Base（上一次连接的主机），
    # 写动作就会打到错的主机上。挡在调用入口脚本之前，才能给出可动作的协议码（EBADREQ），
    # 而不是一条「业务失败」的 result.json；首次动作还没有会话，Base 为空仍按自动发现处理。
    # 覆盖所有 NeedsHost 的动词（不只是 fru 族）：bios.Apply / snapshot.Restore 这类写动作打错主机更危险；
    # 纯本地动作（bios.ListCatalog）不需要会话，因此不拦。
    if ([bool]$spec.NeedsHost -and [string]::IsNullOrWhiteSpace($baseArg) -and $null -ne $script:HdmSessionReady) {
        Send-PsiResponse -Id $Id -Ok $false -Code 'EBADREQ' -ErrorText '常驻会话已复用但未传 Base：必须显式传 Base（不自动沿用上一次连接的主机）'
        return
    }

    $script:PsiCurrentId = $Id
    $script:PsiEventId = $Id
    $script:PsiCancel = $false
    $script:PsiCancelId = $null
    $script:PsiCloseIds = New-Object System.Collections.ArrayList
    $script:PsiInteractionBlocked = $false
    $script:PsiInAction = $true
    $script:PsiLastActivity = Get-Date
    $hadSession = ($null -ne $script:HdmSessionReady)

    $errText = ''
    $resultPath = $null
    # 框架级异常（入口函数根本没跑起来）单独记：这时没有任何业务结论，不能按「动作成功」应答
    $frameworkError = ''
    $frameworkErrorIsBinding = $false
    # 每次动作前清零：入口函数内会再置一次，清零只防「框架级异常打断了入口」时读到上一次的残留码
    $script:PsiActionResult = 0
    # 整段「执行 + 收尾」都包在 try/finally 里：finally 无条件刷新 $script:PsiLastActivity，
    # 让空闲计时从「动作结束」起算。否则动作耗时 ≥ IdleTimeoutMs（重启类动作默认 900s > 空闲 600s）时，
    # 应答刚发出主循环就判空闲退出，而 GUI 仍以为会话存活。所有退出路径（正常/取消/重登/异常）都经此。
    try {
        # 直接 & 调用函数名（不捕获输出）：主流程的 Write-Output（-Json 时的纯 JSON）要继续落到标准输出
        try {
            & $spec.Fn @ht
        } catch {
            # 入口函数内部已有 catch 兜底，能到这里的只有框架级异常（参数绑定失败等）
            $frameworkError = [string]$_.Exception.Message
            $frameworkErrorIsBinding = ($_.Exception -is [System.Management.Automation.ParameterBindingException])
            $errText = $frameworkError
        }

        # 收尾再排一次队：cancel 可能晚于最后一个安全边界到达（动作已经跑完但尚未应答），
        # 此时仍按「已取消」应答，让 GUI 丢弃这次结果，避免「用户点了取消却拿到旧结果」。
        if (-not $script:PsiCancel) { [void](Test-PsiCancelRequested) }
        $script:PsiInAction = $false
        $resultPath = Get-PsiResultPath -OutDir $outDir
        if ([string]::IsNullOrWhiteSpace($errText)) { $errText = Get-PsiResultError -ResultPath $resultPath }

        # cancel 必须先于交互判定：动作期间收到 cancel 时，cancel 自己的应答还没发出去，
        # 若先走交互早退，cancel 就永远拿不到应答（GUI 只能等超时）。
        if ($script:PsiCancel) {
            # 取消：动作结果作废，GUI 会丢弃 resultPath；cancel 请求自身另回 OK（只表示「已受理」），
            # 被取消的动作才是 ECANCELED —— 保证一条请求恰好一条响应。
            $cancelReplyId = $script:PsiCancelId
            $script:PsiCancelId = $null
            Send-PsiResponse -Id $Id -Ok $false -Code 'ECANCELED' -ErrorText '动作已取消'
            if (-not [string]::IsNullOrWhiteSpace($cancelReplyId)) { Send-PsiResponse -Id $cancelReplyId -Ok $true -Code 'OK' }
            return
        }

        # 无窗口会话里调用过 Read-YesNo/Read-Host：入口函数会把异常吞成 actionCode=1 + errorText，
        # 所以命中可能出现在上面的 catch，也可能在正常返回后——统一在这里回 EBADREQ。
        # 不能用 EBADSESSION：与凭据/会话无关，GUI 冷启动重试也不会好，必须由调用方改传 Yes/Force/Pass。
        if ($script:PsiInteractionBlocked) {
            if ([string]::IsNullOrWhiteSpace($errText)) { $errText = '常驻会话不支持交互输入或确认，请通过 args 传 Yes/Force/Pass' }
            Send-PsiResponse -Id $Id -Ok $false -Code 'EBADREQ' -ErrorText $errText
            return
        }

        # 框架级异常：入口函数没跑起来，result.json 可能还是上一次的。
        # 参数绑定失败是「GUI 传的参数与脚本 param() 对不上」→ EBADREQ（改参数就能好）；
        # 其它框架级异常走 EINTERNAL（宿主自身问题，会话保持）。绝不能回 ok=true 让 GUI 去读旧 result.json。
        if (-not [string]::IsNullOrWhiteSpace($frameworkError)) {
            $frameworkCode = 'EINTERNAL'
            if ($frameworkErrorIsBinding) { $frameworkCode = 'EBADREQ' }
            Send-PsiResponse -Id $Id -Ok $false -Code $frameworkCode -ErrorText ("框架级异常：{0}" -f $frameworkError)
            return
        }

        $code = 0
        if ($null -ne $script:PsiActionResult) { $code = [int]$script:PsiActionResult }

        if ($code -ne 0) {
            # 会话是否已不可信：不只看错误话术（FRU 的 result.json 不带 error 字段），
            # 更可靠的判据是库里的复用标记——Connect-HDM 一进入就清标记，登录失败则一直为空。
            $sessionBroken = $false
            if ($hadSession) {
                try { $sessionBroken = -not (Test-HdmSessionReadyFor -Base $baseArg -User $userArg) } catch { $sessionBroken = $false }
            }
            if (-not $sessionBroken) { $sessionBroken = (Test-PsiSessionExpiredHint -Text $errText) }
            if ($sessionBroken) {
                $script:HdmSessionReady = $null
                $reloginOk = $false
                try { Ensure-HdmSession -Base $baseArg -User $userArg -Pass $passArg; $reloginOk = $true } catch { $reloginOk = $false }
                if ($reloginOk -and [bool]$spec.ReadOnly) {
                    # 只对只读动作重试一次：写动作重试可能造成二次写入，交给 GUI 冷启动后由用户决定
                    $script:PsiCancel = $false
                    $script:PsiCancelId = $null
                    $script:PsiInAction = $true
                    $script:PsiActionResult = 0
                    try { & $spec.Fn @ht } catch { $errText = [string]$_.Exception.Message }
                    if (-not $script:PsiCancel) { [void](Test-PsiCancelRequested) }
                    $script:PsiInAction = $false
                    $resultPath = Get-PsiResultPath -OutDir $outDir
                    if ([string]::IsNullOrWhiteSpace($errText)) { $errText = Get-PsiResultError -ResultPath $resultPath }
                    $code = 0
                    if ($null -ne $script:PsiActionResult) { $code = [int]$script:PsiActionResult }
                    if ($script:PsiCancel) {
                        $cancelReplyId = $script:PsiCancelId
                        $script:PsiCancelId = $null
                        Send-PsiResponse -Id $Id -Ok $false -Code 'ECANCELED' -ErrorText '动作已取消'
                        if (-not [string]::IsNullOrWhiteSpace($cancelReplyId)) { Send-PsiResponse -Id $cancelReplyId -Ok $true -Code 'OK' }
                        return
                    }
                }
                if ($code -ne 0) {
                    Send-PsiResponse -Id $Id -Ok $false -Code 'EBADSESSION' -ResultPath $resultPath -ErrorText $errText
                    # 会话已不可信：清标记，下次动作必须重新登录
                    $script:HdmSessionReady = $null
                    return
                }
            }
        }

        # ok 只表达协议层成功；业务结论（code 0/1/2/3）在 result.json 里，由 GUI 自己判定
        Send-PsiResponse -Id $Id -Ok $true -Code 'OK' -ResultPath $resultPath
    } finally {
        # 空闲计时的起点 = 动作结束时刻（覆盖 return / 异常 / 取消等所有退出路径）
        $script:PsiLastActivity = Get-Date
        # 复位当前动作 id：否则动作结束后的同一个 id 一律被判「已在执行」拒掉。
        # 「同 id 重复投递」的拦截窗口就是「该 id 的动作仍在执行」（设计稿 §6.1），
        # 上面 Test-PsiCancelRequested 已经在动作收尾时又排过一轮队，窗口内到达的副本不会漏。
        $script:PsiCurrentId = $null
    }
}

# 主循环收到的一行 → 请求信封（id / action / args / 动词族）。
# 返回 $null 表示这条行已经就地回了错误码，调用方不必再处理。
# 类型判定一律「先判类型再取值」：不能靠 [string]/[int] 强转，那会把 {"id":123}、{"action":123}、
# "timeoutMs":"60000"、60000.5 静默变成合法请求（与 C# SessionMessages.cs 的反序列化行为对齐）。
function ConvertFrom-PsiLine {
    param([string]$Line)
    # 空行 / 纯空白 / 仅 BOM：按 spec §2.4 回 EEMPTY（id 为空，GUI 侧无法关联，只会记日志）
    if ([string]::IsNullOrWhiteSpace($Line)) {
        Send-PsiResponse -Id '' -Ok $false -Code 'EEMPTY' -ErrorText '空行（空行/纯空白/仅 BOM）'
        return $null
    }
    $obj = $null
    try {
        $obj = ConvertFrom-Json -InputObject $Line -ErrorAction Stop
    } catch {
        # id 可能都读不出来，只能回空 id（GUI 会当成无法关联的响应丢掉）
        Send-PsiResponse -Id '' -Ok $false -Code 'EBADJSON' -ErrorText ("请求不是合法 JSON：{0}" -f $_.Exception.Message)
        return $null
    }
    if ($null -eq $obj -or $obj -isnot [pscustomobject]) {
        Send-PsiResponse -Id '' -Ok $false -Code 'EBADJSON' -ErrorText '请求根节点必须是 JSON 对象'
        return $null
    }
    $idValue = $null
    if ($null -ne $obj.PSObject.Properties['id']) { $idValue = $obj.PSObject.Properties['id'].Value }
    if ($idValue -isnot [string] -or $idValue -notmatch '^[A-Za-z0-9_-]{1,64}$') {
        Send-PsiResponse -Id '' -Ok $false -Code 'EMISSINGID' -ErrorText 'id 必须是 1..64 个 [A-Za-z0-9_-] 组成的字符串'
        return $null
    }
    $id = $idValue
    if ($null -eq $obj.PSObject.Properties['action']) {
        Send-PsiResponse -Id $id -Ok $false -Code 'EBADKIND' -ErrorText '缺少 action（无法判别消息种类）'
        return $null
    }
    $actionValue = $obj.PSObject.Properties['action'].Value
    if ($actionValue -isnot [string]) {
        Send-PsiResponse -Id $id -Ok $false -Code 'EBADJSON' -ErrorText 'action 字段类型与协议不符（必须是字符串）'
        return $null
    }
    if ($null -ne $obj.PSObject.Properties['timeoutMs']) {
        $timeoutValue = $obj.PSObject.Properties['timeoutMs'].Value
        if (-not (Test-PsiJsonInteger -Value $timeoutValue)) {
            Send-PsiResponse -Id $id -Ok $false -Code 'EBADJSON' -ErrorText 'timeoutMs 字段类型与协议不符（必须是整数毫秒）'
            return $null
        }
        # 取值是整数但越界才是 EBADREQ（§2.4 判码表）
        if ([long]$timeoutValue -lt 0 -or [long]$timeoutValue -gt $script:PsiMaxTimeoutMs) {
            Send-PsiResponse -Id $id -Ok $false -Code 'EBADREQ' -ErrorText ("timeoutMs 超出范围：{0}" -f $timeoutValue)
            return $null
        }
    }

    $action = $actionValue
    $spec = Get-PsiVerbSpec -Action $action
    if ($null -eq $spec) {
        # close/cancel/未知动词都不需要入口脚本：Tool 留空 = 不加载（未知动词由 Invoke-PsiAction 回 EBADREQ）
        return [pscustomobject]@{ Id = $id; Action = $action; Args = $null; Tool = '' }
    }
    $argsObj = $null
    if ($null -ne $obj.PSObject.Properties['args']) { $argsObj = $obj.args }
    return [pscustomobject]@{ Id = $id; Action = $action; Args = $argsObj; Tool = [string]$spec.Tool }
}

# 信封已合法的请求 → 分派（close / cancel / 动作）
function Invoke-PsiRequest {
    param($Request)
    if ($Request.Action -eq 'close') {
        # close 先应答再退出：GUI 收到 ok 后等进程自行结束，逾期才 Kill
        Send-PsiResponse -Id $Request.Id -Ok $true -Code 'OK'
        $script:PsiClose = $true
        $script:PsiRunning = $false
        return
    }
    if ($Request.Action -eq 'cancel') {
        # 空闲时收到 cancel 没有可取消的动作（动作中收到走 Handle-PsiInterruptLine）
        Send-PsiResponse -Id $Request.Id -Ok $false -Code 'EBADREQ' -ErrorText '当前没有正在执行的动作'
        return
    }
    Invoke-PsiAction -Id $Request.Id -Action $Request.Action -ArgObject $Request.Args
}

# ---- 入口脚本清单：按动词族惰性 dot-source（每个只做一次，再加载会清空 $script:Token/HdmSessionReady）----
# 为什么不是启动时加载：不同工具的安装包带不同入口脚本（pack-gui / pack-config-gui 的清单不同），
# 启动阶段无条件 dot-source 会让缺一个文件的包直接退出（退出码 1、管道永不建立，GUI 只能回退冷启动）。
# 按族加载后，缺文件只让该族回 EBADREQ，宿主继续服务，其它族不受影响。
# lib 是所有族共用的底层，必须排在入口脚本之前（入口脚本会调用它的函数）。
function Get-PsiEntryScripts {
    param([string]$Tool)
    switch ($Tool) {
        'fru' { return @('H3C-Redfish-Lib.ps1', 'H3C-FRU.ps1') }
        'config' { return @('H3C-Redfish-Lib.ps1', 'H3C-Config.ps1') }
        'snapshot' { return @('H3C-Redfish-Lib.ps1', 'H3C-Bios-Snapshot.ps1') }
    }
    return @()
}

# ---- 跨动词族加载时的会话态保护 ----
# 为什么需要：dot-source 在调用方作用域生效，入口脚本的 param([string]$Base = '') 与 lib 的
# $script:Base 是同一个变量（host 与 lib 共享脚本作用域）。加载第二个动词族时，param 默认值会把
# 已登录会话的 Base 清成空串；而 lib 的 Test-HdmSessionReadyFor 只在「入参为空」时才回落到
# $script:Base（lib:508），host 又总是显式传 Base → 它照旧返回 $true → Ensure-HdmSession 直接
# return 不重连 → $script:Base 一直是空串 → $url = $script:Base + $Path（lib:149/289）成相对 URL，
# 该族后续动作的 HTTP 全失败（协议层还是 ok=true，只有 result.json 能看出业务失败）。
# lib 自己不能重载（那会真清 Token/HdmSessionReady），所以只能「dot-source 入口脚本前后保存/恢复」。

# 恢复集里「恰好不在任何 param() 里、但同属登录态」的那部分：lib 的会话态是成组的
# （Base 定 URL，Token/AuthMode/HdmSessionReady/RfRes/CsrfToken 定认证与资源路径），只恢复被 param
# 命中那一批会留下「Base 是 A 设备、Token 是 B 设备」的半新半旧组合；恢复没被覆盖的变量是零成本
# （dot-source 后值本来就一样），所以宁可多列。
# 刻意不列：HttpGetMemo（缓存键含 Base，Connect-HDM 会按会话重置）、LastComplexity*/LastAccount*
# （上一次动作的业务诊断信息，与会话无关）、HdmTcpScanBatch/FruFields（常量表）。
$script:PsiSessionStateExtraNames = @(
    'Token', 'AuthMode', 'HdmSessionReady', 'RfRes', 'RfHttpClient', 'CsrfToken',
    'BaseUser', 'BasePass', 'WebCookieJar', 'WebCookieContainer', 'FruAuthMode',
    'BmcVendor', 'BmcVendorDetail', 'FruInfoPath', 'BmcVendorResolved', 'WebLoginError',
    'HdmWebCachePath', 'HdmWebCacheDisabled', 'BiosRegistryCache', 'BiosRegistryAttempted',
    'HttpTransport', 'HttpTransportLogged'
)
$script:PsiSessionStateNames = $null   # 惰性算一次：AST 解析只做一遍

# 取一个脚本 param() 里的参数名（文件缺失/无 param 块/解析失败都返回空数组）
function Get-PsiScriptParamNames {
    param([string]$Path)
    $names = @()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $names }
    $tokens = $null
    $parseErrors = $null
    try { $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors) } catch { return $names }
    if ($null -eq $ast -or $null -eq $ast.ParamBlock) { return $names }
    foreach ($p in $ast.ParamBlock.Parameters) {
        $n = [string]$p.Name.VariablePath.UserPath
        if (-not ($names -contains $n)) { $names += $n }
    }
    return $names
}

# 取 lib 里所有「$script:<name> = ...」赋值语句的左值名
function Get-PsiLibScriptVarNames {
    param([string]$Path)
    $names = @()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $names }
    $tokens = $null
    $parseErrors = $null
    try { $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors) } catch { return $names }
    if ($null -eq $ast) { return $names }
    $assignments = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)
    foreach ($a in $assignments) {
        # 只认「整个左值就是 $script:X」的赋值（含 +=）：函数内 $script:X 同样落在脚本作用域，算同一份状态
        $m = [regex]::Match([string]$a.Left.Extent.Text, '^\$script:([A-Za-z_][A-Za-z0-9_]*)$')
        if ($m.Success -and -not ($names -contains $m.Groups[1].Value)) { $names += $m.Groups[1].Value }
    }
    return $names
}

# 算「dot-source 入口脚本时必须先存后还」的变量名 = lib 的 $script: 赋值名 ∩ 入口脚本 param() 名，
# 再并上登录态清单。为什么用交集而不是把 param() 名全存一遍：param() 里的绝大多数名字
# （Action/Json/OutDir/...）在 lib 里根本不是脚本级状态，存了也没东西可恢复；而手写「就是 Base」
# 这种结论会随 param()/lib 演进漏掉，所以从两侧 AST 现算。param 名取三个入口脚本的并集，
# 这样恢复集与「先加载哪个动词族」无关（同一个 Base 变量被任何一族清掉都要还回来）。
function Get-PsiSessionStateNames {
    if ($null -ne $script:PsiSessionStateNames) { return $script:PsiSessionStateNames }
    $entryParams = @()
    foreach ($entryName in @('H3C-FRU.ps1', 'H3C-Config.ps1', 'H3C-Bios-Snapshot.ps1')) {
        foreach ($n in @(Get-PsiScriptParamNames -Path (Join-Path $PSScriptRoot $entryName))) {
            if (-not ($entryParams -contains $n)) { $entryParams += $n }
        }
    }
    $names = @()
    foreach ($v in @(Get-PsiLibScriptVarNames -Path (Join-Path $PSScriptRoot 'H3C-Redfish-Lib.ps1'))) {
        if (($entryParams -contains $v) -and -not ($names -contains $v)) { $names += $v }
    }
    foreach ($n in $script:PsiSessionStateExtraNames) {
        if (-not ($names -contains $n)) { $names += $n }
    }
    $script:PsiSessionStateNames = $names
    return $names
}

# 保存会话态快照：连「有没有定义」一起记。值合法地可以是 $null（lib 用 $null 表示「没有会话」），
# 只按值判存在会把「原本未定义」和「已定义为 $null」混成一体，恢复时平白多造一个变量。
function Save-PsiSessionState {
    param([string[]]$Names)
    $saved = @{}
    foreach ($n in @($Names)) {
        $v = Get-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $v) {
            $saved[$n] = @{ Exists = $true; Value = $v.Value }
        } else {
            $saved[$n] = @{ Exists = $false; Value = $null }
        }
    }
    return $saved
}

# 把入口脚本 param() 默认值清掉的会话态还回去。新值一律丢弃：入口脚本在 host 模式下加载时
# 只定义函数（PsiHostLoad 守卫），此刻出现的「新值」只可能是 param 默认值，不可能是业务结果。
function Restore-PsiSessionState {
    param($Saved)
    if ($null -eq $Saved) { return }
    foreach ($n in @($Saved.Keys)) {
        $entry = $Saved[$n]
        if ([bool]$entry.Exists) {
            Set-Variable -Name $n -Scope Script -Value $entry.Value
        } else {
            # 原本不存在 → 删掉：置 $null 会变成「已定义且为 null」，改变后续判空语义
            Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue
        }
    }
}

# ---- host 模式专属：屏蔽交互式输入 ----
# 无窗口常驻进程里 Read-YesNo/Read-Host 会永久阻塞（没有可用的输入源，也没有 Ctrl+C 可传），
# 动作就此挂死且不可取消。这里覆盖成「置标志 + 抛受控异常」，由 Invoke-PsiAction 回 EBADREQ。
# 调用方改用 args 传 Yes/Force（确认类）或 Pass/PasswordFile（口令类）。
# 必须保留 Position=0：库里有位置化调用（Read-Host "请输入序号 ..."），丢了位置参数会被绑成空串，
# 异常文案就变成「用户拒绝」而不是「不支持交互」，排查方向完全不同。
# 为什么放进 scriptblock 再 dot-source：lib（lib:2528 等）与入口脚本在**同一作用域**定义了同名
# Read-YesNo/Read-Host，dot-source 之后「后定义者胜」会把这里的受控版覆盖掉——保护退化成
# 「lib 的 Read-YesNo → lib 的 Read-Host → throw」，文案变成「请通过 args 传 Pass」，对确认类提示
# 完全是误导；更糟的是 lib 的 Read-YesNo 命中 $env:H3C_AUTO_YES 时直接返回、不置标志，宿主继承该
# 环境变量时写动作会被静默自动确认（$env:H3C_AUTO_YES 是用户显式配置，宿主不得改写它）。
# 所以每次 dot-source 之后都要重装一次（见主循环），而 dot-source 必须落在脚本作用域：
# 在函数里定义函数会随函数作用域一起消失。
$script:PsiInstallInteractionGuards = {
    function Read-YesNo { param([Parameter(Position = 0)][string]$Prompt) $script:PsiInteractionBlocked = $true; throw '常驻会话不支持交互确认，请通过 args 传 Yes/Force' }
    function Read-Host { param([Parameter(Position = 0)][string]$Prompt, [switch]$AsSecureString) $script:PsiInteractionBlocked = $true; throw '常驻会话不支持交互输入，请通过 args 传 Pass' }
}
. $script:PsiInstallInteractionGuards

# ---- 连上 GUI 侧的管道服务端并开始服务 ----
$exitCode = 0
try {
    # 必须显式给 PipeOptions.Asynchronous：默认创建的是同步句柄，而主循环会长期挂一个未完成的
    # ReadAsync（不阻塞地等下一行）；在同步句柄上「有一个挂起的读」时，本端再写管道会被阻塞住
    # —— 表现为刚连上就卡死在第一条消息的 Flush（已实测复现）。Async 句柄上读写互不影响。
    $script:PsiPipe = New-Object System.IO.Pipes.NamedPipeClientStream -ArgumentList @('.', $SessionPipe, [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
    $script:PsiPipe.Connect(15000)
    $script:PsiWriter = New-Object System.IO.StreamWriter($script:PsiPipe, $script:PsiUtf8)
    $script:PsiWriter.AutoFlush = $false

    while ($script:PsiRunning) {
        $line = $null
        if ($script:PsiQueue.Count -gt 0) {
            $line = [string]$script:PsiQueue[0]
            $script:PsiQueue.RemoveAt(0)
        } else {
            $got = @(Get-PsiLines -WaitMs 250)
            if ($got.Count -gt 0) {
                $line = [string]$got[0]
                for ($i = 1; $i -lt $got.Count; $i++) { [void]$script:PsiQueue.Add($got[$i]) }
                $script:PsiLastActivity = Get-Date
            } elseif ($script:PsiEof) {
                # 读端 EOF：GUI 已经走了，没必要继续服务（也不该留下登录态）
                break
            } elseif (((Get-Date) - $script:PsiLastActivity).TotalMilliseconds -ge $IdleTimeoutMs) {
                # 空闲超时：按 close 处理，主动退出
                break
            } else {
                continue
            }
        }
        if ($null -eq $line) { continue }
        try {
            # 入口脚本必须在这里 dot-source：dot-source 只在调用方作用域生效，放进函数里定义出的函数
            # 会随函数作用域一起消失。所以「解析 → 按族加载 → 分派」三步留在主循环里做。
            $req = ConvertFrom-PsiLine -Line $line
            if ($null -ne $req) {
                $loadError = ''
                foreach ($scriptName in @(Get-PsiEntryScripts -Tool $req.Tool)) {
                    if ($script:PsiLoaded.ContainsKey($scriptName)) { continue }
                    $scriptPath = Join-Path $PSScriptRoot $scriptName
                    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
                        # 缺脚本只影响这一个动词族：回 EBADREQ 后宿主继续服务，不能退出
                        $loadError = ('本安装包未包含 {0} 脚本（{1}），该动作不可用；请使用完整安装包' -f $scriptName, $scriptPath)
                        break
                    }
                    # 入口脚本的 param() 默认值会把这个族的 $script:Base/... 清掉（与 lib 共享脚本作用域），
                    # 而 lib 不允许重载 → 只能在 dot-source 前后先存后还（理由见会话态保护小节）。
                    # lib 自身加载时不需要：那时还没有任何会话态可丢，反过来存了再还会把 lib 刚初始化的变量删掉。
                    $savedState = $null
                    if ($scriptName -ne 'H3C-Redfish-Lib.ps1' -and $script:PsiLoaded.ContainsKey('H3C-Redfish-Lib.ps1')) {
                        $savedState = Save-PsiSessionState -Names @(Get-PsiSessionStateNames)
                    }
                    try {
                        . $scriptPath
                        $script:PsiLoaded[$scriptName] = $true
                    } catch {
                        $loadError = ('加载 {0} 失败：{1}' -f $scriptName, $_.Exception.Message)
                    } finally {
                        # 每次 dot-source 之后都要重装受控交互覆盖（加载成功/失败都装）：lib 与入口脚本都会
                        # 在同一作用域重新定义同名 Read-YesNo/Read-Host，后定义者胜。
                        . $script:PsiInstallInteractionGuards
                        Restore-PsiSessionState -Saved $savedState
                    }
                    if (-not [string]::IsNullOrWhiteSpace($loadError)) { break }
                }
                if (-not [string]::IsNullOrWhiteSpace($loadError)) {
                    Send-PsiResponse -Id $req.Id -Ok $false -Code 'EBADREQ' -ErrorText $loadError
                } else {
                    Invoke-PsiRequest -Request $req
                }
            }
        } catch {
            # 兜底：任何未捕获异常都只回 EINTERNAL，host 继续服务
            try { Send-PsiResponse -Id '' -Ok $false -Code 'EINTERNAL' -ErrorText $_.Exception.Message } catch { break }
        }
        # 动作期间收到的 close：动作已应答，这里逐条补发各自的应答再退出（一条请求恰好一条响应），
        # 否则 GUI 等不到应答只能按超时 Kill，进程也要拖到空闲超时才死。
        if ($script:PsiCloseIds.Count -gt 0) {
            $closeReplyIds = @($script:PsiCloseIds)
            $script:PsiCloseIds = New-Object System.Collections.ArrayList
            foreach ($closeReplyId in $closeReplyIds) {
                try { Send-PsiResponse -Id $closeReplyId -Ok $true -Code 'OK' } catch { }
            }
            break
        }
    }
} catch {
    # 管道连不上/断开：直接退出，GUI 侧会按「会话失效」冷启动。
    # 但必须往 stderr 留痕：GUI 只看退出码，没有这行就无法区分「正常退出」与「框架级异常」。
    # 退出码必须非 0（连接失败不是正常退出，否则脚本调用方无法察觉会话根本没起来）。
    try { [Console]::Error.WriteLine($_.Exception.ToString()) } catch { }
    $exitCode = 1
} finally {
    # 清理：释放 HTTP 客户端与管道，不留临时文件
    try { if ($null -ne $script:RfHttpClient) { $script:RfHttpClient.Dispose() } } catch { }
    try { if ($null -ne $script:PsiWriter) { $script:PsiWriter.Dispose() } } catch { }
    try { if ($null -ne $script:PsiPipe) { $script:PsiPipe.Dispose() } } catch { }
    try { if ($null -ne $script:PsiReadTask) { [void]$script:PsiReadTask.Wait(100) } } catch { }
}
exit $exitCode
