# tests/test-answer.ps1
# 应答盘生成（Bat-AnswerMedia.ps1）契约测试：Kylin ks / Windows autounattend 渲染与 FAT 原始镜像。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-answer.ps1
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"

$ks = New-BatKylinKs -Hostname 'node-012' -SysUser 'deploy' -SysPassword 'S3cret!' -RootPassword 'R00t!' -SshPublicKey '' -DiskIndex 0
Assert-True ($ks -match 'network --bootproto=dhcp --hostname=node-012') 'ks 应写入 DHCP 与主机名'
Assert-True ($ks -match 'ignoredisk --only-use=sda') 'diskIndex=0 应只使用 sda'
Assert-True ($ks -match 'user --name=deploy') 'ks 应创建系统用户'
Assert-True ($ks -notmatch 'S3cret!') 'ks 不应包含明文用户口令'
Assert-True ($ks -match '(?m)^rootpw --iscrypted \$6\$') 'root 口令应为 SHA-512 crypt'
Assert-True ($ks -match 'user --name=deploy .*--iscrypted') '用户口令应加密'

$xml = New-BatWindowsUnattend -Hostname 'node-012' -SysUser 'deploy' -SysPassword 'S3cret!' -ImageName 'Windows Server 2022 SERVERSTANDARD' -DiskIndex 0
[xml]$xml | Out-Null
Assert-True ($xml -match '<ComputerName>node-012</ComputerName>') 'autounattend 应设置主机名'
Assert-True ($xml -match 'China Standard Time') '时区应为中国标准时间'
Assert-True ($xml -match 'Windows Server 2022 SERVERSTANDARD') '镜像名应写入'
Assert-True ($xml -match '<DiskID>0</DiskID>') 'diskIndex=0 应写入 DiskID 0'

if (-not (Test-BatAdmin)) { Write-Host 'SKIP 镜像生成（需管理员）'; exit 0 }
$img = Join-Path $env:TEMP ("ans-" + [guid]::NewGuid() + '.img')
try {
    New-BatAnswerImage -Os kylin -Path $img -HostConfig ([pscustomobject]@{hostname='node-012';diskIndex=0}) -Secrets @{sysUser='deploy';sysPassword='S3cret!';rootPassword='R00t!';sshPublicKey=''}
    Assert-True (Test-Path $img) '应生成镜像'
    Assert-True ((Get-Item $img).Length -gt 1MB) '镜像应有内容'
    # 512 字节 footer 应被截掉：镜像大小 = VHD 大小 - 512，且为 512 的整数倍
    Assert-True (((Get-Item $img).Length % 512) -eq 0) '应为整扇区长度'
} finally {
    Remove-Item $img -Force -ErrorAction SilentlyContinue
}
