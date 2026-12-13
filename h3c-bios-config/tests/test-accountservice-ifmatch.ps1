$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
$script:MockBase = Get-TestMockBase
$pp = '/redfish/v1/AccountService/PasswordPolicy'

function Get-Etag([string]$Path) {
    $hdr = (& curl.exe -sk --http1.1 --noproxy * -o NUL -D - "$($script:MockBase)$Path") 2>$null
    $m = [regex]::Match(($hdr -join "`n"), '(?im)^ETag:\s*(.+?)\s*$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return ''
}
function Patch-Code([string]$Path, [string]$Json, [string]$IfMatch) {
    $a = @('-sk','--http1.1','--noproxy','*','-X','PATCH','-H','Content-Type: application/json','--data-binary',$Json,'-o','NUL','-w','%{http_code}')
    $tmpHdr = $null
    if ($IfMatch) {
        # PS5.1 原生参数会吞掉内嵌双引号（W/"1" → W/1），故经临时文件用 curl --header @file 传入（与 H3C-Redfish-Lib 的 Invoke-CurlRaw 一致）
        $tmpHdr = [IO.Path]::GetTempFileName()
        [IO.File]::WriteAllText($tmpHdr, "If-Match: $IfMatch`r`n", (New-Object System.Text.UTF8Encoding($false)))
        $a += @('--header', "@$tmpHdr")
    }
    $a += "$($script:MockBase)$Path"
    try { return ([string]((& curl.exe @a))).Trim() }
    finally { if ($tmpHdr) { Remove-Item -Force $tmpHdr -ErrorAction SilentlyContinue } }
}

# 1) 开关开：缺/错 If-Match → 412，正确 → 200 且 ETag 递增
Start-Mock -RequireIfMatchAccountService
try {
    $e0 = Get-Etag $pp
    Assert-Equal ($e0 -ne '') $true '开启时应返回非空 ETag'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheck":false}' '') '412' '缺 If-Match 应 412'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheck":false}' 'W/"999"') '412' '错 If-Match 应 412'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheck":false}' $e0) '200' '正确 If-Match 应 200'
    $e1 = Get-Etag $pp
    Assert-Equal ($e1 -ne $e0) $true '成功后 ETag 应递增'
} finally { Stop-Mock }

# 2) 开关关（回归）：不带 If-Match 也能 200
Start-Mock
try {
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheck":false}' '') '200' '默认不要求 If-Match'
} finally { Stop-Mock }

Write-Output 'test-accountservice-ifmatch: ALL PASS'
