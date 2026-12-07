# tests/test-auto-discover-e2e.ps1
# Task 5 端到端测试：入口脚本接入 BMC 自动发现
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-auto-discover-e2e.ps1
#
# 覆盖：
#   1. 静态契约：六个入口脚本不再交互询问 HDM 地址，且把 NonInteractive 透传给 Connect-HDM
#   1b. 向后兼容：六个入口脚本的 param 名称/顺序与 1.4.2 完全一致（GUI 在另一会话直接调用）；
#       唯一允许的变化是 H3C-FRU.ps1 的 Base 默认值改为空串
#   2. 端到端：不传 -Base，由历史缓存发现 mock 并完成 Show（提示"已自动发现 BMC"）
#   3. 显式 -Base 回归：缓存为空也必须直接成功（不依赖发现）

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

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

# 1b) 向后兼容：六个入口脚本的 param 名称/顺序与 1.4.2 完全一致（GUI 在另一会话直接调用）
#     用 PowerShell AST 解析 param 块，避免正则误判；唯一允许的变化是 FRU 的 Base 默认值。
$expectedParams = @{
    'H3C-FRU.ps1'        = 'Base,User,Pass,PasswordFile,Action,Set,JsonFile,DeviceId,Force,Json,Yes,OutDir,BackupFile,IpmiTool,IpmiUser,IpmiPass,IpmiPort,NoIpmi,BackupDir,RestoreImage'
    'H3C-Apply-All.ps1'  = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,Confirm,NoReboot,IncludeConfirm,OutCsv,ManifestPath,MemoryInterleave'
    'H3C-CheckAll.ps1'   = 'Base,User,Pass,PasswordFile,OutCsv,ManifestPath,MemoryInterleave'
    'H3C-Step.ps1'       = 'Base,User,Pass,AdminPassword,TaobaoPassword,PasswordFile,ManifestPath,MemoryInterleave'
    'H3C-Step-Rev.ps1'   = 'Base,User,Pass,PasswordFile,Confirm,NoReboot,OutCsv'
    'H3C-SetBmcDhcp.ps1' = 'Base,User,Pass,PasswordFile,ManifestPath'
}
foreach ($s in $expectedParams.Keys) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root "scripts\$s"), [ref]$tok, [ref]$err)
    $actual = (@($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ',')
    Assert-Equal $actual $expectedParams[$s] -Msg "$s 的参数列表与 1.4.2 不一致（GUI 兼容性）"
    $baseParam = @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Base' })[0]
    if ($s -eq 'H3C-FRU.ps1') {
        Assert-Equal ([string]$baseParam.DefaultValue.Extent.Text) "''" -Msg '仅 H3C-FRU.ps1 的 Base 默认值允许改为空串'
    } else {
        Assert-Equal ($null -eq $baseParam.DefaultValue) $true -Msg "$s 的 Base 不应新增默认值"
    }
}

# 2) 端到端：不传 -Base，由历史缓存发现 mock 并完成 Show
$cache = Join-Path $env:TEMP ('h3c-e2e-cache-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base 'http://127.0.0.1:19080' -User 'admin') @{
    base = 'http://127.0.0.1:19080'; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir = Join-Path $env:TEMP ('h3c-e2e-out-' + [guid]::NewGuid().ToString('N'))
try {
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

# 3) 显式 -Base 回归：不得依赖发现（缓存指向空文件也必须成功）
$emptyCache = Join-Path $env:TEMP ('h3c-e2e-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $emptyCache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir2 = Join-Path $env:TEMP ('h3c-e2e-out2-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'scripts\H3C-FRU.ps1'),
                '-Base', 'http://127.0.0.1:19080', '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-OutDir', $outDir2)
    $out = (& powershell.exe @psArgs | Out-String)
    $code = $LASTEXITCODE
    Assert-Equal $code 0 -Msg "显式 -Base 应无需发现直接成功（输出：$out）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir2 -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $emptyCache -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-auto-discover-e2e.ps1 全部通过'
