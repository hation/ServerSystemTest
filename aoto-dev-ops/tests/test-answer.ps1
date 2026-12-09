# tests/test-answer.ps1
# 应答盘生成（Bat-AnswerMedia.ps1）契约测试：Kylin ks / Windows autounattend 渲染与 FAT 原始镜像。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-answer.ps1
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"

# 预哈希口令：以 $6$ 开头会被 Get-BatCryptHash 直接返回，测试不依赖 WSL/openssl。
$fakeHash = '$6$fakefake$fakefakefakefakefakefakefakefakefakefakefakefakefakefake'

$ks = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -RootPassword $fakeHash -SshPublicKey '' -DiskIndex 0
Assert-True ($ks -match 'network --bootproto=dhcp --hostname=node-012') 'ks 应写入 DHCP 与主机名'
Assert-True ($ks -match 'ignoredisk --only-use=sda') 'diskIndex=0 应只使用 sda'
Assert-True ($ks -match 'user --name=deploy') 'ks 应创建系统用户'
Assert-True ($ks -notmatch 'S3cret!') 'ks 不应包含明文用户口令'
Assert-True ($ks -match '(?m)^rootpw --iscrypted \$6\$') 'root 口令应为 SHA-512 crypt'
Assert-True ($ks -match 'user --name=deploy .*--iscrypted') '用户口令应加密'
Assert-True ($ks -match '/boot/efi') 'ks 应写入 /boot/efi（UEFI ESP）分区'
Assert-True ($ks -match 'bootloader --boot-drive=sda') 'diskIndex=0 应指定 bootloader 引导盘 sda'

$xml = New-BatWindowsUnattend -Hostname 'node-012' -SysUser 'deploy' -SysPassword $fakeHash -ImageName 'Windows Server 2022 SERVERSTANDARD' -DiskIndex 0
[xml]$xml | Out-Null
Assert-True ($xml -match '<ComputerName>node-012</ComputerName>') 'autounattend 应设置主机名'
Assert-True ($xml -match 'China Standard Time') '时区应为中国标准时间'
Assert-True ($xml -match 'Windows Server 2022 SERVERSTANDARD') '镜像名应写入'
Assert-True ($xml -match '<DiskID>0</DiskID>') 'diskIndex=0 应写入 DiskID 0'

# 模板契约（Spec 5.7 / 5.8 UEFI）
$ksTemplate = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '../templates/kylin-ks.template'), [System.Text.Encoding]::UTF8)
Assert-True ($ksTemplate -match '(?m)^lang zh_CN.UTF-8') 'ks 模板语言应为 zh_CN.UTF-8'
Assert-True ($ksTemplate -match '(?m)^selinux --enforcing') 'ks 模板应启用 SELinux enforcing'
Assert-True ($ksTemplate -match 'firewall --enabled --service=ssh') 'ks 模板应启用防火墙并放行 ssh'
Assert-True ($ksTemplate -match '/boot/efi') 'ks 模板应包含 /boot/efi 分区'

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
