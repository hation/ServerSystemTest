# scripts/Bat-AnswerMedia.ps1
# 应答盘生成：Kylin ks / Windows autounattend 渲染，并生成 FAT32 原始镜像
# （固定大小 VHD → FAT32 → 写入文件 → 卸载 → 截掉 VHD 尾部 512 字节 footer）。
# 依赖 Bat-Common 的 Write-BatLog（测试单独 dot-source 本文件时自动跳过日志）。

# 模板目录在加载时按本文件位置解析，避免调用方作用域的 $PSScriptRoot 干扰。
$script:BatAnswerTemplateDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'templates'

# 是否以管理员身份运行；镜像生成需要管理员权限。
function Test-BatAdmin {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 本任务内的日志包装：Bat-Common 未加载时静默跳过，保证可被测试单独 dot-source。
function Write-BatAnswerLog {
    param(
        [string]$Message,
        [string]$Level = 'INFO'
    )
    if ($null -ne (Get-Command Write-BatLog -ErrorAction SilentlyContinue)) {
        Write-BatLog -Message $Message -Level $Level
    }
}

# 生成 SHA-512 crypt 口令哈希；明文仅通过 stdin 传入子进程，不进入 argv/日志。
# 已形如 $5$/$6$/$y$ 的输入视为预哈希直接返回。
function Get-BatCryptHash {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Password
    )

    if ($Password -match '^\$[156y]\$') { return $Password }

    $candidates = @()
    if ($null -ne (Get-Command openssl -ErrorAction SilentlyContinue)) {
        $candidates += , @{ Command = 'openssl'; Arguments = @('passwd', '-6', '-stdin') }
    }
    if ($null -ne (Get-Command wsl -ErrorAction SilentlyContinue)) {
        $candidates += , @{ Command = 'wsl'; Arguments = @('-e', 'openssl', 'passwd', '-6', '-stdin') }
    }

    # 管道传给原生程序时按 UTF-8 无 BOM 编码，避免 PS5.1 默认 ASCII 静默损坏非 ASCII 口令。
    $previousEncoding = $OutputEncoding
    try {
        $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        foreach ($candidate in $candidates) {
            $output = $null
            $exitCode = 1
            try {
                $output = $Password | & $candidate.Command @($candidate.Arguments) 2>$null
                $exitCode = $LASTEXITCODE
            } catch {
                continue
            }
            if ($exitCode -ne 0) { continue }
            $hash = [string](@($output)[0])
            if ([string]::IsNullOrWhiteSpace($hash)) { continue }
            $hash = $hash.Trim()
            if ($hash -match '^\$6\$') { return $hash }
        }
    } finally {
        $OutputEncoding = $previousEncoding
    }

    throw '缺少 crypt 口令生成工具（需要 WSL 或 openssl）'
}

# diskIndex → 内核盘名（0=sda、1=sdb、...）。
function Get-BatAnswerDiskName {
    param([int]$DiskIndex)
    if ($DiskIndex -lt 0 -or $DiskIndex -gt 25) { throw "diskIndex 越界：$DiskIndex" }
    return 'sd' + [string][char]([int][char]'a' + $DiskIndex)
}

# 渲染 Kylin kickstart：口令以 SHA-512 crypt 写入，绝不出现明文。
function New-BatKylinKs {
    param(
        [Parameter(Mandatory = $true)][string]$Hostname,
        [Parameter(Mandatory = $true)][string]$SysUser,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$SysPassword,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RootPassword,
        [AllowEmptyString()][string]$SshPublicKey = '',
        [int]$DiskIndex = 0
    )

    $disk = Get-BatAnswerDiskName -DiskIndex $DiskIndex
    $rootHash = Get-BatCryptHash -Password $RootPassword
    $userHash = Get-BatCryptHash -Password $SysPassword

    $sshOption = ''
    if (-not [string]::IsNullOrWhiteSpace($SshPublicKey)) {
        if ($SshPublicKey -match '["\r\n]') { throw 'SshPublicKey 含非法字符' }
        $sshOption = ' --sshkey="' + $SshPublicKey + '"'
    }

    $templatePath = Join-Path $script:BatAnswerTemplateDir 'kylin-ks.template'
    try {
        $template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
    } catch {
        throw ("缺少应答模板文件：{0}（{1}）" -f $templatePath, $_.Exception.Message)
    }

    $rendered = $template.
        Replace('@@HOSTNAME@@', $Hostname).
        Replace('@@DISK@@', $disk).
        Replace('@@ROOT_PASSWORD_HASH@@', $rootHash).
        Replace('@@SYS_USER@@', $SysUser).
        Replace('@@SYS_PASSWORD_HASH@@', $userHash).
        Replace('@@SSHKEY_OPTION@@', $sshOption)
    return $rendered
}

# 渲染 Windows autounattend；Windows 无人值守要求明文 AdministratorPassword，仅写入盘内文件。
function New-BatWindowsUnattend {
    param(
        [Parameter(Mandatory = $true)][string]$Hostname,
        [Parameter(Mandatory = $true)][string]$SysUser,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$SysPassword,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ImageName,
        [int]$DiskIndex = 0
    )

    $templatePath = Join-Path $script:BatAnswerTemplateDir 'windows-autounattend.template'
    try {
        $template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
    } catch {
        throw ("缺少应答模板文件：{0}（{1}）" -f $templatePath, $_.Exception.Message)
    }

    $rendered = $template.
        Replace('@@HOSTNAME@@', [System.Security.SecurityElement]::Escape($Hostname)).
        Replace('@@DISK_INDEX@@', [string]$DiskIndex).
        Replace('@@IMAGE_NAME@@', [System.Security.SecurityElement]::Escape($ImageName)).
        Replace('@@SYS_USER@@', [System.Security.SecurityElement]::Escape($SysUser)).
        Replace('@@SYS_PASSWORD@@', [System.Security.SecurityElement]::Escape($SysPassword))
    return $rendered
}

# 从 Z 向前找未被占用的盘符。
function Get-BatAnswerFreeDriveLetter {
    for ($code = [int][char]'Z'; $code -ge [int][char]'P'; $code--) {
        $letter = [string][char]$code
        if (-not (Test-Path -LiteralPath "${letter}:\")) { return $letter }
    }
    throw '没有可用的空闲盘符'
}

# 写入并执行 diskpart 脚本，返回退出码与输出。
function Invoke-BatAnswerDiskpart {
    param(
        [Parameter(Mandatory = $true)][string[]]$Lines,
        [Parameter(Mandatory = $true)][string]$ScriptPath
    )
    $text = (($Lines -join "`r`n") + "`r`n")
    # diskpart 按 ANSI 解析脚本；用系统默认编码避免 TEMP 路径含中文时解析失败。
    [System.IO.File]::WriteAllText($ScriptPath, $text, [System.Text.Encoding]::Default)
    $output = & diskpart /s $ScriptPath 2>&1
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($output | Out-String)
    }
}

# 生成 FAT32 原始镜像：固定 VHD → FAT32 → 复制文件 → 卸载 → 截掉 512 字节 footer。
function New-BatFatImage {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][hashtable]$Files,
        [int]$SizeMB = 64
    )

    if (-not (Test-BatAdmin)) { throw '生成应答盘镜像需要管理员权限' }
    $labelText = $Label.ToUpperInvariant()
    if ($labelText -notmatch '^[A-Z0-9_-]{1,11}$') {
        throw "卷标非法（仅允许 A-Z 0-9 _ -，长度 1-11）：$Label"
    }

    $vhd = $Path + '.vhd'
    $parent = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    if (Test-Path -LiteralPath $vhd) { Remove-Item -LiteralPath $vhd -Force }

    $letter = Get-BatAnswerFreeDriveLetter
    $drive = "${letter}:"
    $attachScript = Join-Path $env:TEMP ("bat-ans-attach-" + [guid]::NewGuid().ToString('N') + '.txt')
    $detachScript = Join-Path $env:TEMP ("bat-ans-detach-" + [guid]::NewGuid().ToString('N') + '.txt')

    try {
        Write-BatAnswerLog -Message ("创建应答盘镜像 {0}（{1} MB，卷标 {2}）" -f $Path, $SizeMB, $labelText)
        $attachLines = @(
            "create vdisk file=`"$vhd`" maximum=$SizeMB type=fixed",
            "select vdisk file=`"$vhd`"",
            'attach vdisk',
            'create partition primary',
            "format fs=fat32 quick label=$labelText",
            "assign letter=$letter",
            'exit'
        )
        $attachResult = Invoke-BatAnswerDiskpart -Lines $attachLines -ScriptPath $attachScript
        if ($attachResult.ExitCode -ne 0) {
            throw ("diskpart 创建/格式化应答盘失败（exit={0}）" -f $attachResult.ExitCode)
        }

        $ready = $false
        for ($i = 0; $i -lt 40; $i++) {
            if (Test-Path -LiteralPath "${letter}:\") { $ready = $true; break }
            Start-Sleep -Milliseconds 250
        }
        if (-not $ready) { throw "应答盘符未就绪：$drive" }

        foreach ($name in $Files.Keys) {
            $relative = ([string]$name).Replace('/', '\')
            $dest = Join-Path $drive $relative
            $destDir = Split-Path -Parent $dest
            if (-not [string]::IsNullOrWhiteSpace($destDir) -and -not (Test-Path -LiteralPath $destDir)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            [System.IO.File]::WriteAllText($dest, [string]$Files[$name], (New-Object System.Text.UTF8Encoding($false)))
        }
    } catch {
        # 失败路径无条件 best-effort 卸载：attach 可能已部分生效（VHD 已挂载但后续步骤失败）。
        $originalError = $_
        try {
            $cleanup = Invoke-BatAnswerDiskpart -Lines @("select vdisk file=`"$vhd`"", 'detach vdisk', 'exit') -ScriptPath $detachScript
            if ($cleanup.ExitCode -ne 0) {
                Write-BatAnswerLog -Message ("应答盘异常清理 detach 失败（exit={0}）" -f $cleanup.ExitCode) -Level WARN
            }
        } catch {
            Write-BatAnswerLog -Message ("应答盘异常清理 detach 异常：{0}" -f $_.Exception.Message) -Level WARN
        }
        Remove-Item -LiteralPath $vhd -Force -ErrorAction SilentlyContinue
        throw $originalError
    } finally {
        Remove-Item -LiteralPath $attachScript, $detachScript -Force -ErrorAction SilentlyContinue
    }

    try {
        # 卸载加固：最多 3 次尝试，每次先 select/remove 盘符（忽略该步失败）再 detach。
        $gone = $false
        $lastExit = $null
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            $detachLines = @(
                "select vdisk file=`"$vhd`"",
                "select volume $letter",
                "remove letter=$letter",
                'detach vdisk',
                'exit'
            )
            $detachResult = Invoke-BatAnswerDiskpart -Lines $detachLines -ScriptPath $detachScript
            $lastExit = $detachResult.ExitCode

            for ($i = 0; $i -lt 20; $i++) {
                if (-not (Test-Path -LiteralPath "${letter}:\")) { $gone = $true; break }
                Start-Sleep -Milliseconds 250
            }
            if ($gone) { break }
            Start-Sleep -Seconds 1
        }
        if (-not $gone) { throw ("卸载应答盘 VHD 失败（exit={0}）" -f $lastExit) }

        # 截掉固定 VHD 尾部 512 字节 footer，得到裸 FAT 镜像。
        $stream = [System.IO.File]::Open($vhd, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        try {
            $length = $stream.Length
            if ($length -le 512) { throw 'VHD 大小异常，无法截断 footer' }
            $stream.SetLength($length - 512)
        } finally {
            $stream.Dispose()
        }
        Move-Item -LiteralPath $vhd -Destination $Path -Force
    } catch {
        Remove-Item -LiteralPath $vhd -Force -ErrorAction SilentlyContinue
        throw
    } finally {
        Remove-Item -LiteralPath $detachScript -Force -ErrorAction SilentlyContinue
        # 兜底清理中间 VHD；成功路径 Move-Item 后已不存在，不会误删最终镜像。
        Remove-Item -LiteralPath $vhd -Force -ErrorAction SilentlyContinue
    }

    Write-BatAnswerLog -Message ("应答盘镜像已生成：{0}" -f $Path)
}

# 读取 hashtable / pscustomobject 属性；缺失时返回默认值。
function Get-BatAnswerValue {
    param($Config, [string]$Name, $Default = $null)
    if ($null -eq $Config) { return $Default }
    if ($Config -is [System.Collections.IDictionary]) {
        if ($Config.Contains($Name)) { return $Config[$Name] }
        return $Default
    }
    if ($Config.PSObject.Properties.Name -contains $Name) { return $Config.$Name }
    return $Default
}

# 应答盘入口：按系统渲染对应应答文件并生成镜像。
function New-BatAnswerImage {
    param(
        [Parameter(Mandatory = $true)][string]$Os,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$HostConfig,
        [Parameter(Mandatory = $true)]$Secrets
    )

    $hostname = [string](Get-BatAnswerValue -Config $HostConfig -Name 'hostname' -Default '')
    if ([string]::IsNullOrWhiteSpace($hostname)) { throw '缺少主机名' }
    $diskIndex = [int](Get-BatAnswerValue -Config $HostConfig -Name 'diskIndex' -Default 0)
    $sysUser = [string](Get-BatAnswerValue -Config $Secrets -Name 'sysUser' -Default '')
    $sysPassword = [string](Get-BatAnswerValue -Config $Secrets -Name 'sysPassword' -Default '')
    $rootPassword = [string](Get-BatAnswerValue -Config $Secrets -Name 'rootPassword' -Default '')
    $sshPublicKey = [string](Get-BatAnswerValue -Config $Secrets -Name 'sshPublicKey' -Default '')

    if ([string]::IsNullOrWhiteSpace($sysUser)) { throw '缺少系统用户名 sysUser' }
    if ([string]::IsNullOrWhiteSpace($sysPassword)) { throw '缺少系统口令 sysPassword' }

    switch ($Os.ToLowerInvariant()) {
        'kylin' {
            if ([string]::IsNullOrWhiteSpace($rootPassword)) { throw '缺少 root 口令 rootPassword' }
            $ks = New-BatKylinKs -Hostname $hostname -SysUser $sysUser -SysPassword $sysPassword -RootPassword $rootPassword -SshPublicKey $sshPublicKey -DiskIndex $diskIndex
            New-BatFatImage -Path $Path -Label 'OEMDRV' -Files @{ 'ks.cfg' = $ks }
        }
        'windows' {
            $imageName = [string](Get-BatAnswerValue -Config $HostConfig -Name 'imageName' -Default 'Windows Server 2022 SERVERSTANDARD')
            if ([string]::IsNullOrWhiteSpace($imageName)) { $imageName = 'Windows Server 2022 SERVERSTANDARD' }
            $xml = New-BatWindowsUnattend -Hostname $hostname -SysUser $sysUser -SysPassword $sysPassword -ImageName $imageName -DiskIndex $diskIndex
            New-BatFatImage -Path $Path -Label 'ANSWER' -Files @{ 'autounattend.xml' = $xml }
        }
        default { throw "不支持的系统：$Os" }
    }
}
