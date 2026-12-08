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
}
