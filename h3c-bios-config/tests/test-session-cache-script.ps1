# tests/test-session-cache-script.ps1
# Task 1 契约测试：H3C-SessionCache.ps1（Clear/Remove/无 scheme 归一化/非法 Action/缺参/UTF-8 BOM）
# + H3C-FRU.ps1 密码留空进 Connect-HDM 不挂起（可离线，无需 mock 服务器）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-session-cache-script.ps1（cwd=h3c-bios-config）
#
# 覆盖（简报 Step 1 六条 + 附加）：
#   1. H3C-SessionCache.ps1 文件首 3 字节 EF BB BF（UTF-8 BOM）
#   2. -Action Clear -Json → stdout 可解析 JSON、success=true、exit 0
#   3. -Action Remove -Base https://10.0.0.10 -User admin -Json → success=true、exit 0（无条目也 true）
#   4. -Action Remove -Base 10.0.0.10 -User admin -Json（无 scheme）→ exit 0 且不报"解析失败"（归一化生效）
#   5. -Action Bogus -Json → exit 1、result.json success=false（-OutDir 落盘）
#   6. Remove 缺 -Base 或 -User → exit 1
#   7. -OutDir 落盘 result.json（UTF-8 BOM）且与 stdout JSON 同构
#   8. H3C-FRU.ps1 密码留空 + -Yes + -PasswordFile <不存在> → 报错不挂起、exit 非 0

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:cacheScript = Join-Path $script:rootDir 'scripts\H3C-SessionCache.ps1'
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'

# 带超时的子进程调用（ProcessStartInfo 直连取真实退出码；合并 stdout+stderr）
# 注：Start-Process -PassThru 在 PS5.1 下 ExitCode 属性为空，改用 ProcessStartInfo。
function Invoke-ScriptTimed {
    param([string]$ScriptPath, [string[]]$ArgList, [int]$TimeoutSec = 60)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath) + $ArgList) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    try {
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch { }
            throw ("子进程在 {0} 秒内未退出（疑似挂起）：{1}" -f $TimeoutSec, $psi.Arguments)
        }
        $out = ''
        if ($null -ne $p.StandardOutput) { $out += $p.StandardOutput.ReadToEnd() }
        if ($null -ne $p.StandardError) { $out += $p.StandardError.ReadToEnd() }
        return [pscustomobject]@{ ExitCode = $p.ExitCode; Output = $out }
    } finally {
        $p.Dispose()
    }
}

# ==== 1. 脚本文件首 3 字节 UTF-8 BOM ====
$bytes = [IO.File]::ReadAllBytes($script:cacheScript)
Assert-Equal ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) $true -Msg 'H3C-SessionCache.ps1 首 3 字节应为 EF BB BF（UTF-8 BOM）'

# ==== 2. -Action Clear -Json → stdout JSON success=true、exit 0 ====
$r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Clear', '-Json')
Assert-Equal $r.ExitCode 0 -Msg "Clear -Json 退出码（输出：$($r.Output)）"
$stdout = $r.Output | ConvertFrom-Json
Assert-Equal $stdout.success $true -Msg 'Clear stdout success 应为 true'
Assert-Equal $stdout.action 'SessionCache' -Msg 'Clear stdout action 应为 SessionCache'
Assert-Equal $stdout.removed $true -Msg 'Clear stdout removed 应为 true'

# ==== 3. -Action Remove（有 scheme）→ success=true、exit 0（缓存无该条目也 true）====
$r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Remove', '-Base', 'https://10.0.0.10', '-User', 'admin', '-Json')
Assert-Equal $r.ExitCode 0 -Msg "Remove 退出码（输出：$($r.Output)）"
$stdout = $r.Output | ConvertFrom-Json
Assert-Equal $stdout.success $true -Msg 'Remove stdout success 应为 true'
Assert-Equal $stdout.removed $true -Msg 'Remove stdout removed 应为 true（无条目也 true）'

# ==== 4. Remove 无 scheme → 归一化生效（exit 0、success=true、不报"解析失败"）====
$r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Remove', '-Base', '10.0.0.10', '-User', 'admin', '-Json')
Assert-Equal $r.ExitCode 0 -Msg "Remove 无 scheme 退出码（输出：$($r.Output)）"
$stdout = $r.Output | ConvertFrom-Json
Assert-Equal $stdout.success $true -Msg 'Remove 无 scheme stdout success 应为 true（归一化生效）'
Assert-Equal ($r.Output -match '解析失败') $false -Msg "Remove 无 scheme 不应报'解析失败'（输出：$($r.Output)）"

# ==== 5. 非法 Action → exit 1、result.json success=false（-OutDir 落盘）====
$outDirBad = Join-Path $env:TEMP ('sess-bad-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Bogus', '-Json', '-OutDir', $outDirBad)
    Assert-Equal $r.ExitCode 1 -Msg "非法 Action 应 exit 1（输出：$($r.Output)）"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDirBad 'result.json')) $true -Msg '非法 Action 也应写 result.json'
    $result = Get-Content -LiteralPath (Join-Path $outDirBad 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg '非法 Action result.success 应为 false'
    $stdout = $r.Output | ConvertFrom-Json
    Assert-Equal $stdout.success $false -Msg '非法 Action stdout success 应为 false'
} finally {
    Remove-Item -Recurse -Force $outDirBad -ErrorAction SilentlyContinue
}

# ==== 6. Remove 缺 -Base / 缺 -User → exit 1（且写 result.json success=false）====
$outDirNoBase = Join-Path $env:TEMP ('sess-nobase-' + [guid]::NewGuid().ToString('N'))
$outDirNoUser = Join-Path $env:TEMP ('sess-nouser-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Remove', '-User', 'admin', '-Json', '-OutDir', $outDirNoBase)
    Assert-Equal $r.ExitCode 1 -Msg "Remove 缺 -Base 应 exit 1（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDirNoBase 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg 'Remove 缺 -Base result.success 应为 false'

    $r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Remove', '-Base', '10.0.0.10', '-Json', '-OutDir', $outDirNoUser)
    Assert-Equal $r.ExitCode 1 -Msg "Remove 缺 -User 应 exit 1（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDirNoUser 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg 'Remove 缺 -User result.success 应为 false'
} finally {
    Remove-Item -Recurse -Force $outDirNoBase, $outDirNoUser -ErrorAction SilentlyContinue
}

# ==== 7. -OutDir 落盘 result.json（UTF-8 BOM）且与 stdout JSON 同构 ====
$outDirOk = Join-Path $env:TEMP ('sess-ok-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-ScriptTimed -ScriptPath $script:cacheScript -ArgList @('-Action', 'Clear', '-Json', '-OutDir', $outDirOk)
    Assert-Equal $r.ExitCode 0 -Msg "Clear -OutDir 退出码（输出：$($r.Output)）"
    $resultFile = Join-Path $outDirOk 'result.json'
    Assert-Equal (Test-Path -LiteralPath $resultFile) $true -Msg 'Clear -OutDir 应写 result.json'
    $rb = [IO.File]::ReadAllBytes($resultFile)
    Assert-Equal ($rb.Length -ge 3 -and $rb[0] -eq 0xEF -and $rb[1] -eq 0xBB -and $rb[2] -eq 0xBF) $true -Msg 'result.json 应为 UTF-8 BOM'
    $result = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $stdout = $r.Output | ConvertFrom-Json
    Assert-Equal $result.success $stdout.success -Msg 'result.json 与 stdout success 应同构'
    Assert-Equal $result.action 'SessionCache' -Msg 'result.json action 应为 SessionCache'
    Assert-Equal $result.removed $true -Msg 'result.json removed 应为 true'
} finally {
    Remove-Item -Recurse -Force $outDirOk -ErrorAction SilentlyContinue
}

# ==== 8. H3C-FRU.ps1 密码留空 + -Yes + 无缓存 → 报错不挂起、exit 非 0 ====
# v1.1（fix round 1）：Connect-HDM 的 $Pass 已加 [AllowEmptyString()]，空 Pass 不再被参数绑定拒绝，
# 可进入函数体并走 Basic 探测。离线场景（-Base https://127.0.0.1:1 不可达）下探测返回 -1 →
# lib 抛"HDM 连接失败"；若目标可达且拒绝空凭据则抛"认证失败"。两分支均为明确错误，
# 均证明空 Pass 已进 Connect-HDM 且不挂起（超时检测保留）、exit 非 0。
$noPassFile = Join-Path $env:TEMP ('no-such-passwords-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $r = Invoke-ScriptTimed -ScriptPath $script:fruScript -ArgList @('-Base', 'https://127.0.0.1:1', '-User', 'admin', '-PasswordFile', $noPassFile, '-Action', 'Show', '-Yes', '-Json') -TimeoutSec 60
    Assert-Equal ($r.ExitCode -ne 0) $true -Msg "FRU 密码留空应 exit 非 0（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '认证失败|HDM 连接失败') $true -Msg "FRU 密码留空应输出明确认证/连接错误且不挂起（输出：$($r.Output)）"
} finally {
    Remove-Item -Force -LiteralPath $noPassFile -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-session-cache-script.ps1 全部通过'
