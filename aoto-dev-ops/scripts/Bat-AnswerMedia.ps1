# scripts/Bat-AnswerMedia.ps1
# 应答盘生成：Kylin ks / Windows autounattend 渲染，并生成 FAT32 原始镜像
# （固定大小 VHD → FAT32 → 写入文件 → 卸载 → 截掉 VHD 尾部 512 字节 footer）。
# 依赖 Bat-Common 的 Write-BatLog（测试单独 dot-source 本文件时自动跳过日志）。

# 模板目录在加载时按本文件位置解析，避免调用方作用域的 $PSScriptRoot 干扰。
$script:BatAnswerTemplateDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'templates'

# 安装模板机制（Spec 4.1/4.2）：OS 默认模板、历史文件名（不参与自动发现）、各 OS 必需占位符集合。
$script:BatTemplateDefaults = @{ kylin = 'kylin-v10sp3-desktop'; windows = 'windows-server2022' }
$script:BatTemplateLegacyFileNames = @('kylin-ks.template', 'windows-autounattend.template')
$script:BatTemplateRequiredPlaceholders = @{
    kylin   = @('@@HOSTNAME@@', '@@DISK@@', '@@ROOT_PASSWORD_HASH@@', '@@SYS_USER@@', '@@SYS_PASSWORD_HASH@@', '@@SSHKEY_OPTION@@')
    windows = @('@@HOSTNAME@@', '@@DISK_INDEX@@', '@@IMAGE_NAME@@', '@@SYS_USER@@', '@@SYS_PASSWORD@@')
}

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
# 注意：必须把口令按 UTF-8 无 BOM 的精确字节写入子进程 stdin，不能附加换行/回车，
# 也不能用 PowerShell 管道（PS5.1 管道会写入“口令+CRLF”，openssl passwd -stdin 只去掉 \n，
# 导致生成的哈希实际对应“口令+\r”，控制台输入正确口令反而登录失败）。
function Get-BatCryptHash {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Password
    )

    if ($Password -match '^\$[156y]\$') { return $Password }

    $candidates = @()
    $opensslCommand = Get-Command openssl -ErrorAction SilentlyContinue
    if ($null -ne $opensslCommand) {
        $candidates += , @{ FileName = [string]$opensslCommand.Source; Arguments = 'passwd -6 -stdin' }
    }
    $wslCommand = Get-Command wsl -ErrorAction SilentlyContinue
    if ($null -ne $wslCommand) {
        $wslPath = [string]$wslCommand.Source
        if ([string]::IsNullOrWhiteSpace($wslPath)) { $wslPath = 'wsl' }
        $candidates += , @{ FileName = $wslPath; Arguments = '-e openssl passwd -6 -stdin' }
    }

    # 口令按 UTF-8 无 BOM 精确字节写入 stdin：非 ASCII 口令不被 PS5.1 默认 ASCII 损坏，且不附加 CR/LF。
    $passwordBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Password)

    # PS5.1 的 Process.StandardInput 是使用 Console.InputEncoding 且 AutoFlush=true 的 StreamWriter，
    # 访问时即会写入编码前导码：若控制台代码页为 UTF-8（带 BOM），管道开头会被插入 EF BB BF。
    # 临时切换到无 BOM 的 UTF-8，保证子进程 stdin 收到的就是口令的精确字节；结束后恢复。
    $previousInputEncoding = $null
    $inputEncodingOverridden = $false
    try {
        $previousInputEncoding = [Console]::InputEncoding
        if ($previousInputEncoding.GetPreamble().Length -ne 0) {
            [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
            $inputEncodingOverridden = $true
        }
    } catch {
        $inputEncodingOverridden = $false
    }

    try {
        foreach ($candidate in $candidates) {
            if ([string]::IsNullOrWhiteSpace($candidate.FileName)) { continue }
            $proc = $null
            try {
                $startInfo = New-Object System.Diagnostics.ProcessStartInfo
                $startInfo.FileName = $candidate.FileName
                $startInfo.Arguments = $candidate.Arguments
                $startInfo.UseShellExecute = $false
                $startInfo.CreateNoWindow = $true
                $startInfo.RedirectStandardInput = $true
                $startInfo.RedirectStandardOutput = $true
                $startInfo.RedirectStandardError = $true
                $proc = [System.Diagnostics.Process]::Start($startInfo)
                # PS5.1 的 ProcessStartInfo 没有 StandardInputEncoding，直接写原始字节流，确保无 BOM、无换行。
                # 先确认 StandardInput 的编码没有前导码，避免把 BOM 写进口令（宁可失败也不产出错误哈希）。
                $stdinWriter = $proc.StandardInput
                if ($stdinWriter.Encoding.GetPreamble().Length -ne 0) {
                    throw 'BAT_BOM_INPUT_ENCODING'
                }
                $stdin = $stdinWriter.BaseStream
                $stdin.Write($passwordBytes, 0, $passwordBytes.Length)
                $stdin.Flush()
                $stdin.Close()
                # 口令与输出都很短：先写完并关闭 stdin，再读取 stdout/stderr，避免管道缓冲区死锁。
                $stdout = $proc.StandardOutput.ReadToEnd()
                [void]$proc.StandardError.ReadToEnd()
                $proc.WaitForExit()
                if ($proc.ExitCode -ne 0) { continue }
                $hash = ([string]$stdout).Trim()
                if ([string]::IsNullOrWhiteSpace($hash)) { continue }
                if ($hash -match '^\$6\$') { return $hash }
            } catch {
                if ($_.Exception.Message -eq 'BAT_BOM_INPUT_ENCODING') {
                    throw '无法获得无 BOM 的 stdin 编码，拒绝生成可能错误的口令哈希'
                }
                continue
            } finally {
                if ($null -ne $proc) {
                    try { $proc.Dispose() } catch { }
                }
            }
        }
    } finally {
        if ($inputEncodingOverridden) {
            try { [Console]::InputEncoding = $previousInputEncoding } catch { }
        }
    }

    throw '缺少 crypt 口令生成工具（需要 WSL 或 openssl）'
}

# diskIndex → 内核盘名（0=sda、1=sdb、...）。Kylin ks 中仅作为 %pre 的优先盘提示（只映射 sd*，NVMe 等非 sd* 盘无法显式指定），
# 实际目标盘由 %pre 动态确认：排除 OEMDRV 应答盘（卷标大小写不敏感）/可移动盘/光驱/只读盘（RO=1）/iso9660/小于 1GiB 设备；
# 优先 diskIndex 对应盘，默认 sda 不可用时回退最大候选盘，非 sda 的显式优先盘不可用时直接报错中止（不静默改选其他盘）。
function Get-BatAnswerDiskName {
    param([int]$DiskIndex)
    if ($DiskIndex -lt 0 -or $DiskIndex -gt 25) { throw "diskIndex 越界：$DiskIndex" }
    return 'sd' + [string][char]([int][char]'a' + $DiskIndex)
}

# 模板发现：扫描 <TemplateDir>/*.template（默认 $script:BatAnswerTemplateDir，非递归）。
# 文件名必须匹配 <os>-<名称>.template（忽略大小写），且不在历史文件名列表；-Os 非空时只返回该 OS。
# 返回 [pscustomobject]@{ Id; Os; FileName; Path } 数组，按 Id 排序（忽略大小写）；目录不存在返回 @()。
function Get-BatTemplates {
    param(
        [string]$Os = '',
        [string]$TemplateDir = ''
    )

    $dir = $TemplateDir
    if ([string]::IsNullOrWhiteSpace($dir)) { $dir = $script:BatAnswerTemplateDir }
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }

    $filterOs = $Os.Trim().ToLowerInvariant()
    $legacyLower = @($script:BatTemplateLegacyFileNames | ForEach-Object { $_.ToLowerInvariant() })

    $found = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $dir -File -Filter '*.template')) {
        $fileName = $file.Name
        if ($legacyLower -contains $fileName.ToLowerInvariant()) { continue }
        $match = [regex]::Match($fileName, '^(kylin|windows)-(.+)\.template$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $match.Success) { continue }
        $osValue = $match.Groups[1].Value.ToLowerInvariant()
        if ($filterOs -ne '' -and $osValue -ne $filterOs) { continue }
        $found += [pscustomobject]@{
            Id       = $fileName.Substring(0, $fileName.Length - '.template'.Length)
            Os       = $osValue
            FileName = $fileName
            Path     = $file.FullName
        }
    }
    return @($found | Sort-Object -Property Id)
}

# 模板解析：-Name 为空取该 OS 默认 id；含路径分隔符或指向现存文件 → 按文件路径解析（文件名须匹配
# <os>-<名称>.template 且前缀 OS 与 -Os 一致）；否则按 id 在 Get-BatTemplates 结果中忽略大小写查找
# （允许带 .template 后缀，自动去掉）。解析成功后读取模板文本做占位符校验：
# 缺少该 OS 必需占位符或出现未知 @@[A-Z0-9_]+@@ 一律抛错（渲染不静默留下未替换占位符）。
# 返回 [pscustomobject]@{ Id; Os; FileName; Path }（Path 为绝对路径）；失败 throw。
function Resolve-BatTemplate {
    param(
        [Parameter(Mandatory = $true)][string]$Os,
        [AllowEmptyString()][string]$Name = '',
        [string]$TemplateDir = ''
    )

    $os = $Os.Trim().ToLowerInvariant()
    if ($os -ne 'kylin' -and $os -ne 'windows') {
        throw "不支持的系统：$Os（支持 kylin / windows）"
    }

    $name = ([string]$Name).Trim()
    if ([string]::IsNullOrEmpty($name)) {
        $name = [string]$script:BatTemplateDefaults[$os]
    }

    $resolved = $null
    $isPath = ($name.IndexOf('\') -ge 0) -or ($name.IndexOf('/') -ge 0) -or (Test-Path -LiteralPath $name -PathType Leaf)
    if ($isPath) {
        if (-not (Test-Path -LiteralPath $name -PathType Leaf)) {
            throw "模板文件不存在：$Name"
        }
        $fileName = [System.IO.Path]::GetFileName($name)
        $match = [regex]::Match($fileName, '^(kylin|windows)-(.+)\.template$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $match.Success) {
            throw "模板文件名不符合 <os>-<名称>.template 命名规则：$fileName"
        }
        $actualOs = $match.Groups[1].Value.ToLowerInvariant()
        if ($actualOs -ne $os) {
            throw "模板与操作系统不匹配：$fileName 属于 $actualOs，当前 -Os $os"
        }
        $resolved = [pscustomobject]@{
            Id       = $fileName.Substring(0, $fileName.Length - '.template'.Length)
            Os       = $actualOs
            FileName = $fileName
            Path     = [System.IO.Path]::GetFullPath($name)
        }
    } else {
        $lookup = $name
        if ($lookup.EndsWith('.template', [System.StringComparison]::OrdinalIgnoreCase)) {
            $lookup = $lookup.Substring(0, $lookup.Length - '.template'.Length)
        }
        $candidates = @(Get-BatTemplates -Os $os -TemplateDir $TemplateDir)
        foreach ($candidate in $candidates) {
            if ($candidate.Id -ieq $lookup) {
                $resolved = $candidate
                break
            }
        }
        if ($null -eq $resolved) {
            $available = @($candidates | ForEach-Object { $_.Id })
            $availableText = if ($available.Count -gt 0) { ($available -join '、') } else { '（无）' }
            throw "未找到模板：$Name（操作系统 $os；可用模板：$availableText）"
        }
    }

    # 占位符校验：必需占位符必须齐全，且不允许出现未知 @@[A-Z0-9_]+@@。
    $text = [System.IO.File]::ReadAllText($resolved.Path, [System.Text.Encoding]::UTF8)
    $placeholders = @([regex]::Matches($text, '@@[A-Z0-9_]+@@') | ForEach-Object { $_.Value } | Sort-Object -Unique)
    $required = @($script:BatTemplateRequiredPlaceholders[$os])
    $missing = @($required | Where-Object { $placeholders -notcontains $_ })
    if ($missing.Count -gt 0) {
        throw "模板 $($resolved.Id) 缺少必需占位符：$($missing -join '、')"
    }
    $unknown = @($placeholders | Where-Object { $required -notcontains $_ })
    if ($unknown.Count -gt 0) {
        throw "模板 $($resolved.Id) 包含未知占位符：$($unknown -join '、')"
    }
    return $resolved
}

# 渲染 Kylin kickstart：口令以 SHA-512 crypt 写入，绝不出现明文；
# 系统用户名 SysUser 必须是普通用户，不能为 root（root 口令只由 RootPassword 通过 rootpw 设置），
# 否则会同时生成 rootpw 与 user --name=root，故在校验阶段直接抛错；
# @@DISK@@ 渲染为 %pre 的优先盘（PREFERRED），分区命令由 %pre 写入 /tmp/bat-disk.ks 后 %include 引入。
function New-BatKylinKs {
    param(
        [Parameter(Mandatory = $true)][string]$Hostname,
        [Parameter(Mandatory = $true)][string]$SysUser,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$SysPassword,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RootPassword,
        [AllowEmptyString()][string]$SshPublicKey = '',
        [int]$DiskIndex = 0,
        [string]$TemplatePath = ''
    )

    if ($SysUser.Trim() -ieq 'root') {
        throw '系统用户名 sysUser 不能为 root（root 口令由 rootPassword 设置），请配置普通用户（如 kylin）'
    }

    $disk = Get-BatAnswerDiskName -DiskIndex $DiskIndex
    $rootHash = Get-BatCryptHash -Password $RootPassword
    $userHash = Get-BatCryptHash -Password $SysPassword

    $sshOption = ''
    if (-not [string]::IsNullOrWhiteSpace($SshPublicKey)) {
        if ($SshPublicKey -match '["\r\n]') { throw 'SshPublicKey 含非法字符' }
        $sshOption = ' --sshkey="' + $SshPublicKey + '"'
    }

    $resolved = Resolve-BatTemplate -Os kylin -Name $TemplatePath
    try {
        $template = [System.IO.File]::ReadAllText($resolved.Path, [System.Text.Encoding]::UTF8)
    } catch {
        throw ("缺少应答模板文件：{0}（{1}）" -f $resolved.Path, $_.Exception.Message)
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
        [int]$DiskIndex = 0,
        [string]$TemplatePath = ''
    )

    $resolved = Resolve-BatTemplate -Os windows -Name $TemplatePath
    try {
        $template = [System.IO.File]::ReadAllText($resolved.Path, [System.Text.Encoding]::UTF8)
    } catch {
        throw ("缺少应答模板文件：{0}（{1}）" -f $resolved.Path, $_.Exception.Message)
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
        [Parameter(Mandatory = $true)]$Secrets,
        [string]$TemplatePath = ''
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
            $ks = New-BatKylinKs -Hostname $hostname -SysUser $sysUser -SysPassword $sysPassword -RootPassword $rootPassword -SshPublicKey $sshPublicKey -DiskIndex $diskIndex -TemplatePath $TemplatePath
            New-BatFatImage -Path $Path -Label 'OEMDRV' -Files @{ 'ks.cfg' = $ks }
        }
        'windows' {
            $imageName = [string](Get-BatAnswerValue -Config $HostConfig -Name 'imageName' -Default 'Windows Server 2022 SERVERSTANDARD')
            if ([string]::IsNullOrWhiteSpace($imageName)) { $imageName = 'Windows Server 2022 SERVERSTANDARD' }
            $xml = New-BatWindowsUnattend -Hostname $hostname -SysUser $sysUser -SysPassword $sysPassword -ImageName $imageName -DiskIndex $diskIndex -TemplatePath $TemplatePath
            New-BatFatImage -Path $Path -Label 'ANSWER' -Files @{ 'autounattend.xml' = $xml }
        }
        default { throw "不支持的系统：$Os" }
    }
}
