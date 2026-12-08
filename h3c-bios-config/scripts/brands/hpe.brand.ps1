# scripts/brands/hpe.brand.ps1
# HPE iLO 账号相关钩子。
# - GetRoleId：HPE Gen9/Gen10 使用标准 RoleId=Administrator；若后续真机要求 Oem.Hp.LoginName
#   或 OEM 权限字段，只改本钩子，不改核心库。
# - SetPasswordPolicy：iLO 未确认可通过 Redfish 关闭密码复杂度时返回手动步骤，不阻断账号创建。
@{
    GetRoleId = {
        param($Ctx, [string]$Role)
        if ([string]::IsNullOrWhiteSpace($Role)) { return 'Administrator' }
        return $Role
    }
    # Gen9 兼容：标准 POST 返回 400 时，用带 Oem.Hp.LoginName 的创建体重试一次（iLO5 标准路径不受影响）。
    NewAccountBody = {
        param($Ctx, [string]$Username, [string]$Password, [string]$RoleId, [string]$Error)
        return @{
            UserName = $Username
            Password = $Password
            RoleId   = $RoleId
            Locked   = $false
            Enabled  = $true
            Oem      = @{ Hp = @{ LoginName = $Username } }
        }
    }
    SetPasswordPolicy = {
        param($Ctx, [bool]$Enabled)
        $note = 'HPE iLO 未确认可通过 Redfish 关闭密码复杂度，请登录 iLO Web 界面（Security → Access Settings）手动关闭，账号创建仍会继续'
        return [pscustomobject]@{
            Success  = $false
            Written  = @()
            Skipped  = @()
            Warnings = @($note)
            Error    = $note
        }
    }
    # 改 DHCP：标准 PATCH IPv4Addresses[0].AddressOrigin=DHCP；iLO 需重启管理控制器后生效。
    # 非交互（H3C_AUTO_YES 已设置）时只打印提示，不自动 reset；交互时询问是否立即重启 iLO。
    SetDhcp = {
        param($Ctx, [string]$Path, [string]$Id, [string]$Mac, [string]$Origin = 'DHCP')
        $body = @{ IPv4Addresses = @( @{ AddressOrigin = $Origin } ) } | ConvertTo-Json -Compress -Depth 5
        try {
            $null = Patch-Rf -Path $Path -Json $body
        } catch {
            return [pscustomobject]@{
                Success  = $false
                Written  = @()
                Skipped  = @()
                Warnings = @()
                Error    = $_.Exception.Message
            }
        }
        Write-Host ("HPE iLO 提示：{0} 已提交 DHCP，但需重启 iLO 管理控制器后才生效。" -f $Id)
        Write-Host '  方式一：iLO Web → Information → Overview → Reset iLO；'
        Write-Host ('  方式二：Redfish POST /redfish/v1/Managers/{0}/Actions/Manager.Reset，body：{"ResetType":"ForceRestart"}' -f [string]$Ctx.ManagerId)
        if ([string]::IsNullOrWhiteSpace($env:H3C_AUTO_YES)) {
            if (Read-YesNo -Prompt '是否立即重启 iLO？(Y/N)') {
                try {
                    $resetPath = '/redfish/v1/Managers/' + [string]$Ctx.ManagerId + '/Actions/Manager.Reset'
                    $null = Post-Rf -Path $resetPath -Json '{"ResetType":"ForceRestart"}'
                    Write-Host '已提交 iLO 重启。'
                } catch {
                    Write-Host ("iLO 重启失败：{0}；请按上述方式手动重启。" -f $_.Exception.Message)
                }
            }
        }
        return [pscustomobject]@{
            Success  = $true
            Written  = @('IPv4Addresses[0].AddressOrigin')
            Skipped  = @()
            Warnings = @('HPE iLO 需重启后 DHCP 生效')
            Error    = ''
        }
    }
}
