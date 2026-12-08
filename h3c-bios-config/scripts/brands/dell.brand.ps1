# scripts/brands/dell.brand.ps1
# Dell iDRAC 品牌钩子：BIOS 写入返回 202 + Location 时轮询 Job，直到 Completed/Failed 或超时。
# 约定：本文件只返回 hashtable（键 → scriptblock），不定义任何全局函数；核心库用 & 调用并缓存。
# 入参 $Ctx 固定字段：Brand / Resources / Capabilities / Base / User / Pass / Get / Patch / Post / PatchRaw / Sleep。
# 返回值统一为 [pscustomobject]@{ Success; Written=@(); Skipped=@(); Warnings=@(); Error }。
@{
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
                    try { $job = & $Ctx.Get $jobPath } catch { $job = $null }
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
