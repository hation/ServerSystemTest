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
    # 成功时只返回提示与可选 ResetPath，由主脚本统一打印“已提交”并决定是否交互重启（非交互不自动 reset）。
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
                Guidance = @()
                ResetPath = ''
                ResetPrompt = ''
                Error    = $_.Exception.Message
            }
        }
        $managerId = ''
        if ($null -ne $Ctx) { $managerId = [string]$Ctx.ManagerId }
        $guidance = @(
            ("HPE iLO 提示：{0} 的 DHCP 配置已写入，但需重启 iLO 管理控制器后才生效。" -f $Id)
            '  方式一：iLO Web → Information → Overview → Reset iLO；'
        )
        $resetPath = ''
        if ([string]::IsNullOrWhiteSpace($managerId)) {
            $guidance += '  方式二：ManagerId 不可用，无法给出 Redfish 重启路径；请使用方式一手动重启 iLO。'
        } else {
            $guidance += ('  方式二：Redfish POST /redfish/v1/Managers/{0}/Actions/Manager.Reset，body：{{"ResetType":"ForceRestart"}}' -f $managerId)
            $resetPath = '/redfish/v1/Managers/' + $managerId + '/Actions/Manager.Reset'
        }
        return [pscustomobject]@{
            Success     = $true
            Written     = @('IPv4Addresses[0].AddressOrigin')
            Skipped     = @()
            Warnings    = @('HPE iLO 需重启后 DHCP 生效')
            Guidance    = $guidance
            ResetPath   = $resetPath
            ResetPrompt = '是否立即重启 iLO？(Y/N)'
            Error       = ''
        }
    }
}
