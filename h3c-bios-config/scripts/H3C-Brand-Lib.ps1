# scripts/H3C-Brand-Lib.ps1
# 品牌适配层：品牌 profile 加载（brands/<brand>.brand.json）、品牌识别（Resolve-RfBrand）、
# 品牌钩子加载与调度（brands/<brand>.brand.ps1 → hashtable of scriptblock）。
# 本文件由 H3C-Redfish-Lib.ps1 末尾 dot-source，所有既有入口脚本与测试自动获得以下函数。
# 约束：仅依赖 Get-JsonPropertyValue（H3C-Redfish-Lib.ps1）与纯 JSON/内存对象，不做网络请求。

# 记录本库所在目录：函数内不能用 $PSScriptRoot（它指向调用方脚本），dot-source 时固化一次。
$script:RfBrandLibDir = $PSScriptRoot

# profile / 钩子缓存（按品牌小写键缓存；钩子缺失以空 hashtable 缓存，避免重复探测文件）
if ($null -eq $script:RfBrandProfiles) { $script:RfBrandProfiles = @{} }
if ($null -eq $script:RfBrandHooks) { $script:RfBrandHooks = @{} }

# 品牌归一：仅接受 8 个统一品牌名（大小写不敏感），另兼容少量别名；无法识别返回 $null。
function ConvertTo-RfBrandName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $t = $Name.Trim()
    foreach ($b in @('H3C', 'XorcoreBMC', 'Dell', 'HPE', 'Huawei', 'Lenovo', 'Inspur', 'Unknown')) {
        if ($b -ieq $t) { return $b }
    }
    switch -Regex ($t) {
        '(?i)^(xorcore|sugon)$|^中科可控$' { return 'XorcoreBMC' }
        '(?i)^new ?h3c$' { return 'H3C' }
        '(?i)^hewlett|(?i)^hp$' { return 'HPE' }
        '(?i)^xcc$' { return 'Lenovo' }
    }
    return $null
}

# 在品牌目录中按文件名大小写不敏感地定位文件；未找到返回 $null。
function Resolve-RfBrandFilePath {
    param(
        [string]$Directory,
        [string]$Name,
        [string]$Extension
    )
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $target = $Name + $Extension
    $candidate = Join-Path $Directory $target
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return $null }
    foreach ($f in @(Get-ChildItem -LiteralPath $Directory -File -ErrorAction SilentlyContinue)) {
        if ($f.Name -ieq $target) { return $f.FullName }
    }
    return $null
}

# 读取品牌 profile：brands/<brand>.brand.json；未知/空/文件缺失/解析失败 → _default。
# 结果按品牌名（小写）缓存，同一会话内返回同一对象。
function Get-RfBrandProfile {
    param([string]$Brand)
    if ($null -eq $script:RfBrandProfiles) { $script:RfBrandProfiles = @{} }

    $requested = ''
    if (-not [string]::IsNullOrWhiteSpace($Brand)) { $requested = $Brand.Trim() }
    $key = $requested.ToLowerInvariant()
    if ($script:RfBrandProfiles.ContainsKey($key)) { return $script:RfBrandProfiles[$key] }

    $name = $requested
    if ([string]::IsNullOrWhiteSpace($name)) { $name = '_default' }
    # 品牌名只允许作为文件名使用，禁止路径分隔符/通配符
    if ($name -match '[\\/\*\?\:\|\<\>"]') { $name = '_default' }
    # 统一品牌名 → profile 文件基名：XorcoreBMC 的 profile 文件为 xorcore.brand.json
    if ($name -ieq 'XorcoreBMC') { $name = 'xorcore' }

    $dir = Join-Path $script:RfBrandLibDir 'brands'
    $path = Resolve-RfBrandFilePath -Directory $dir -Name $name -Extension '.brand.json'
    if ($null -eq $path) {
        $path = Resolve-RfBrandFilePath -Directory $dir -Name '_default' -Extension '.brand.json'
    }

    $profile = $null
    if ($null -ne $path) {
        try {
            $text = Get-Content -LiteralPath $path -Raw -Encoding UTF8
            $profile = $text | ConvertFrom-Json
        } catch {
            $profile = $null
        }
    }
    if ($null -eq $profile) {
        # 连 _default.brand.json 都不可用时的最小内存兜底（保证调用方拿到可用对象）
        $profile = [pscustomobject]@{
            brand        = '_default'
            displayName  = 'Generic Redfish'
            identity     = [pscustomobject]@{}
            resources    = [pscustomobject]@{}
            capabilities = [pscustomobject]@{}
        }
    }
    $script:RfBrandProfiles[$key] = $profile
    return $profile
}

# 品牌识别。优先级：Override → OEM 键 → Manufacturer/Product（含 Model）正则 → System Id 正则 → Unknown。
# 参数允许为 $null；文档可以是 PSCustomObject 或字典。
function Resolve-RfBrand {
    param(
        $RootDoc,
        $SystemDoc,
        $ManagerDoc,
        [string]$Override = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        $forced = ConvertTo-RfBrandName -Name $Override
        if ($null -ne $forced) { return $forced }
    }

    # 1) OEM 键：Root → System → Manager；Oem.BMC 含 Fru 视为 XorcoreBMC，否则 H3C。
    foreach ($doc in @($RootDoc, $SystemDoc, $ManagerDoc)) {
        if ($null -eq $doc) { continue }
        $oem = Get-JsonPropertyValue -Object $doc -Name 'Oem'
        if ($null -eq $oem) { continue }
        $names = New-Object System.Collections.Generic.List[string]
        $values = @{}
        if ($oem -is [System.Collections.IDictionary]) {
            foreach ($k in $oem.Keys) {
                $n = [string]$k
                [void]$names.Add($n)
                $values[$n.ToLowerInvariant()] = $oem[$k]
            }
        } else {
            foreach ($p in $oem.PSObject.Properties) {
                [void]$names.Add($p.Name)
                $values[$p.Name.ToLowerInvariant()] = $p.Value
            }
        }
        foreach ($n in $names) {
            $ln = $n.ToLowerInvariant()
            switch ($ln) {
                'dell' { return 'Dell' }
                'hpe' { return 'HPE' }
                'hp' { return 'HPE' }
                'huawei' { return 'Huawei' }
                'lenovo' { return 'Lenovo' }
                'inspur' { return 'Inspur' }
                'bmc' {
                    $fru = Get-JsonPropertyValue -Object $values[$ln] -Name 'Fru'
                    if ($null -ne $fru) { return 'XorcoreBMC' }
                    return 'H3C'
                }
            }
        }
    }

    # 2) Manufacturer/Product/Model/Vendor 文本正则（profile identity 驱动）
    $textParts = New-Object System.Collections.Generic.List[string]
    foreach ($doc in @($SystemDoc, $RootDoc, $ManagerDoc)) {
        if ($null -eq $doc) { continue }
        foreach ($propName in @('Manufacturer', 'Product', 'Model', 'Vendor')) {
            $v = Get-JsonPropertyValue -Object $doc -Name $propName
            if ($null -eq $v) { continue }
            if ($v -is [string] -or $v -is [ValueType]) { [void]$textParts.Add([string]$v) }
        }
    }
    $text = ($textParts -join ' ')
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        foreach ($brand in @('XorcoreBMC', 'Dell', 'HPE', 'Huawei', 'Lenovo', 'Inspur', 'H3C')) {
            $profile = Get-RfBrandProfile -Brand $brand
            $identity = Get-JsonPropertyValue -Object $profile -Name 'identity'
            if ($null -eq $identity) { continue }
            foreach ($key in @('manufacturerPatterns', 'modelPatterns')) {
                $patterns = Get-JsonPropertyValue -Object $identity -Name $key
                foreach ($pat in @($patterns)) {
                    if ($null -eq $pat -or [string]::IsNullOrWhiteSpace([string]$pat)) { continue }
                    if ($text -match [string]$pat) { return $brand }
                }
            }
        }
    }

    # 3) System Id 正则（profile identity.systemIdPatterns；resource 的 idPattern 只用于选资源）
    $sysId = ''
    if ($null -ne $SystemDoc) {
        $idVal = Get-JsonPropertyValue -Object $SystemDoc -Name 'Id'
        if ($null -ne $idVal) { $sysId = [string]$idVal }
        if ([string]::IsNullOrWhiteSpace($sysId)) {
            $odataId = Get-JsonPropertyValue -Object $SystemDoc -Name '@odata.id'
            if ($null -ne $odataId) {
                $segs = ([string]$odataId).TrimEnd('/').Split('/')
                if ($segs.Count -gt 0) { $sysId = $segs[$segs.Count - 1] }
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($sysId)) {
        foreach ($brand in @('Dell', 'Inspur', 'HPE', 'Huawei', 'Lenovo', 'H3C', 'XorcoreBMC')) {
            $profile = Get-RfBrandProfile -Brand $brand
            $identity = Get-JsonPropertyValue -Object $profile -Name 'identity'
            if ($null -eq $identity) { continue }
            $patterns = Get-JsonPropertyValue -Object $identity -Name 'systemIdPatterns'
            foreach ($pat in @($patterns)) {
                if ($null -eq $pat -or [string]::IsNullOrWhiteSpace([string]$pat)) { continue }
                if ($sysId -match [string]$pat) { return $brand }
            }
        }
    }

    return 'Unknown'
}

# 加载品牌钩子：仅当 brands/<brand>.brand.ps1 存在时，用 & 调用（不 dot-source）并缓存返回的 hashtable。
# 返回指定键的 scriptblock；文件缺失/键缺失/值不是 scriptblock → $null。
function Get-RfBrandHook {
    param([string]$Brand, [string]$Name)

    if ($null -eq $script:RfBrandHooks) { $script:RfBrandHooks = @{} }
    if ([string]::IsNullOrWhiteSpace($Brand) -or [string]::IsNullOrWhiteSpace($Name)) { return $null }

    $brandName = $Brand.Trim()
    $key = $brandName.ToLowerInvariant()
    if (-not $script:RfBrandHooks.ContainsKey($key)) {
        $table = $null
        # 与 profile 相同的品牌名 → 文件基名映射（XorcoreBMC → xorcore）
        $hookBase = $brandName
        if ($hookBase -ieq 'XorcoreBMC') { $hookBase = 'xorcore' }
        if ($hookBase -notmatch '[\\/\*\?\:\|\<\>"]') {
            $path = Resolve-RfBrandFilePath -Directory (Join-Path $script:RfBrandLibDir 'brands') -Name $hookBase -Extension '.brand.ps1'
            if ($null -ne $path) {
                # 钩子文件约定返回 hashtable of scriptblock；加载失败（语法错误等）按设计直接报错，不裸跑。
                $loaded = & $path
                if ($loaded -is [System.Collections.IDictionary]) { $table = $loaded }
            }
        }
        if ($null -eq $table) { $table = @{} }
        $script:RfBrandHooks[$key] = $table
    }

    $hooks = $script:RfBrandHooks[$key]
    foreach ($k in $hooks.Keys) {
        if ([string]$k -ieq $Name) {
            $sb = $hooks[$k]
            if ($sb -is [scriptblock]) { return $sb }
            return $null
        }
    }
    return $null
}

# 调用品牌钩子：命中钩子则调用钩子，否则调用 Default；参数以 hashtable 展开传入。
# 品牌取自 $Arguments['Brand']（无则取 $Arguments['Ctx'].Brand），该路由键不会传给钩子。
# 钩子/Default 抛出的任何异常统一转为 { Success=$false; Written/Skipped/Warnings=@(); Error=... }。
function Invoke-RfBrandHook {
    param(
        [string]$Name,
        [hashtable]$Arguments,
        [scriptblock]$Default
    )

    if ($null -eq $Arguments) { $Arguments = @{} }

    $brand = ''
    foreach ($k in $Arguments.Keys) {
        if ([string]$k -ieq 'Brand') { $brand = [string]$Arguments[$k]; break }
    }
    if ([string]::IsNullOrWhiteSpace($brand)) {
        foreach ($k in $Arguments.Keys) {
            if ([string]$k -ieq 'Ctx') {
                $ctxBrand = Get-JsonPropertyValue -Object $Arguments[$k] -Name 'Brand'
                if ($null -ne $ctxBrand) { $brand = [string]$ctxBrand }
                break
            }
        }
    }

    $callable = Get-RfBrandHook -Brand $brand -Name $Name
    if ($null -eq $callable) { $callable = $Default }
    if ($null -eq $callable) { return $null }

    # 过滤路由键 Brand（钩子通过 $Ctx.Brand 获取品牌），其余键按命名参数展开
    $splat = @{}
    foreach ($k in $Arguments.Keys) {
        if ([string]$k -ne 'Brand') { $splat[[string]$k] = $Arguments[$k] }
    }

    try {
        return (& $callable @splat)
    } catch {
        return [pscustomobject]@{
            Success  = $false
            Written  = @()
            Skipped  = @()
            Warnings = @()
            Error    = $_.Exception.Message
        }
    }
}
