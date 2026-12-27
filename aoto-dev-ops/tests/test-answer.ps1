# tests/test-answer.ps1
# 应答盘生成（Bat-AnswerMedia.ps1）契约测试：Kylin ks / Windows autounattend 渲染与 FAT 原始镜像。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-answer.ps1
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"

# 预哈希口令：以 $6$ 开头会被 Get-BatCryptHash 直接返回，测试不依赖 WSL/openssl。
$fakeHash = '$6$fakefake$fakefakefakefakefakefakefakefakefakefakefakefakefakefake'

$ks = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -RootPassword $fakeHash -SshPublicKey '' -DiskIndex 0
Assert-True ($ks -match 'network --bootproto=dhcp --hostname=node-012') 'ks 应写入 DHCP 与主机名'
Assert-True ($ks -match '%pre --interpreter=/bin/bash') 'ks 应通过 %pre bash 脚本动态选盘'
Assert-True ($ks -match '(?m)^%pre --interpreter=/bin/bash[^\r\n]*--erroronfail') '%pre 应启用 --erroronfail'
Assert-True ($ks -match 'PREFERRED="sda"') 'diskIndex=0 应作为 %pre 的优先盘 sda'
Assert-True ($ks -notmatch 'ignoredisk --only-use=sda') 'ks 不应再写死静态 ignoredisk sda'
Assert-True ($ks -notmatch 'bootloader --boot-drive=sda') 'ks 不应再写死静态 bootloader 引导盘 sda'
Assert-True ($ks -notmatch '--drives=sda') 'ks 不应再写死静态 clearpart --drives=sda'
Assert-True ($ks -notmatch '--ondisk=sda') 'ks 不应再写死静态 part --ondisk=sda'
Assert-True ($ks -match '(?m)^%include /tmp/bat-disk\.ks\s*$') 'ks 应 %include %pre 生成的 /tmp/bat-disk.ks'
Assert-True ($ks -notmatch '@@DISK@@') '渲染后不应残留 @@DISK@@ 占位符'
Assert-True ($ks -match 'user --name=deploy') 'ks 应创建系统用户'
Assert-True ($ks -notmatch 'S3cret!') 'ks 不应包含明文用户口令'
Assert-True ($ks -match '(?m)^rootpw --iscrypted \$6\$') 'root 口令应为 SHA-512 crypt'
Assert-True ($ks -match 'user --name=deploy .*--iscrypted') '用户口令应加密'
Assert-True ($ks -match '/boot/efi') 'ks 应写入 /boot/efi（UEFI ESP）分区'

$ksDisk1 = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -RootPassword $fakeHash -SshPublicKey '' -DiskIndex 1
Assert-True ($ksDisk1 -match 'PREFERRED="sdb"') 'diskIndex=1 应作为 %pre 的优先盘 sdb'

$xml = New-BatWindowsUnattend -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -ImageName 'Windows Server 2022 SERVERSTANDARD' -DiskIndex 0
[xml]$xml | Out-Null
Assert-True ($xml -match '<ComputerName>node-012</ComputerName>') 'autounattend 应设置主机名'
Assert-True ($xml -match 'China Standard Time') '时区应为中国标准时间'
Assert-True ($xml -match 'Windows Server 2022 SERVERSTANDARD') '镜像名应写入'
Assert-True ($xml -match '<DiskID>0</DiskID>') 'diskIndex=0 应写入 DiskID 0'

# 模板契约（Spec 5.7 / 5.8 UEFI）：桌面版为 Kylin 默认模板
$ksTemplate = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '../templates/kylin-v10sp3-desktop.template'), [System.Text.Encoding]::UTF8)
Assert-True ($ksTemplate -match '(?m)^lang zh_CN.UTF-8') 'ks 模板语言应为 zh_CN.UTF-8'
Assert-True ($ksTemplate -match '(?m)^selinux --enforcing') 'ks 模板应启用 SELinux enforcing'
Assert-True ($ksTemplate -match 'firewall --enabled --service=ssh') 'ks 模板应启用防火墙并放行 ssh'
Assert-True ($ksTemplate -match '/boot/efi') 'ks 模板应包含 /boot/efi 分区'
Assert-True ($ksTemplate -match 'OEMDRV') 'ks 模板应包含 OEMDRV 应答盘排除逻辑'
Assert-True ($ksTemplate -match 'ignoredisk --only-use=\$target') 'ks 模板应动态写入 ignoredisk'
Assert-True ($ksTemplate -match 'clearpart --all --initlabel --drives=\$target') 'ks 模板应动态写入 clearpart'
Assert-True ($ksTemplate -match 'part /boot/efi .*--ondisk=\$target') 'ks 模板分区应动态写入 --ondisk'
Assert-True ($ksTemplate -match 'bootloader --boot-drive=\$target') 'ks 模板应动态写入 bootloader 引导盘'
Assert-True ($ksTemplate -match '(?m)^%include /tmp/bat-disk\.ks\s*$') 'ks 模板应 %include 动态分区文件'
Assert-True ($ksTemplate -notmatch 'ignoredisk --only-use=@@DISK@@') 'ks 模板不应再写死静态 ignoredisk'

# %pre / %end 配对，且 %include 位于 %end 之后并在顶层（不是 %pre 内容）
foreach ($doc in @(@{ Name = '渲染 ks'; Text = $ks }, @{ Name = 'ks 模板'; Text = $ksTemplate })) {
    $t = $doc.Text
    $preMatch = [regex]::Match($t, '(?m)^%pre --interpreter=/bin/bash[^\r\n]*$')
    $endMatch = $null
    $includeMatch = $null
    if ($preMatch.Success) {
        $afterPre = $t.Substring($preMatch.Index)
        $endMatch = [regex]::Match($afterPre, '(?m)^%end[ \t]*\r?$')
        if ($endMatch.Success) {
            $afterEnd = $afterPre.Substring($endMatch.Index)
            $includeMatch = [regex]::Match($afterEnd, '(?m)^%include /tmp/bat-disk\.ks[ \t]*\r?$')
        }
    }
    Assert-True ($preMatch.Success) "$($doc.Name) 应包含 %pre --interpreter=/bin/bash"
    Assert-True ($null -ne $endMatch -and $endMatch.Success) "$($doc.Name) 应存在与 %pre 配对的 %end"
    $preBody = if ($null -ne $endMatch -and $endMatch.Success) { $t.Substring($preMatch.Index, $endMatch.Index) } else { '' }
    Assert-True ($preBody -notmatch '(?m)^\s*%include') "$($doc.Name) %include 不应位于 %pre 内容中"
    Assert-True ($null -ne $includeMatch -and $includeMatch.Success) "$($doc.Name) %include /tmp/bat-disk.ks 应位于 %end 之后（顶层）"
}

# 图形界面契约：安装 UKUI 桌面环境（Server with UKUI GUI），默认图形启动
foreach ($doc in @(@{ Name = '渲染 ks'; Text = $ks }, @{ Name = 'ks 模板'; Text = $ksTemplate })) {
    $t = $doc.Text
    Assert-True ($t -match '(?m)^@\^kylin-desktop-environment[ \t]*\r?$') "$($doc.Name) 应安装 kylin-desktop-environment（Server with UKUI GUI）"
    Assert-True ($t -notmatch '@\^minimal-environment') "$($doc.Name) 不应再安装 minimal-environment"
    Assert-True ($t -match '(?m)^openssh-server[ \t]*\r?$') "$($doc.Name) 应保留 openssh-server"
    $postMatch = [regex]::Match($t, '(?m)^%post(?:[ \t][^\r\n]*)?$')
    $postEndOk = $false
    $postBody = ''
    if ($postMatch.Success) {
        $afterPost = $t.Substring($postMatch.Index + $postMatch.Length)
        $postEnd = [regex]::Match($afterPost, '(?m)^%end[ \t]*\r?$')
        if ($postEnd.Success) {
            $postBody = $afterPost.Substring(0, $postEnd.Index)
            $postEndOk = $true
        }
    }
    Assert-True $postMatch.Success "$($doc.Name) 应包含 %post 段"
    Assert-True $postEndOk "$($doc.Name) 应存在与 %post 配对的 %end"
    Assert-True ($postBody -match '(?m)^systemctl set-default graphical\.target[ \t]*\r?$') "$($doc.Name) %post 应设置默认图形启动 graphical.target"
}

# 复审修复契约：RO/iso9660 过滤、OEMDRV 大小写不敏感、非 sda 优先盘不可用不静默回退、第 5 次失败后不再 sleep
Assert-True ($ksTemplate -cmatch 'lsblk -dn -o NAME,TYPE,RM,RO') 'ks 模板 lsblk 应读取 RO 列'
Assert-True ($ksTemplate -cmatch 'while read -r name type rm ro') 'ks 模板应解析 RO 列'
Assert-True ($ksTemplate -cmatch '\[ "\$ro" = "0" \] \|\| continue') 'ks 模板应排除只读设备（RO=1）'
Assert-True ($ksTemplate -cmatch 'lsblk -dn -o FSTYPE .*\| grep -qxi "iso9660"') 'ks 模板应仅检查整盘自身 FSTYPE（-d）排除 iso9660 设备，避免分区误排除整盘'
Assert-True ($ksTemplate -cnotmatch 'lsblk -n -o FSTYPE') 'ks 模板不应再用不带 -d 的 lsblk 检查 FSTYPE'
Assert-True ($ksTemplate -cmatch 'grep -qxi "OEMDRV"') 'ks 模板 OEMDRV 卷标匹配应大小写不敏感'
Assert-True ($ksTemplate -cnotmatch 'grep -qx "OEMDRV"') 'ks 模板 OEMDRV 卷标匹配不应区分大小写'
Assert-True ($ksTemplate -cmatch '(?s)if \[ "\$PREFERRED" = "sda" \]; then\s+target="\$best"\s+else\s+.*?return 1') 'ks 模板仅 PREFERRED=sda 时可回退最大候选盘，非 sda 应失败'
Assert-True ($ksTemplate -cmatch '(?s)if \[ "\$PREFERRED" != "sda" \]; then\s+echo "BAT-ERROR: 指定的优先盘 \$PREFERRED 不可用（可能为应答盘/可移动盘/光驱/只读盘/iso9660/小于 1GiB 或不存在），为避免误装到其他盘已中止"') 'ks 模板非 sda 优先盘不可用时应明确报错且不改选其他盘（原因与默认 sda 文案一致，含只读盘/iso9660）'
Assert-True ($ksTemplate -cmatch '(?m)^preferred_refused_logged=0') 'ks 模板应初始化 preferred_refused_logged 标志'
Assert-True ($ksTemplate -cmatch '(?s)if \[ "\$preferred_refused_logged" = "0" \]; then\s+echo "BAT preferred disk \$PREFERRED is not eligible; refusing to fall back"\s+preferred_refused_logged=1') 'ks 模板优先盘拒绝提示应仅首次打印（重试时不重复打印 5 次）'
Assert-True ($ksTemplate -cmatch 'if \[ "\$i" -lt 5 \]; then\s+sleep 2') 'ks 模板第 5 次失败后不应再 sleep'

# ---- 安装模板机制（Spec 4.1/4.2）：minimal 模板契约 ----
$ksMinimalTemplate = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '../templates/kylin-v10sp3-minimal.template'), [System.Text.Encoding]::UTF8)
Assert-True ($ksMinimalTemplate -match '(?m)^@\^minimal-environment[ \t]*\r?$') 'minimal 模板应安装 minimal-environment'
Assert-True ($ksMinimalTemplate -match '(?m)^openssh-server[ \t]*\r?$') 'minimal 模板应保留 openssh-server'
Assert-True ($ksMinimalTemplate -notmatch '@\^kylin-desktop-environment') 'minimal 模板不应安装 kylin-desktop-environment'
Assert-True ($ksMinimalTemplate -notmatch '(?m)^%post[ \t\r]') 'minimal 模板不应包含 %post 段'
Assert-True ($ksMinimalTemplate -match '%pre --interpreter=/bin/bash') 'minimal 模板应保留 %pre 动态选盘'
Assert-True ($ksMinimalTemplate -match '(?m)^%include /tmp/bat-disk\.ks') 'minimal 模板应 %include 动态分区文件'
Assert-True ($ksMinimalTemplate -match '/boot/efi') 'minimal 模板应包含 /boot/efi 分区'
Assert-True ($ksMinimalTemplate -match 'OEMDRV') 'minimal 模板应包含 OEMDRV 应答盘排除逻辑'
Assert-True ($ksMinimalTemplate -match 'ignoredisk --only-use=\$target') 'minimal 模板应动态写入 ignoredisk'
Assert-True ($ksMinimalTemplate -match 'clearpart --all --initlabel --drives=\$target') 'minimal 模板应动态写入 clearpart'
Assert-True ($ksMinimalTemplate -match '(?m)^lang zh_CN.UTF-8') 'minimal 模板语言应为 zh_CN.UTF-8'
$minimalPre = [regex]::Match($ksMinimalTemplate, '(?m)^%pre --interpreter=/bin/bash[^\r\n]*$')
Assert-True $minimalPre.Success 'minimal 模板应包含 %pre --interpreter=/bin/bash'
$minimalEndOk = $false
$minimalIncludeOk = $false
if ($minimalPre.Success) {
    $afterPre = $ksMinimalTemplate.Substring($minimalPre.Index)
    $endMatch = [regex]::Match($afterPre, '(?m)^%end[ \t]*\r?$')
    $minimalEndOk = $endMatch.Success
    if ($minimalEndOk) {
        $minimalIncludeOk = [regex]::IsMatch($afterPre.Substring($endMatch.Index), '(?m)^%include /tmp/bat-disk\.ks[ \t]*\r?$')
    }
}
Assert-True $minimalEndOk 'minimal 模板应存在与 %pre 配对的 %end'
Assert-True $minimalIncludeOk 'minimal 模板 %include 应位于 %end 之后（顶层）'

# 默认渲染：不传 -TemplatePath 应使用桌面模板（kylin-desktop-environment + graphical.target）
Assert-True ($ks -match '(?m)^@\^kylin-desktop-environment[ \t]*\r?$') '默认渲染应安装 kylin-desktop-environment'
Assert-True ($ks -match 'systemctl set-default graphical\.target') '默认渲染应设置默认图形启动 graphical.target'

# 显式 minimal 渲染：-TemplatePath 指向 minimal 模板
$ksMinimalRender = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -RootPassword $fakeHash -SshPublicKey '' -DiskIndex 0 -TemplatePath (Join-Path $PSScriptRoot '../templates/kylin-v10sp3-minimal.template')
Assert-True ($ksMinimalRender -match '(?m)^@\^minimal-environment[ \t]*\r?$') 'minimal 渲染应安装 minimal-environment'
Assert-True ($ksMinimalRender -notmatch '@\^kylin-desktop-environment') 'minimal 渲染不应包含 kylin-desktop-environment'
Assert-True ($ksMinimalRender -notmatch '(?m)^%post[ \t\r]') 'minimal 渲染不应包含 %post 段'
Assert-True ($ksMinimalRender -match 'PREFERRED="sda"') 'minimal 渲染 diskIndex=0 应为优先盘 sda'
Assert-True ($ksMinimalRender -match 'user --name=deploy') 'minimal 渲染应创建系统用户'
Assert-True ($ksMinimalRender -match '(?m)^%include /tmp/bat-disk\.ks') 'minimal 渲染应 %include 动态分区文件'

# ---- 模板发现（Spec 4.2）：Get-BatTemplates ----
$builtInTemplates = @(Get-BatTemplates)
Assert-Equal $builtInTemplates.Count 3 '内置模板应发现 3 个'
$builtInIds = @($builtInTemplates | ForEach-Object { $_.Id })
foreach ($expectId in @('kylin-v10sp3-desktop', 'kylin-v10sp3-minimal', 'windows-server2022')) {
    Assert-True ($builtInIds -contains $expectId) "Get-BatTemplates 应包含 $expectId"
}
Assert-Equal $builtInIds[0] 'kylin-v10sp3-desktop' '模板列表应按 Id 排序（首项 desktop）'
Assert-Equal $builtInIds[1] 'kylin-v10sp3-minimal' '模板列表应按 Id 排序（次项 minimal）'
Assert-Equal $builtInIds[2] 'windows-server2022' '模板列表应按 Id 排序（末项 windows）'
$builtInKylin = @(Get-BatTemplates -Os kylin)
Assert-Equal $builtInKylin.Count 2 '-Os kylin 应返回 2 个模板'
foreach ($c in $builtInKylin) { Assert-Equal $c.Os 'kylin' '-Os kylin 过滤结果 Os 应为 kylin' }
$builtInWindows = @(Get-BatTemplates -Os windows)
Assert-Equal $builtInWindows.Count 1 '-Os windows 应返回 1 个模板'
Assert-Equal $builtInWindows[0].Os 'windows' '-Os windows 过滤结果 Os 应为 windows'

# ---- 模板解析（Spec 4.2 / 计划 Review Focus）：Resolve-BatTemplate ----
$tmpTemplates = Join-Path $env:TEMP ('bat-templates-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpTemplates -Force | Out-Null
try {
    # 历史文件名（kylin-ks.template）应被发现逻辑排除；自定义模板与无效文件应正确处理
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../templates/kylin-v10sp3-desktop.template') -Destination (Join-Path $tmpTemplates 'kylin-ks.template')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../templates/kylin-v10sp3-desktop.template') -Destination (Join-Path $tmpTemplates 'kylin-custom.template')
    [System.IO.File]::WriteAllText((Join-Path $tmpTemplates 'note.txt'), 'x', (New-Object System.Text.UTF8Encoding($false)))
    $discovered = @(Get-BatTemplates -TemplateDir $tmpTemplates)
    Assert-Equal $discovered.Count 1 '临时目录应只发现 kylin-custom（排除历史文件名与非模板文件）'
    Assert-Equal $discovered[0].Id 'kylin-custom' '发现的模板 Id 应为 kylin-custom'
    Assert-Equal $discovered[0].Os 'kylin' '发现的模板 Os 应为 kylin'

    # 空名取默认
    $defaultKylin = Resolve-BatTemplate -Os kylin -Name ''
    Assert-Equal $defaultKylin.Id 'kylin-v10sp3-desktop' '-Os kylin -Name "" 应解析为默认桌面模板'
    Assert-True (Test-Path -LiteralPath $defaultKylin.Path) '默认模板 Path 应存在'
    Assert-True ([System.IO.Path]::IsPathRooted($defaultKylin.Path)) '默认模板 Path 应为绝对路径'
    Assert-Equal $defaultKylin.Os 'kylin' '默认模板 Os 应为 kylin'
    $defaultWindows = Resolve-BatTemplate -Os windows -Name ''
    Assert-Equal $defaultWindows.Id 'windows-server2022' '-Os windows -Name "" 应解析为默认 server2022 模板'

    # id 大小写不敏感 / 带 .template 后缀
    foreach ($nameInput in @('KYLIN-V10SP3-MINIMAL', 'kylin-v10sp3-minimal.template')) {
        $resolvedMinimal = Resolve-BatTemplate -Os kylin -Name $nameInput
        Assert-Equal $resolvedMinimal.Id 'kylin-v10sp3-minimal' "Resolve-BatTemplate -Name '$nameInput' 应命中 kylin-v10sp3-minimal"
    }

    # 未知 id：报错列出可用模板
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name 'no-such' | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '未找到模板') '未知 id 报错应含 未找到模板'
        Assert-True ($_.Exception.Message -match 'kylin-v10sp3-desktop') '未知 id 报错应列出可用模板（含默认桌面版）'
    }
    Assert-True $threw '未知 id 应抛错'

    # 跨 OS id：kylin 下找不到 windows id（错误信息中的"可用模板"列表不得含 windows id）
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name 'windows-server2022' | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '未找到模板') '跨 OS id 报错应含 未找到模板'
        $availablePart = $_.Exception.Message
        $availableIdx = $availablePart.IndexOf('可用模板：')
        if ($availableIdx -ge 0) { $availablePart = $availablePart.Substring($availableIdx) }
        Assert-True (-not ($availablePart -match 'windows-server2022')) 'kylin 的可用模板列表不应含 windows id'
        Assert-True ($availablePart -match 'kylin-v10sp3-desktop') 'kylin 的可用模板列表应含 kylin 模板'
    }
    Assert-True $threw '跨 OS id 应抛错'

    # 不支持的系统
    $threw = $false
    try {
        Resolve-BatTemplate -Os ubuntu -Name '' | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '不支持的系统') '非法 OS 报错应含 不支持的系统'
    }
    Assert-True $threw '非法 OS 应抛错'

    # 显式路径：kylin-custom.template 命中
    $customPath = Join-Path $tmpTemplates 'kylin-custom.template'
    $resolvedCustom = Resolve-BatTemplate -Os kylin -Name $customPath
    Assert-Equal $resolvedCustom.Id 'kylin-custom' '显式路径应命中 kylin-custom'
    Assert-Equal $resolvedCustom.Path ([System.IO.Path]::GetFullPath($customPath)) '显式路径应返回绝对路径'

    # 显式路径：文件名不符合 <os>-<名称>.template 命名规则
    $badNamePath = Join-Path $tmpTemplates 'custom.template'
    [System.IO.File]::WriteAllText($badNamePath, ('# custom' + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name $badNamePath | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '命名规则') '不合规文件名报错应含 命名规则'
    }
    Assert-True $threw '不合规文件名应抛错'

    # 显式路径：前缀 OS 与 -Os 不匹配
    $windowsTemplatePath = Join-Path $PSScriptRoot '../templates/windows-server2022.template'
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name $windowsTemplatePath | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '模板与操作系统不匹配') '跨 OS 显式路径报错应含 模板与操作系统不匹配'
    }
    Assert-True $threw '跨 OS 显式路径应抛错'

    # 缺占位符：复制桌面版后替换 @@DISK@@ 为 x
    $desktopText = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '../templates/kylin-v10sp3-desktop.template'), [System.Text.Encoding]::UTF8)
    $badPlaceholderPath = Join-Path $tmpTemplates 'kylin-bad.template'
    [System.IO.File]::WriteAllText($badPlaceholderPath, $desktopText.Replace('@@DISK@@', 'x'), (New-Object System.Text.UTF8Encoding($false)))
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name $badPlaceholderPath | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '缺少必需占位符') '缺占位符报错应含 缺少必需占位符'
        Assert-True ($_.Exception.Message -match '@@DISK@@') '缺占位符报错应列出缺失项（@@DISK@@）'
    }
    Assert-True $threw '缺占位符模板应抛错'

    # 未知占位符：复制桌面版后末尾追加 # @@FOO@@
    $unknownPlaceholderPath = Join-Path $tmpTemplates 'kylin-unknown.template'
    [System.IO.File]::WriteAllText($unknownPlaceholderPath, ($desktopText + '# @@FOO@@' + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    $threw = $false
    try {
        Resolve-BatTemplate -Os kylin -Name $unknownPlaceholderPath | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '未知占位符') '未知占位符报错应含 未知占位符'
        Assert-True ($_.Exception.Message -match '@@FOO@@') '未知占位符报错应列出未知项（@@FOO@@）'
    }
    Assert-True $threw '未知占位符模板应抛错'
} finally {
    Remove-Item -LiteralPath $tmpTemplates -Recurse -Force -ErrorAction SilentlyContinue
}

# Windows 显式 -TemplatePath 渲染
$xmlExplicit = New-BatWindowsUnattend -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -ImageName 'Windows Server 2022 SERVERSTANDARD' -DiskIndex 0 -TemplatePath (Join-Path $PSScriptRoot '../templates/windows-server2022.template')
[xml]$xmlExplicit | Out-Null
Assert-True ($xmlExplicit -match '<ComputerName>node-012</ComputerName>') '显式 Windows 渲染应设置主机名'
Assert-True ($xmlExplicit -match 'China Standard Time') '显式 Windows 渲染时区应为中国标准时间'
Assert-True ($xmlExplicit -match 'Windows Server 2022 SERVERSTANDARD') '显式 Windows 渲染镜像名应写入'
Assert-True ($xmlExplicit -match '<DiskID>0</DiskID>') '显式 Windows 渲染 diskIndex=0 应写入 DiskID 0'

# sysUser 不能为 root：root 口令只由 rootPassword（rootpw）设置，避免 ks 同时写 rootpw 与 user --name=root
foreach ($badUser in @('root', 'ROOT', ' root ')) {
    $threw = $false
    try {
        New-BatKylinKs -Hostname 'node-012' -SysUser $badUser -SysPassword $fakeHash -RootPassword $fakeHash -SshPublicKey '' -DiskIndex 0 | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match 'sysUser') "sysUser='$badUser' 报错信息应包含 sysUser"
        Assert-True ($_.Exception.Message -match 'root') "sysUser='$badUser' 报错信息应包含 root"
    }
    Assert-True $threw "New-BatKylinKs -SysUser '$badUser' 应抛错"
}

# New-BatAnswerImage 传 sysUser=root 也应在生成镜像前抛错（不依赖 WSL/openssl/管理员）
$rootImg = Join-Path $env:TEMP ("ans-root-" + [guid]::NewGuid() + '.img')
try {
    $threw = $false
    try {
        New-BatAnswerImage -Os kylin -Path $rootImg -HostConfig ([pscustomobject]@{hostname='node-012';diskIndex=0}) -Secrets @{sysUser='root';sysPassword=$fakeHash;rootPassword=$fakeHash;sshPublicKey=''} | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match 'sysUser') 'New-BatAnswerImage sysUser=root 报错信息应包含 sysUser'
        Assert-True ($_.Exception.Message -match 'root') 'New-BatAnswerImage sysUser=root 报错信息应包含 root'
    }
    Assert-True $threw 'New-BatAnswerImage -Os kylin 且 sysUser=root 应抛错'
    Assert-True (-not (Test-Path $rootImg)) 'sysUser=root 时不应生成镜像'
} finally {
    Remove-Item $rootImg -Force -ErrorAction SilentlyContinue
}

# 回归：Get-BatCryptHash 必须把口令按精确字节（无换行/回车）传给 openssl，
# 否则哈希实际对应“口令+\r”，Kylin 控制台输入正确口令仍登录失败。
$cryptPw = 'Admin@123.'
$hasWsl = $false
if ($null -ne (Get-Command wsl -ErrorAction SilentlyContinue)) {
    & wsl -e true 2>$null | Out-Null
    $hasWsl = ($LASTEXITCODE -eq 0)
}
$hasOpenssl = ($null -ne (Get-Command openssl -ErrorAction SilentlyContinue))
if ($hasWsl) {
    $cryptHash = Get-BatCryptHash -Password $cryptPw
    Assert-True ($cryptHash -match '^\$6\$') 'Get-BatCryptHash 应返回 $6$ 开头的 SHA-512 crypt 哈希'
    Assert-True ($cryptHash -notmatch '[\r\n]') 'Get-BatCryptHash 返回值不应包含换行'
    $cryptMatch = (& wsl -e perl -e 'my ($pw,$hh)=@ARGV; print((crypt($pw,$hh) eq $hh) ? "MATCH" : "NO")' $cryptPw $cryptHash) -join ''
    Assert-True ($cryptMatch.Trim() -eq 'MATCH') 'Get-BatCryptHash 哈希应与原始口令（不含 \r）匹配'
} elseif ($hasOpenssl) {
    $cryptHash = Get-BatCryptHash -Password $cryptPw
    Assert-True ($cryptHash -match '^\$6\$') 'Get-BatCryptHash 应返回 $6$ 开头的 SHA-512 crypt 哈希'
    $cryptSalt = ([string]$cryptHash).Split('$')[2]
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
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = [string](Get-Command openssl).Source
        $psi.Arguments = "passwd -6 -salt $cryptSalt -stdin"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        try {
            $pwBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($cryptPw)
            $stdin = $proc.StandardInput.BaseStream
            $stdin.Write($pwBytes, 0, $pwBytes.Length)
            $stdin.Flush()
            $stdin.Close()
            $stdout = $proc.StandardOutput.ReadToEnd()
            [void]$proc.StandardError.ReadToEnd()
            $proc.WaitForExit()
        } finally {
            $proc.Dispose()
        }
    } finally {
        if ($inputEncodingOverridden) {
            try { [Console]::InputEncoding = $previousInputEncoding } catch { }
        }
    }
    Assert-Equal $stdout.Trim() $cryptHash '同 salt 精确字节重算的哈希应与 Get-BatCryptHash 一致'
} else {
    Write-Host 'SKIP crypt 哈希回归（本机无 wsl/openssl）'
}

if (-not (Test-BatAdmin)) { Write-Host 'SKIP 镜像生成（需管理员）'; exit 0 }
$img = Join-Path $env:TEMP ("ans-" + [guid]::NewGuid() + '.img')
try {
    New-BatAnswerImage -Os kylin -Path $img -HostConfig ([pscustomobject]@{hostname='node-012';diskIndex=0}) -Secrets @{sysUser='deploy';sysPassword=$fakeHash;rootPassword=$fakeHash;sshPublicKey=''}
    Assert-True (Test-Path $img) '应生成镜像'
    $imgLength = [long](Get-Item $img).Length
    # VHD footer 截掉后大小应为精确的 64MB（64MiB）
    Assert-True ($imgLength -eq 64MB) '镜像大小应为精确 64MB'
    $stream = [System.IO.File]::Open($img, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        [void]$stream.Seek($imgLength - 512, [System.IO.SeekOrigin]::Begin)
        $buffer = New-Object byte[] 512
        [void]$stream.Read($buffer, 0, 512)
        $tail = [System.Text.Encoding]::ASCII.GetString($buffer)
    } finally {
        $stream.Dispose()
    }
    # 尾部不应出现 VHD footer 魔数
    Assert-True ($tail -notmatch 'conectix') '镜像尾部不应包含 VHD footer 魔数 conectix'
} finally {
    Remove-Item $img -Force -ErrorAction SilentlyContinue
}
