#requires -Version 5.1
<#
H3C HDM 单步修改工具（PowerShell 5.1）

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
# 诊断：只读，不修改任何参数
# ---------------------------------------------------------------------------

function Get-BiosRegistry {
    $bios  = Get-Rf "/redfish/v1/Systems/1/Bios"
    $regId = $bios.AttributeRegistry

    $ids = @()
    if (-not [string]::IsNullOrWhiteSpace($regId)) {
        $ids += (($regId -split "/")[-1])
    }

    try {
        $regs = Get-Rf "/redfish/v1/Registries"
        foreach ($m in $regs.Members) {
            $id = $m.'@odata.id'
            if ($id) {
                $tail = ($id -split "/")[-1]
                if ($ids -notcontains $tail) { $ids += $tail }
            }
        }
    }
    catch {
        Write-Host "读取 /redfish/v1/Registries 失败：$($_.Exception.Message)" -ForegroundColor Yellow
    }

    foreach ($id in $ids) {
        $paths = @(
            "/redfish/v1/Registries/$id",
            "/redfish/v1/RegistryStore/registries/$id",
            "/redfish/v1/RegistryStore/registries/en/$id"
        )
        foreach ($p in $paths) {
            try {
                $reg   = Get-Rf $p
                $attrs = @($reg.RegistryEntries.Attributes)
                if ($attrs.Count -gt 0) {
                    $isBios = $attrs | Where-Object {
                        $_.AttributeName -in @("IOMMU", "BootMode", "BootOrder1")
                    }
                    if ($isBios) { return $reg }
                }
            }
            catch { }
        }
    }

    throw "没有找到包含 BIOS 属性的注册表。请把上面的 Registries 列表发我。"
}

Write-Host "H3C BIOS 允许值诊断（只读）" -ForegroundColor Green
Write-Host ""

$bios = Get-Rf "/redfish/v1/Systems/1/Bios"
Write-Host "BIOS AttributeRegistry：$($bios.AttributeRegistry)"
Write-Host ""

Write-Host "Registries 集合：" -ForegroundColor Cyan
try {
    $regs = Get-Rf "/redfish/v1/Registries"
    foreach ($m in $regs.Members) {
        Write-Host "  $($m.'@odata.id')"
    }
}
catch {
    Write-Host "  读取失败：$($_.Exception.Message)" -ForegroundColor Yellow
}

$reg = $null
try {
    $reg = Get-BiosRegistry
    Write-Host ""
    Write-Host "找到 BIOS 注册表：$($reg.Id)" -ForegroundColor Green
}
catch {
    Write-Host ""
    Write-Host $_.Exception.Message -ForegroundColor Red
}

if ($reg) {
    $names = @(
        "IOMMU",
        "TerminalType",
        "CorePerformanceBoost",
        "RDSEEDandRDRANDControl",
        "Memoryinterleaving",
        "DeterminismSlider",
        "BootOrder1",
        "BootOrder2",
        "BootOrder3",
        "BootOrder4",
        "XHCIController1enable(Die1)",
        "XHCI2enable(MCM1/Die0)",
        "XHCI3enable(MCM1/Die1)"
    )

    Write-Host ""
    Write-Host "当前值与允许值：" -ForegroundColor Cyan
    foreach ($n in $names) {
        $cur = $bios.Attributes.$n
        $a   = $reg.RegistryEntries.Attributes |
            Where-Object { $_.AttributeName -ieq $n } |
            Select-Object -First 1

        Write-Host ""
        Write-Host "$n"
        Write-Host "  当前：$cur"
        if ($a) {
            $vals = @($a.Value | ForEach-Object { $_.ValueName })
            Write-Host "  允许：$($vals -join ' | ')"
        }
        else {
            Write-Host "  允许：（注册表中没有这个属性）" -ForegroundColor Yellow
        }
    }
}

Write-Host ""
Write-Host "启动配置：" -ForegroundColor Cyan
$sys = Get-Rf "/redfish/v1/Systems/1"
$sys.Boot | ConvertTo-Json -Depth 6
