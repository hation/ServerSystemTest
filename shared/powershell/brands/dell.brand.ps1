# scripts/brands/dell.brand.ps1
# Dell iDRAC 品牌钩子：BIOS 写入返回 202 + Location 时轮询 Job，直到 Completed/Failed 或超时。
# 约定：本文件只返回 hashtable（键 → scriptblock），不定义任何全局函数；核心库用 & 调用并缓存。
# 入参 $Ctx 固定字段：Brand / Resources / Capabilities / Base / User / Pass / Get / GetNoMemo / Patch / Post / PatchRaw / Sleep。
# GetNoMemo：绕过进程内 GET 去重缓存，必须用于「等设备侧异步状态推进」的轮询（Job 状态只在本进程外变化，
# 走缓存会永远读到第一轮的 Running 直到轮询超时）。
# 返回值统一为 [pscustomobject]@{ Success; Written=@(); Skipped=@(); Warnings=@(); Error }。
@{
    # iDRAC 账号角色：优先沿用现有 RoleId；新建账号默认 Administrator。
    # 若某代 iDRAC 拒绝标准 RoleId，可在此改为 OEM 角色名，不改核心库。
    GetRoleId = {
        param($Ctx, [string]$Role)
        if ([string]::IsNullOrWhiteSpace($Role)) { return 'Administrator' }
        return $Role
    }
    # iDRAC 未确认可通过 Redfish 关闭密码复杂度时返回手动步骤，不阻断账号创建。
    SetPasswordPolicy = {
        param($Ctx, [bool]$Enabled)
        $note = 'Dell iDRAC 未确认可通过 Redfish 关闭密码复杂度，请登录 iDRAC Web 界面（iDRAC Settings → User Authentication）手动关闭，账号创建仍会继续'
        return [pscustomobject]@{
            Success  = $false
            Written  = @()
            Skipped  = @()
            Warnings = @($note)
            Error    = $note
        }
    }
    InvokeBiosWrite = {
        param($Ctx, [hashtable]$Body)
        $written = @()
        $err = $null
        try {
            $path = [string]$Body.Path
            $json = @{ Attributes = $Body.Attributes } | ConvertTo-Json -Compress -Depth 5
            $resp = & $Ctx.PatchRaw $path $json
            if ($null -eq $resp) { throw 'PATCH 未返回响应' }
            if ($resp.Status -eq -1) { throw ('无法连接：' + [string]$resp.Body) }
            if ($resp.Status -ge 400) { throw ('HTTP ' + $resp.Status + '：' + [string]$resp.Body) }

            # 202 + Location = 异步 Job：轮询到 Completed / Failed（默认超时 120s）
            if ($resp.Status -eq 202) {
                $location = ''
                foreach ($line in (([string]$resp.Headers) -split "\r?\n")) {
                    if ($line -match '(?i)^Location:\s*(.+)$') { $location = $Matches[1].Trim(); break }
                }
                $jobPath = $location
                if ($jobPath -match '^https?://[^/]+(/.+)$') { $jobPath = $Matches[1] }
                if ([string]::IsNullOrWhiteSpace($jobPath)) {
                    $mgr = '/redfish/v1/Managers/' + [string]$Ctx.Resources.ManagerId
                    $jobPath = $mgr.TrimEnd('/') + '/Jobs/JID_1'
                }
                $deadline = (Get-Date).AddSeconds(120)
                $done = $false
                $state = ''
                while ((Get-Date) -lt $deadline) {
                    $job = $null
                    try { $job = & $Ctx.GetNoMemo $jobPath } catch { $job = $null }
                    if ($null -ne $job) {
                        $state = [string]$job.JobState
                        if ($state -ieq 'Completed') { $done = $true; break }
                        if ($state -ieq 'Failed' -or $state -ieq 'CompletedWithErrors' -or
                            $state -ieq 'Aborted' -or $state -ieq 'Cancelled') {
                            throw ('Dell Job ' + $state)
                        }
                    }
                    & $Ctx.Sleep 1
                }
                if (-not $done) { throw ('Dell Job 轮询超时（最后状态：' + $state + '）') }
            }

            foreach ($k in @($Body.Attributes.Keys)) { $written += [string]$k }
        } catch {
            $err = $_.Exception.Message
        }
        if ($null -ne $err) {
            return [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = $err }
        }
        return [pscustomobject]@{ Success = $true; Written = @($written); Skipped = @(); Warnings = @(); Error = $null }
    }
}
