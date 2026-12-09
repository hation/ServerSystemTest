# BMC/HDM 运维账号批量管理：只处理计划内 allowed 主机，幂等 EnsureOps。
# 口令只用于请求体，不写入日志、异常消息或结果文本。

function ConvertTo-BatBmcBase {
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip)) { return '' }
    if ($Ip -match '^[A-Za-z][A-Za-z0-9+.\-]*://') { return $Ip.TrimEnd('/') }
    return ('https://' + $Ip.TrimEnd('/'))
}

function Get-BatBmcSecretValue {
    param($Credential, [string]$Name)
    if ($null -eq $Credential) { return '' }
    if ($Credential -is [System.Collections.IDictionary]) {
        if ($Credential.Contains($Name)) { return [string]$Credential[$Name] }
        return ''
    }
    $prop = $Credential.PSObject.Properties[$Name]
    if ($null -eq $prop) { return '' }
    return [string]$prop.Value
}

function Protect-BatBmcMessage {
    param([string]$Message, [string]$Password)
    $text = ConvertTo-BatRedactedMessage -Message $Message
    if (-not [string]::IsNullOrEmpty($Password)) {
        $text = $text.Replace($Password, '***')
    }
    return $text
}

function Ensure-BatOpsAccount {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$HostEntry,
        [Parameter(Mandatory = $true)]$Credential,
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password,
        [string]$Role = 'Administrator'
    )

    $ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')
    $base = ConvertTo-BatBmcBase -Ip $ip
    $user = Get-BatBmcSecretValue -Credential $Credential -Name 'user'
    $pass = Get-BatBmcSecretValue -Credential $Credential -Name 'pass'
    if ([string]::IsNullOrWhiteSpace($base) -or [string]::IsNullOrWhiteSpace($user) -or [string]::IsNullOrWhiteSpace($pass)) {
        throw 'CREDENTIAL_MISSING: BMC 地址或凭据不完整'
    }

    try {
        Connect-HDM -Base $base -User $user -Pass $pass -NoSessionCache -NonInteractive -Quiet | Out-Null
    } catch {
        throw (Protect-BatBmcMessage -Message $_.Exception.Message -Password $pass)
    }

    try {
        $result = Ensure-Account -Username $Username -Password $Password -RoleId $Role
    } catch {
        $msg = Protect-BatBmcMessage -Message $_.Exception.Message -Password $pass
        throw (Protect-BatBmcMessage -Message $msg -Password $Password)
    }

    # 精简部署包可能缺少品牌 profile，导致能力判定为 manual；此时按标准 Redfish 路径补建。
    if ($result -eq 'manual') {
        $accountsPath = '/redfish/v1/AccountService/Accounts'
        if ($null -ne $script:RfRes -and -not [string]::IsNullOrWhiteSpace([string]$script:RfRes.Accounts)) {
            $accountsPath = [string]$script:RfRes.Accounts
        }
        $body = [pscustomobject]@{
            UserName = $Username
            Password = $Password
            RoleId   = $Role
            Enabled  = $true
            Locked   = $false
        } | ConvertTo-Json -Compress -Depth 5
        try {
            $resp = Invoke-CurlRaw -Method 'POST' -Path $accountsPath -Json $body
        } catch {
            $msg = Protect-BatBmcMessage -Message $_.Exception.Message -Password $pass
            throw (Protect-BatBmcMessage -Message $msg -Password $Password)
        }
        if ($resp.Status -eq -1 -or $resp.Status -ge 400) {
            $detail = Protect-BatBmcMessage -Message ([string]$resp.Body) -Password $pass
            $msg = "账号创建失败：HTTP {0} {1}" -f $resp.Status, $detail
            throw (Protect-BatBmcMessage -Message $msg -Password $Password)
        }
        # 标准 Redfish 补建路径：本函数完成的是新建动作。
        return 'created'
    }

    # vendor 在品牌能力可用时返回 created/reset；原样上报，便于调用方区分动作。
    if ([string]::IsNullOrWhiteSpace([string]$result)) { return 'unknown' }
    return [string]$result
}

function Invoke-BatBmcAccount {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)][ValidateSet('EnsureOps')][string]$Action,
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][string]$Password,
        [string]$Role = 'Administrator',
        [int]$Concurrency = 1,
        [switch]$StopOnError,
        [switch]$Yes
    )

    if (-not $Yes) {
        throw '批量 BMC 账号变更需要显式 -Yes 确认'
    }
    # 账号变更不并发：显式拒绝其他值，避免参数被静默忽略。
    if ($Concurrency -ne 1) {
        throw ("批量 BMC 账号变更当前仅支持顺序执行，-Concurrency 必须为 1（收到 {0}）" -f $Concurrency)
    }
    if ($Action -ne 'EnsureOps') {
        throw ("不支持的 BMC 账号动作：{0}" -f $Action)
    }

    $hosts = @($Plan.hosts | Where-Object { (Get-BatDeployProperty -Object $_ -Name 'allowed' -Default $false) -eq $true })
    $results = New-Object System.Collections.Generic.List[object]
    $ok = 0
    $failed = 0
    $stop = $false

    foreach ($hostEntry in $hosts) {
        if ($stop) { break }
        $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
        $reason = ''
        $success = $false
        $actionDone = ''
        $credRef = [string](Get-BatDeployProperty -Object $hostEntry -Name 'bmcCredRef' -Default '')
        try {
            if ([string]::IsNullOrWhiteSpace($credRef)) { throw 'CREDENTIAL_MISSING: bmcCredRef 为空' }
            $credentials = Read-BatCredentials -Path ([string]$Plan.credentialsFile)
            $credential = $null
            if ($credentials -is [System.Collections.IDictionary]) { $credential = $credentials[$credRef] }
            if ($null -eq $credential) { throw ("CREDENTIAL_MISSING: 凭据条目不存在：{0}" -f $credRef) }
            $actionDone = [string](Ensure-BatOpsAccount -HostEntry $hostEntry -Credential $credential -Username $User -Password $Password -Role $Role)
            $success = $true
            $ok++
        } catch {
            $reason = Protect-BatBmcMessage -Message $_.Exception.Message -Password $Password
            $failed++
            if ($StopOnError) { $stop = $true }
        }
        $results.Add([pscustomobject]@{
                Ip     = $ip
                Ok     = $success
                Action = $actionDone
                Reason = $reason
            })
    }

    return [pscustomobject]@{
        Total   = $hosts.Count
        Ok      = $ok
        Failed  = $failed
        Results = $results.ToArray()
    }
}
