# tests/test-auto-discover-e2e.ps1
# Task 5 端到端测试：入口脚本接入 BMC 自动发现
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-auto-discover-e2e.ps1
#
# 覆盖：
#   1. 静态契约：六个入口脚本不再交互询问 HDM 地址，且把 NonInteractive 透传给 Connect-HDM
#   1b. 接口冻结：六个入口脚本的 param 名称/类型/顺序/ValidateSet/默认值必须与基线逐字一致。
#       基线以当前仓库实际发布接口为准（含同工作区 IPMI 特性带来的 FRU 参数）；
#       任何新增/改名/改顺序/改类型/改默认值都必须在这里显式同步——GUI 在另一会话直接调用旧脚本。
#   2. 端到端：不传 -Base，由历史缓存发现 mock 并完成 Show（提示"已自动发现 BMC"）
#   2b. -Json 纯输出：不传 -Base + -Json 时 stdout 必须是纯 JSON，且 result.json 的 host 为真实主机
#   3. 显式 -Base 回归：缓存为空也必须直接成功（不依赖发现），且 result.json 契约不变

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase

$root = Split-Path -Parent $PSScriptRoot
$scripts = @('H3C-FRU.ps1', 'H3C-Apply-All.ps1', 'H3C-CheckAll.ps1', 'H3C-Step.ps1', 'H3C-Step-Rev.ps1', 'H3C-SetBmcDhcp.ps1')

# 1) 静态契约：Base 默认空 + 不再交互问地址 + 非交互状态透传
foreach ($s in $scripts) {
    $text = [IO.File]::ReadAllText((Join-Path $root "scripts\$s"), [Text.Encoding]::UTF8)
    Assert-Equal ($text -match "Read-Host -Prompt 'HDM 地址") $false -Msg "$s 不应再询问 HDM 地址"
    Assert-Equal ($text -match 'Connect-HDM -Base \$Base -User \$User -Pass \$Pass -NonInteractive:') $true -Msg "$s 应把 NonInteractive 传给 Connect-HDM"
}
$fruText = [IO.File]::ReadAllText((Join-Path $root 'scripts\H3C-FRU.ps1'), [Text.Encoding]::UTF8)
$m = [regex]::Match($fruText, '(?s)param\((?<body>.*?)\r?\n\)')
# 注：正则里 $ 需写成 \$ 才是字面量美元符（计划原文的写法在 .NET 正则中恒不匹配，此处按语义修正）
Assert-Equal ($m.Groups['body'].Value -match "\[string\]\`$Base = ''") $true -Msg 'H3C-FRU.ps1 的 Base 默认值应为空'

# 1b) 接口冻结：六个入口脚本的 param 块必须与基线逐字一致（GUI 在另一会话直接调用）
#     基线 = 当前仓库实际发布接口（含同工作区 IPMI 特性带入的 FRU 参数）。
#     字段：Params（名称+顺序，逗号分隔）、Types（每个参数的静态类型）、
#           ValidateSets（每个参数的 ValidateSet 取值，无则 <none>）、Defaults（默认值源码文本，无则 <none>）。
#     任何新增/改名/改顺序/改类型/改默认值都必须在这里显式同步，否则本测试即失败。
$expectedContracts = @{
    'H3C-FRU.ps1' = @{
        Params       = 'Base,User,Pass,PasswordFile,Action,Set,JsonFile,DeviceId,Force,Json,Yes,OutDir,BackupFile,IpmiTool,IpmiUser,IpmiPass,IpmiPort,NoIpmi,IpmiPreferred,BackupDir,RestoreImage'
        Types        = 'System.String,System.String,System.String,System.String,System.String,System.String[],System.String,System.Int32,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.String,System.String,System.String,System.String,System.String,System.Int32,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.String,System.String'
        ValidateSets = '<none>,<none>,<none>,<none>,Show|Set|Interactive|List,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>'
        Defaults     = (@("''", "'admin'", '<none>', '<none>', "'Show'", '@()', '<none>', '-1', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '623', '<none>', '<none>', '<none>', '<none>') -join ',')
    }
    'H3C-Apply-All.ps1' = @{
        Params       = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,Confirm,NoReboot,IncludeConfirm,OutCsv,ManifestPath,MemoryInterleave,Brand,MapPath,TargetPath,AllowNeedsConfirm'
        Types        = 'System.String,System.String,System.String,System.String,System.String,System.String,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.String,System.String,System.String,System.String,System.String,System.String,System.Management.Automation.SwitchParameter'
        ValidateSets = '<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,<none>,Socket|Die,<none>,<none>,<none>,<none>'
        Defaults     = (@('<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', '<none>', "'scripts/bios-targets.json'", '<none>', '<none>', '<none>', "''", '<none>') -join ',')
    }
    'H3C-CheckAll.ps1' = @{
        Params       = 'Base,User,Pass,PasswordFile,OutCsv,ManifestPath,MemoryInterleave,Brand,MapPath,TargetPath,AllowNeedsConfirm'
        Types        = 'System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.Management.Automation.SwitchParameter'
        ValidateSets = '<none>,<none>,<none>,<none>,<none>,<none>,Socket|Die,<none>,<none>,<none>,<none>'
        Defaults     = (@('<none>', '<none>', '<none>', '<none>', '<none>', "'scripts/bios-targets.json'", '<none>', '<none>', '<none>', "''", '<none>') -join ',')
    }
    'H3C-Step.ps1' = @{
        Params       = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,ManifestPath,MemoryInterleave,Brand,MapPath'
        Types        = 'System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String,System.String'
        ValidateSets = '<none>,<none>,<none>,<none>,<none>,<none>,<none>,Socket|Die,<none>,<none>'
        Defaults     = (@('<none>', '<none>', '<none>', '<none>', '<none>', '<none>', "'scripts/bios-targets.json'", '<none>', '<none>', '<none>') -join ',')
    }
    'H3C-Step-Rev.ps1' = @{
        Params       = 'Base,User,Pass,PasswordFile,Confirm,NoReboot,OutCsv'
        Types        = 'System.String,System.String,System.String,System.String,System.Management.Automation.SwitchParameter,System.Management.Automation.SwitchParameter,System.String'
        ValidateSets = '<none>,<none>,<none>,<none>,<none>,<none>,<none>'
        Defaults     = '<none>,<none>,<none>,<none>,<none>,<none>,<none>'
    }
    'H3C-SetBmcDhcp.ps1' = @{
        Params       = 'Base,User,Pass,PasswordFile,ManifestPath,InterfaceId'
        Types        = 'System.String,System.String,System.String,System.String,System.String,System.String'
        ValidateSets = '<none>,<none>,<none>,<none>,<none>,<none>'
        Defaults     = (@('<none>', '<none>', '<none>', '<none>', "'scripts/bios-targets.json'", '<none>') -join ',')
    }
}
foreach ($s in $scripts) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root "scripts\$s"), [ref]$tok, [ref]$err)
    $ps = @($ast.ParamBlock.Parameters)
    $expected = $expectedContracts[$s]

    $names = (@($ps | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ',')
    Assert-Equal $names $expected.Params -Msg "$s 的参数名称/顺序与已发布接口不一致（GUI 兼容性）"

    $types = (@($ps | ForEach-Object { $_.StaticType.FullName }) -join ',')
    Assert-Equal $types $expected.Types -Msg "$s 的参数类型与已发布接口不一致（GUI 兼容性）"

    $vsets = (@($ps | ForEach-Object {
        $vs = @($_.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' })
        if ($vs.Count -eq 0) { '<none>' } else { (@($vs[0].PositionalArguments) | ForEach-Object { $_.Value }) -join '|' }
    }) -join ',')
    Assert-Equal $vsets $expected.ValidateSets -Msg "$s 的 ValidateSet 取值与已发布接口不一致（GUI 兼容性）"

    $defaults = (@($ps | ForEach-Object {
        if ($null -eq $_.DefaultValue) { '<none>' } else { $_.DefaultValue.Extent.Text }
    }) -join ',')
    Assert-Equal $defaults $expected.Defaults -Msg "$s 的参数默认值与已发布接口不一致（GUI 兼容性）"

    # 再次单独锁定 FRU 的 Base 默认值（唯一允许相对 1.4.x 改变语义的位置）
    $baseParam = @($ps | Where-Object { $_.Name.VariablePath.UserPath -eq 'Base' })[0]
    if ($s -eq 'H3C-FRU.ps1') {
        Assert-Equal ([string]$baseParam.DefaultValue.Extent.Text) "''" -Msg '仅 H3C-FRU.ps1 的 Base 默认值允许改为空串'
    } else {
        Assert-Equal ($null -eq $baseParam.DefaultValue) $true -Msg "$s 的 Base 不应新增默认值"
    }
}

# 2) 端到端：不传 -Base，由历史缓存发现 mock 并完成 Show
$cache = Join-Path $env:TEMP ('h3c-e2e-cache-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $MockBase -User 'admin') @{
    base = $MockBase; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
$outDir = Join-Path $env:TEMP ('h3c-e2e-out-' + [guid]::NewGuid().ToString('N'))
try {
    # Start-Mock 放在 try 内：mock 启动失败时 finally 仍能恢复环境变量并 Stop-Mock
    Start-Mock -AuthMode Basic
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Yes', '-OutDir', $outDir)
    $out = (& powershell.exe @psArgs | Out-String)
    $code = $LASTEXITCODE
    Assert-Equal $code 0 -Msg "不传 -Base 应自动发现并成功（输出：$out）"
    $result = Get-Content -LiteralPath (Join-Path $outDir 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true
    Assert-Equal $result.action 'Show'
    Assert-Equal ($out -match '已自动发现 BMC') $true -Msg '应提示已自动发现'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cache -ErrorAction SilentlyContinue
}

# 2b) -Json 纯输出 + 主机同步：不传 -Base 时 stdout 必须是纯 JSON（自动发现提示不得混入），
#     且 result.json 的 host 必须是发现到的真实主机（防 $Base 未随 $script:Base 同步的回归）
$cacheJson = Join-Path $env:TEMP ('h3c-e2e-json-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $MockBase -User 'admin') @{
    base = $MockBase; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cacheJson
$env:H3C_SESSION_CACHE = $cacheJson; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
$outDirJson = Join-Path $env:TEMP ('h3c-e2e-json-out-' + [guid]::NewGuid().ToString('N'))
try {
    Start-Mock -AuthMode Basic
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json', '-Yes', '-OutDir', $outDirJson)
    $outJson = (& powershell.exe @psArgs | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "不传 -Base + -Json 应成功（输出：$outJson）"
    $trim = $outJson.TrimStart()
    $head = if ($trim.Length -gt 0) { $trim.Substring(0, [Math]::Min(80, $trim.Length)) } else { '<空>' }
    Assert-Equal ($trim.StartsWith('[') -or $trim.StartsWith('{')) $true -Msg "stdout 首字符必须是 JSON 起始（自动发现提示不得混入，实际开头：$head）"
    $parsed = $null
    try { $parsed = $trim | ConvertFrom-Json } catch { $parsed = $null }
    Assert-Equal ($null -ne $parsed) $true -Msg "stdout 必须能被 ConvertFrom-Json 解析（实际开头：$head）"
    $resultJson = Get-Content -LiteralPath (Join-Path $outDirJson 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $resultJson.success $true -Msg '-Json 路径的 result.success'
    Assert-Equal ([string]$resultJson.host) ([uri]$MockBase).Authority -Msg "result.json 的 host 应为发现到的真实主机（实际：$($resultJson.host)）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirJson -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheJson -ErrorAction SilentlyContinue
}

# 3) 显式 -Base 回归：不得依赖发现（缓存指向空文件也必须成功），且 result.json 契约与 GUI 调用形态一致
$emptyCache = Join-Path $env:TEMP ('h3c-e2e-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $emptyCache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
$outDir2 = Join-Path $env:TEMP ('h3c-e2e-out2-' + [guid]::NewGuid().ToString('N'))
try {
    Start-Mock -AuthMode Basic
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Yes', '-OutDir', $outDir2)
    $out = (& powershell.exe @psArgs | Out-String)
    $code = $LASTEXITCODE
    Assert-Equal $code 0 -Msg "显式 -Base 应无需发现直接成功（输出：$out）"
    $result2 = Get-Content -LiteralPath (Join-Path $outDir2 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result2.success $true -Msg '显式 -Base 的 result.success 应为 true'
    Assert-Equal $result2.action 'Show' -Msg '显式 -Base 的 result.action 应为 Show'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir2 -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $emptyCache -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-auto-discover-e2e.ps1 全部通过'
