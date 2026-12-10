# scripts/brands/_template.brand.ps1
# 品牌钩子模板：复制为 <brand>.brand.ps1 后按需实现。
# 约定：本文件只返回 hashtable（键 → scriptblock），不定义任何全局函数；核心库用 & 调用并缓存。
# 钩子通过 $Ctx 访问：Brand / Resources / Capabilities / Base / User / Pass / Get / Patch / Post / Sleep。
# 返回值统一为 [pscustomobject]@{ Success; Written=@(); Skipped=@(); Warnings=@(); Error }。
@{
    InvokeBiosWrite = {
        param($Ctx, [hashtable]$Body)
        [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = '模板钩子未实现：InvokeBiosWrite' }
    }
    GetFru = {
        param($Ctx)
        [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = '模板钩子未实现：GetFru' }
    }
    SetFru = {
        param($Ctx, [hashtable]$Changes)
        [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = '模板钩子未实现：SetFru' }
    }
    SetDhcp = {
        param($Ctx, [string]$InterfacePath)
        [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = '模板钩子未实现：SetDhcp' }
    }
    SetPasswordPolicy = {
        param($Ctx, [bool]$Enabled)
        [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = '模板钩子未实现：SetPasswordPolicy' }
    }
    GetRoleId = {
        param($Ctx, [string]$Role)
        return $Role
    }
}
