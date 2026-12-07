#requires -Version 5.1
<#
H3C HDM 单步修改工具（PowerShell 5.1）— Memoryinterleaving=Die 版本

特点：
  - 每个菜单项只改一个参数，不会顺带改别的
  - 改之前显示当前值，改之后显示待生效值
  - 每次修改都要输入 Y 确认
  - 不自动重启，重启单独一项

用法：
  1. 保存为 C:\h3c\H3C-Step.ps1
  2. 执行：powershell -ExecutionPolicy Bypass -File C:\h3c\H3C-Step.ps1
#>

[Console]::OutputEncoding = [Text.Encoding]::UTF8

$script:Base     = ""
$script:Token    = $null
$script:AuthMode = ""
$script:AuthUser = ""
$script:AuthPass = ""

function Connect-HDM {
    param(
        [Parameter(Mandatory=$true)][string]$Base,
        [Parameter(Mandatory=$true)][string]$User,
        [Parameter(Mandatory=$true)][string]$Pass
    )

    $script:Base     = $Base.TrimEnd("/")
    $script:Token    = $null
    $script:AuthMode = ""
    $script:AuthUser = $User
    $script:AuthPass = $Pass

    $code = & curl.exe -sk --http1.1 --noproxy "*" --connect-timeout 10 --max-time 30 `
        -u "${User}:${Pass}" -o NUL -w "%{http_code}" "$script:Base/redfish/v1/"

    if ($LASTEXITCODE -ne 0) {
        throw "无法连接 $Base，请检查 IP、网线、VLAN 和 HDM 的 HTTPS。"
    }

    if ($code -eq "200") {
        $script:AuthMode = "Basic"
        Write-Host "连接成功（Basic Auth）" -ForegroundColor Green
        return
    }

    Write-Host "Basic Auth 返回 $code，改用 Session 登录 ..." -ForegroundColor Gray

    $body = @{ UserName = $User; Password = $Pass } | ConvertTo-Json -Compress
    $bf = [IO.Path]::GetTempFileName()
    $hf = [IO.Path]::GetTempFileName()
    [IO.File]::WriteAllText($bf, $body, [Text.UTF8Encoding]::new($false))

    try {
        & curl.exe -sk --http1.1 --noproxy "*" --connect-timeout 10 --max-time 30 `
            -X POST "$script:Base/redfish/v1/SessionService/Sessions" `
            -H "Content-Type: application/json" --data-binary "@$bf" -D $hf -o NUL

        if ($LASTEXITCODE -ne 0) {
            throw "登录请求失败，curl 退出码 $LASTEXITCODE。"
        }

        $line = Get-Content $hf -Encoding UTF8 |
            Where-Object { $_ -match '^\s*X-Auth-Token:' } |
            Select-Object -First 1

        if (-not $line) {
            throw "登录失败：没有拿到 X-Auth-Token。请确认账号密码。"
        }

        $script:Token    = ($line -split ':', 2)[1].Trim()
        $script:AuthMode = "Session"
        Write-Host "连接成功（Session Token）" -ForegroundColor Green
    }
    finally {
        Remove-Item $bf, $hf -ErrorAction SilentlyContinue
    }
}

function Invoke-Rf {
    param(
        [Parameter(Mandatory=$true)][string]$Method,
        [Parameter(Mandatory=$true)][string]$Path,
        [string]$Json
    )

    $url = "$script:Base$Path"
    $bf  = [IO.Path]::GetTempFileName()
    $jf  = $null
    $a   = @("-sk","--http1.1","--noproxy","*","--connect-timeout","10","--max-time","60",
              "-X",$Method,"-H","Accept: application/json","-o",$bf,"-w","%{http_code}")

    if ($script:AuthMode -eq "Basic") {
        $a += @("-u","$($script:AuthUser):$($script:AuthPass)")
    }
    elseif ($script:Token) {
        $a += @("-H","X-Auth-Token: $($script:Token)")
    }
    else {
        throw "尚未登录，请重新运行脚本。"
    }

    if (-not [string]::IsNullOrWhiteSpace($Json)) {
        $jf = [IO.Path]::GetTempFileName()
        [IO.File]::WriteAllText($jf, $Json, [Text.UTF8Encoding]::new($false))
        $a += @("-H","Content-Type: application/json","--data-binary","@$jf")
    }

    try {
        $status  = ((& curl.exe @a $url 2>&1) | Out-String).Trim()
        $content = if (Test-Path $bf) { Get-Content $bf -Raw -Encoding UTF8 -ErrorAction SilentlyContinue } else { "" }
    }
    finally {
        Remove-Item $bf -ErrorAction SilentlyContinue
        if ($jf) { Remove-Item $jf -ErrorAction SilentlyContinue }
    }

    if ($status -notmatch '^\d{3}$') {
        throw "请求异常（$Method $Path），curl 输出：$status"
    }
    if ([int]$status -ge 400) {
        throw "HTTP $status（$Method $Path）`n$content"
    }
    if ([string]::IsNullOrWhiteSpace($content)) { return $null }

    return ($content | ConvertFrom-Json)
}

function Get-Rf   { param([string]$Path) Invoke-Rf -Method GET -Path $Path }
function Patch-Rf { param([string]$Path,[string]$Json) Invoke-Rf -Method PATCH -Path $Path -Json $Json }
function Post-Rf  { param([string]$Path,[string]$Json) Invoke-Rf -Method POST -Path $Path -Json $Json }

# ---------------------------------------------------------------------------
# 单步操作
# ---------------------------------------------------------------------------

function Show-BiosCurrent {
    $bios = Get-Rf "/redfish/v1/Systems/1/Bios"
    $bios.Attributes | ConvertTo-Json -Depth 5
}

function Show-BiosPending {
    (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes |
        ConvertTo-Json -Depth 5
}

function Show-BiosAllowed {
    $reg = Get-Rf "/redfish/v1/Registries/BiosAttributeRegistryH65.5.97"
    $reg.RegistryEntries.Attributes |
        Where-Object {
            $_.AttributeName -match "IOMMU|TerminalType|CorePerformanceBoost|RDSEEDandRDRANDControl|Memoryinterleaving|DeterminismSlider|XHCI|BootOrder"
        } |
        ForEach-Object {
            [PSCustomObject]@{
                Attribute = $_.AttributeName
                Values    = ($_.Value.ValueName -join " | ")
            }
        } |
        Format-Table -AutoSize
}

function Set-OneBios {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][string]$Value
    )

    $cur     = (Get-Rf "/redfish/v1/Systems/1/Bios").Attributes
    $pending = (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes

    Write-Host ""
    Write-Host "参数名：$Name"
    Write-Host "当前生效值：$($cur.$Name)"
    Write-Host "当前待生效值：$($pending.$Name)"
    Write-Host "准备改为：$Value" -ForegroundColor Yellow
    Write-Host "本次只改这一项，不会动其他参数。"

    $ok = Read-Host "确认修改输入 Y"
    if ($ok -notmatch '^[Yy]$') {
        Write-Host "已取消。"
        return
    }

    $attrs = @{}
    $attrs[$Name] = $Value
    $json = @{ Attributes = $attrs } | ConvertTo-Json -Depth 5

    Patch-Rf "/redfish/v1/Systems/1/Bios/Settings" $json

    $after = (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes
    Write-Host ""
    Write-Host "已提交。现在待生效值：$($after.$Name)" -ForegroundColor Green
    Write-Host "注意：需要重启服务器后才会真正生效。" -ForegroundColor Yellow
}

function Get-BiosRegistry {
    $bios  = Get-Rf "/redfish/v1/Systems/1/Bios"
    $regId = $bios.AttributeRegistry
    if ([string]::IsNullOrWhiteSpace($regId)) {
        $regId = "BiosAttributeRegistryH65.5.97"
    }

    $paths = @(
        "/redfish/v1/Registries/$regId",
        "/redfish/v1/RegistryStore/registries/$regId"
    )

    foreach ($p in $paths) {
        try {
            $reg = Get-Rf $p
            if ($reg.RegistryEntries.Attributes) { return $reg }
        }
        catch {
            # 当前路径不可用，继续尝试下一个
        }
    }

    throw "没有找到 BIOS 属性注册表 $regId。"
}

function Set-MemoryInterleavingDie {
    Write-Host ""
    Write-Host "正在检查 Memoryinterleaving 是否支持 Die ..." -ForegroundColor Gray

    $reg  = Get-BiosRegistry
    $attr = $reg.RegistryEntries.Attributes |
        Where-Object { $_.AttributeName -ieq "Memoryinterleaving" } |
        Select-Object -First 1

    if (-not $attr) {
        throw "注册表里没有 Memoryinterleaving 这个属性。"
    }

    $values = @($attr.Value | ForEach-Object { $_.ValueName })
    Write-Host "允许值：$($values -join ' | ')"

    $die = $values | Where-Object { $_ -ieq "Die" } | Select-Object -First 1
    if (-not $die) {
        Write-Host ""
        Write-Host "结论：这台服务器不支持 Die，未做任何修改。" -ForegroundColor Yellow
        Write-Host "如果清单要求 Die，需要确认 BIOS 版本或平台是否支持。" -ForegroundColor Yellow
        return
    }

    Write-Host "结论：支持 Die（注册表值：$die）" -ForegroundColor Green

    $cur     = (Get-Rf "/redfish/v1/Systems/1/Bios").Attributes
    $pending = (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes

    Write-Host ""
    Write-Host "参数名：Memoryinterleaving"
    Write-Host "当前生效值：$($cur.Memoryinterleaving)"
    Write-Host "当前待生效值：$($pending.Memoryinterleaving)"
    Write-Host "准备改为：$die" -ForegroundColor Yellow
    Write-Host "本次只改这一项，不会动其他参数。"

    $ok = Read-Host "确认修改输入 Y"
    if ($ok -notmatch '^[Yy]$') {
        Write-Host "已取消。"
        return
    }

    $attrs = @{}
    $attrs["Memoryinterleaving"] = $die
    $json = @{ Attributes = $attrs } | ConvertTo-Json -Depth 5

    Patch-Rf "/redfish/v1/Systems/1/Bios/Settings" $json

    $after = (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes
    Write-Host ""
    Write-Host "已提交。现在待生效值：$($after.Memoryinterleaving)" -ForegroundColor Green
    Write-Host "注意：需要重启服务器后才会真正生效。" -ForegroundColor Yellow
}

function Set-BmcDhcp {
    $eth = Get-Rf "/redfish/v1/Managers/1/EthernetInterfaces/eth1"

    Write-Host ""
    Write-Host "eth1 当前地址：$($eth.IPv4Addresses[0].Address)"
    Write-Host "地址来源：$($eth.IPv4Addresses[0].AddressOrigin)"
    Write-Host "警告：改成 DHCP 后，当前连接会断开。" -ForegroundColor Yellow
    Write-Host "请确认网络里有 DHCP 服务器。"

    $ok = Read-Host "确认输入 Y"
    if ($ok -notmatch '^[Yy]$') {
        Write-Host "已取消。"
        return
    }

    $json = @'
{
  "IPv4Addresses": [
    {
      "AddressOrigin": "DHCP",
      "Address": "0.0.0.0",
      "SubnetMask": "0.0.0.0",
      "Gateway": "0.0.0.0"
    }
  ]
}
'@

    Patch-Rf "/redfish/v1/Managers/1/EthernetInterfaces/eth1" $json
    Write-Host "已提交。连接即将断开，请到 DHCP 服务器查新地址。" -ForegroundColor Yellow
}

function Reset-Server {
    Write-Host ""
    Write-Host "将强制重启服务器。" -ForegroundColor Yellow
    $ok = Read-Host "确认输入 Y"
    if ($ok -notmatch '^[Yy]$') {
        Write-Host "已取消。"
        return
    }

    $json = @{ ResetType = "ForceRestart" } | ConvertTo-Json
    Post-Rf "/redfish/v1/Systems/1/Actions/ComputerSystem.Reset" $json
    Write-Host "已发送重启命令。" -ForegroundColor Green
}

function Show-Menu {
    Write-Host ""
    Write-Host "============ H3C 单步修改 ============" -ForegroundColor Cyan
    Write-Host " 1. 测试连接"
    Write-Host " 2. 查看 BIOS 当前值"
    Write-Host " 3. 查看 BIOS 待生效值"
    Write-Host " 4. 查看允许值"
    Write-Host " 5. 只改 IOMMU -> Enabled"
    Write-Host " 6. 只改 TerminalType -> VT100"
    Write-Host " 7. 只改 CorePerformanceBoost -> Enabled"
    Write-Host " 8. 只改 RDSEEDandRDRANDControl -> Enabled"
    Write-Host " 9. 只改 Memoryinterleaving -> Die（先检查是否支持）"
    Write-Host "10. 只改 DeterminismSlider -> Performance"
    Write-Host "11. 只改 XHCIController1enable(Die1) -> Enabled"
    Write-Host "12. 只改 XHCI2enable(MCM1/Die0) -> Enabled"
    Write-Host "13. 只改 XHCI3enable(MCM1/Die1) -> Enabled"
    Write-Host "14. 只改 BootOrder3 -> USB"
    Write-Host "15. 只改 BMC eth1 -> DHCP"
    Write-Host "16. 重启服务器"
    Write-Host " 0. 退出"
    Write-Host "======================================" -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------

Clear-Host
Write-Host "H3C HDM 单步修改工具" -ForegroundColor Green
Write-Host "每个菜单项只改一个参数。"
Write-Host ""

$Base = Read-Host "HDM 地址 [https://192.168.1.2]"
if ([string]::IsNullOrWhiteSpace($Base)) { $Base = "https://192.168.1.2" }
if ($Base -notmatch '^https?://') { $Base = "https://$Base" }

$User = Read-Host "用户名 [admin]"
if ([string]::IsNullOrWhiteSpace($User)) { $User = "admin" }

$secure = Read-Host "密码" -AsSecureString
$bstr   = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
    $Pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}

try {
    Connect-HDM -Base $Base -User $User -Pass $Pass
}
catch {
    Write-Host ""
    Write-Host "连接失败：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host "按回车退出..."
    [void](Read-Host)
    return
}

while ($true) {
    Show-Menu
    $choice = Read-Host "请选择"

    try {
        switch ($choice) {
            "1" { $root = Get-Rf "/redfish/v1"; Write-Host "连接正常，Redfish 版本：$($root.RedfishVersion)" -ForegroundColor Green }
            "2" { Show-BiosCurrent }
            "3" { Show-BiosPending }
            "4" { Show-BiosAllowed }
            "5" { Set-OneBios -Name "IOMMU" -Value "Enabled" }
            "6" { Set-OneBios -Name "TerminalType" -Value "VT100" }
            "7" { Set-OneBios -Name "CorePerformanceBoost" -Value "Enabled" }
            "8" { Set-OneBios -Name "RDSEEDandRDRANDControl" -Value "Enabled" }
            "9" { Set-MemoryInterleavingDie }
            "10" { Set-OneBios -Name "DeterminismSlider" -Value "Performance" }
            "11" { Set-OneBios -Name "XHCIController1enable(Die1)" -Value "Enabled" }
            "12" { Set-OneBios -Name "XHCI2enable(MCM1/Die0)" -Value "Enabled" }
            "13" { Set-OneBios -Name "XHCI3enable(MCM1/Die1)" -Value "Enabled" }
            "14" { Set-OneBios -Name "BootOrder3" -Value "USB" }
            "15" { Set-BmcDhcp }
            "16" { Reset-Server }
            "0" { Write-Host "退出。"; return }
            default { Write-Host "没有这个选项，请输入 0-16。" -ForegroundColor Yellow }
        }
    }
    catch {
        Write-Host ""
        Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red
        Write-Host "这一项没有改成，其他参数也没有动。" -ForegroundColor Yellow
    }
}
