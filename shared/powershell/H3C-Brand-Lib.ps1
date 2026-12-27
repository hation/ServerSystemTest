# scripts/H3C-Brand-Lib.ps1
# 品牌适配层：品牌 profile 加载（brands/<brand>.brand.json）、品牌识别（Resolve-RfBrand）、
# 品牌钩子加载与调度（brands/<brand>.brand.ps1 → hashtable of scriptblock）。
# 本文件由 H3C-Redfish-Lib.ps1 末尾 dot-source，所有既有入口脚本与测试自动获得以下函数。
# 约束：仅依赖 Get-JsonPropertyValue / Get-Rf（H3C-Redfish-Lib.ps1）；读取管理网口时发 GET。

# 记录本库所在目录：函数内不能用 $PSScriptRoot（它指向调用方脚本），dot-source 时固化一次。
$script:RfBrandLibDir = $PSScriptRoot

# profile / 钩子缓存（按品牌小写键缓存；钩子缺失以空 hashtable 缓存，避免重复探测文件）
if ($null -eq $script:RfBrandProfiles) { $script:RfBrandProfiles = @{} }
if ($null -eq $script:RfBrandHooks) { $script:RfBrandHooks = @{} }

# 按 brands/<name>.brand.json（文件名或 profile 的 brand 字段，大小写不敏感）取 canonical 品牌名。
# 命中返回 profile 的 brand 字段；未命中返回 $null（不回落 _default，便于调用方区分“未知”）。
function Get-RfBrandCanonicalName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $t = $Name.Trim()
    $dir = Join-Path $script:RfBrandLibDir 'brands'
    $path = Resolve-RfBrandFilePath -Directory $dir -Name $t -Extension '.brand.json'
    if ($null -ne $path) {
        $profile = Read-RfBrandProfileFile -Path $path
        if ($null -ne $profile) {
            $b = [string](Get-JsonPropertyValue -Object $profile -Name 'brand')
            if (-not [string]::IsNullOrWhiteSpace($b)) { return $b }
        }
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.brand.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $candidate = Read-RfBrandProfileFile -Path $f.FullName
        if ($null -eq $candidate) { continue }
        $candidateBrand = [string](Get-JsonPropertyValue -Object $candidate -Name 'brand')
        if (-not [string]::IsNullOrWhiteSpace($candidateBrand) -and $candidateBrand -ieq $t) { return $candidateBrand }
    }
    return $null
}

# 品牌归一：8 个统一品牌名（大小写不敏感）+ 少量别名；任意可解析到 profile 的品牌名同样接受
# （加新品牌只加 profile，不必改本函数）；完全无法识别返回 'Unknown'。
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
    $canonical = Get-RfBrandCanonicalName -Name $t
    if (-not [string]::IsNullOrWhiteSpace($canonical)) { return $canonical }
    return 'Unknown'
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

# 读取并解析单个 profile 文件；缺失/解析失败返回 $null（不抛）。
function Read-RfBrandProfileFile {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
        return ($text | ConvertFrom-Json)
    } catch {
        return $null
    }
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

    $dir = Join-Path $script:RfBrandLibDir 'brands'
    $path = Resolve-RfBrandFilePath -Directory $dir -Name $name -Extension '.brand.json'
    if ($null -eq $path -and $name -ine '_default') {
        # 文件名与统一品牌名不一致时（如 brand=XorcoreBMC、文件 xorcore.brand.json），
        # 按 profile 内的 brand 字段反查，避免在代码里写死品牌名。
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.brand.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $candidate = Read-RfBrandProfileFile -Path $f.FullName
            if ($null -eq $candidate) { continue }
            $candidateBrand = [string](Get-JsonPropertyValue -Object $candidate -Name 'brand')
            if (-not [string]::IsNullOrWhiteSpace($candidateBrand) -and $candidateBrand -ieq $name) {
                $path = $f.FullName
                break
            }
        }
    }
    if ($null -eq $path) {
        $path = Resolve-RfBrandFilePath -Directory $dir -Name '_default' -Extension '.brand.json'
    }

    $profile = $null
    if ($null -ne $path) {
        $profile = Read-RfBrandProfileFile -Path $path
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

# 读取参与品牌识别的 profile 列表（排除 _default/_template），按文件名排序保证结果稳定。
# 不做列表缓存：新增/删除 brands/*.brand.json 立即生效（加新品牌无需修改本文件）。
function Get-RfBrandProfileEntries {
    $dir = Join-Path $script:RfBrandLibDir 'brands'
    $entries = New-Object System.Collections.ArrayList
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.brand.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $base = $f.Name.Substring(0, $f.Name.Length - '.brand.json'.Length)
        if ($base -ieq '_default' -or $base -ieq '_template') { continue }
        $profile = Get-RfBrandProfile -Brand $base
        if ($null -eq $profile) { continue }
        $brand = [string](Get-JsonPropertyValue -Object $profile -Name 'brand')
        if ([string]::IsNullOrWhiteSpace($brand) -or $brand -ieq '_default') { continue }
        [void]$entries.Add([pscustomobject]@{ Brand = $brand; Profile = $profile })
    }
    return $entries.ToArray()
}

# 判断 OEM 值对象按点分路径（如 "Fru"）是否存在非 $null 子节点；空路径视为满足。
function Test-RfOemSubPath {
    param($Object, [string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $true }
    $cur = $Object
    foreach ($seg in $Path.Split('.')) {
        if ([string]::IsNullOrWhiteSpace($seg)) { continue }
        $cur = Get-JsonPropertyValue -Object $cur -Name $seg
        if ($null -eq $cur) { return $false }
    }
    return $true
}

# 品牌识别。优先级：Override → 强证据 OEM 子路径（requiresOemSubPath）→ Manufacturer 正则 → Model/Product 正则 → OEM 键兜底 → System Id 正则 → Unknown。
# 完全由 brands/*.brand.json 的 identity 驱动：新增品牌只需加 profile，不改本函数。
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
        # 非法 Override（无 profile）按“忽略、继续按文档识别”处理；唯一例外是显式 Unknown。
        if ($null -ne $forced -and ($forced -ne 'Unknown' -or $Override.Trim() -ieq 'Unknown')) { return $forced }
    }

    $entries = @(Get-RfBrandProfileEntries)
    $docs = @($RootDoc, $SystemDoc, $ManagerDoc)

    # 1) 强证据 OEM 子路径：遍历 requiresOemSubPath 非空的 profile，任一文档的 Oem 键命中
    #    identity.oemKeys 且子路径满足（如 Oem.BMC.Fru）即直接判该品牌，优先于文本与 OEM 键兜底；
    #    避免中科可控（Oem.BMC 无 Fru）先被 H3C 的 Oem.BMC 抢先。
    foreach ($entry in $entries) {
        $identity = Get-JsonPropertyValue -Object $entry.Profile -Name 'identity'
        if ($null -eq $identity) { continue }
        $requires = [string](Get-JsonPropertyValue -Object $identity -Name 'requiresOemSubPath')
        if ([string]::IsNullOrWhiteSpace($requires)) { continue }
        $keys = @(Get-JsonPropertyValue -Object $identity -Name 'oemKeys')
        foreach ($doc in $docs) {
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
                $keyHit = $false
                foreach ($k in $keys) {
                    if ($null -ne $k -and ([string]$k) -ieq $n) { $keyHit = $true; break }
                }
                if (-not $keyHit) { continue }
                if (Test-RfOemSubPath -Object $values[$n.ToLowerInvariant()] -Path $requires) { return $entry.Brand }
            }
        }
    }

    # 2) 厂商/型号文本正则，两阶段：
    #    第一轮只用制造商文本（Manager.Manufacturer、System.Manufacturer、Root.Vendor）匹配各 profile 的
    #    manufacturerPatterns，全部未命中再进入第二轮用全部型号文本（System.Model、System.Product、
    #    Root.Product、Manager.Model）匹配 modelPatterns。
    #    这样 Manufacturer=GreatWall、Model=RH5260V6 不会被 Huawei 的 RH\d 型号规则抢走。
    $manufacturerParts = New-Object System.Collections.Generic.List[string]
    $modelParts = New-Object System.Collections.Generic.List[string]
    foreach ($src in @(
            @{ Doc = $ManagerDoc; Name = 'Manufacturer'; Kind = 'manufacturer' }
            @{ Doc = $SystemDoc; Name = 'Manufacturer'; Kind = 'manufacturer' }
            @{ Doc = $RootDoc; Name = 'Vendor'; Kind = 'manufacturer' }
            @{ Doc = $SystemDoc; Name = 'Model'; Kind = 'model' }
            @{ Doc = $SystemDoc; Name = 'Product'; Kind = 'model' }
            @{ Doc = $RootDoc; Name = 'Product'; Kind = 'model' }
            @{ Doc = $ManagerDoc; Name = 'Model'; Kind = 'model' }
        )) {
        if ($null -eq $src.Doc) { continue }
        $v = Get-JsonPropertyValue -Object $src.Doc -Name $src.Name
        if ($null -eq $v) { continue }
        if ($v -is [string] -or $v -is [ValueType]) {
            if ($src.Kind -eq 'manufacturer') { [void]$manufacturerParts.Add([string]$v) }
            else { [void]$modelParts.Add([string]$v) }
        }
    }
    foreach ($round in @(
            @{ Text = ($manufacturerParts -join ' '); Key = 'manufacturerPatterns' }
            @{ Text = ($modelParts -join ' '); Key = 'modelPatterns' }
        )) {
        if ([string]::IsNullOrWhiteSpace($round.Text)) { continue }
        foreach ($entry in $entries) {
            $identity = Get-JsonPropertyValue -Object $entry.Profile -Name 'identity'
            if ($null -eq $identity) { continue }
            $patterns = Get-JsonPropertyValue -Object $identity -Name $round.Key
            foreach ($pat in @($patterns)) {
                if ($null -eq $pat -or [string]::IsNullOrWhiteSpace([string]$pat)) { continue }
                if ($round.Text -match [string]$pat) { return $entry.Brand }
            }
        }
    }

    # 3) OEM 键兜底：Root → System → Manager；命中 identity.oemKeys 即判该品牌。
    #    跳过 requiresOemSubPath 非空的 profile（已在步骤 1 处理）；excludesOemSubPath 仍生效
    #    （H3C 与 XorcoreBMC 同用 BMC 键：无 Fru 时判 H3C）。
    foreach ($doc in $docs) {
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
            $oemValue = $values[$n.ToLowerInvariant()]
            foreach ($entry in $entries) {
                $identity = Get-JsonPropertyValue -Object $entry.Profile -Name 'identity'
                if ($null -eq $identity) { continue }
                $requires = [string](Get-JsonPropertyValue -Object $identity -Name 'requiresOemSubPath')
                if (-not [string]::IsNullOrWhiteSpace($requires)) { continue }
                $keys = @(Get-JsonPropertyValue -Object $identity -Name 'oemKeys')
                $keyHit = $false
                foreach ($k in $keys) {
                    if ($null -ne $k -and ([string]$k) -ieq $n) { $keyHit = $true; break }
                }
                if (-not $keyHit) { continue }
                $excludes = [string](Get-JsonPropertyValue -Object $identity -Name 'excludesOemSubPath')
                if (-not [string]::IsNullOrWhiteSpace($excludes)) {
                    if (Test-RfOemSubPath -Object $oemValue -Path $excludes) { continue }
                }
                return $entry.Brand
            }
        }
    }

    # 4) System Id 正则（profile identity.systemIdPatterns；resource 的 idPattern 只用于选资源）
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
        foreach ($entry in $entries) {
            $identity = Get-JsonPropertyValue -Object $entry.Profile -Name 'identity'
            if ($null -eq $identity) { continue }
            $patterns = Get-JsonPropertyValue -Object $identity -Name 'systemIdPatterns'
            foreach ($pat in @($patterns)) {
                if ($null -eq $pat -or [string]::IsNullOrWhiteSpace([string]$pat)) { continue }
                if ($sysId -match [string]$pat) { return $entry.Brand }
            }
        }
    }

    return 'Unknown'
}

# ===== 统一资源解析（设计 §5 / §5.2）=====
# Resolve-RfResources：一次连接后枚举标准集合、按 profile 选择成员/跟随链接/展开模板变量，
# 结果写入 $script:RfRes。单字段失败不抛（字段为 $null，并记入 Errors）；调用方自查必需字段。
# Resolve-BiosRegistry：按 §5.2 候选链找含 RegistryEntries.Attributes 的注册表文档。

# 一次性展开 {system}/{manager}/{chassis}/{bios}/{registries}/{registryStore}/{schemas} 模板。
function Expand-RfResourceTemplate {
    param([string]$Template, [hashtable]$Variables)
    if ([string]::IsNullOrWhiteSpace($Template)) { return $null }
    $out = $Template
    foreach ($k in $Variables.Keys) {
        $val = ''
        if ($null -ne $Variables[$k]) { $val = [string]$Variables[$k] }
        $pattern = '\{' + [regex]::Escape([string]$k) + '\}'
        $out = [System.Text.RegularExpressions.Regex]::Replace($out, $pattern, $val, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    return $out
}

# 取资源路径最后一段（成员 Id）。
function Get-RfPathId {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    $p = $Path.Trim().TrimEnd('/')
    if ($p -eq '') { return '' }
    $segs = $p.Split('/')
    return [string]$segs[$segs.Count - 1]
}

# 规范化 profile 里的模式数组：过滤 $null/空串（避免 @($null) 带来的伪元素）。
function Get-RfPatternArray {
    param($Value)
    $out = New-Object System.Collections.ArrayList
    foreach ($v in @($Value)) {
        if ($null -eq $v) { continue }
        $s = [string]$v
        if ([string]::IsNullOrWhiteSpace($s)) { continue }
        [void]$out.Add($s)
    }
    return $out.ToArray()
}

# 按 '/' 分段跟随链接（如 Actions/ComputerSystem.Reset、@Redfish.Settings/SettingsObject），
# 返回目标 @odata.id / target / 字符串；兼容动作键带 '#' 前缀（#ComputerSystem.Reset）。
function Resolve-RfLinkPath {
    param($Doc, [string]$LinkPath)
    if ($null -eq $Doc -or [string]::IsNullOrWhiteSpace($LinkPath)) { return $null }
    $cur = $Doc
    foreach ($seg in $LinkPath.Split('/')) {
        if ([string]::IsNullOrWhiteSpace($seg)) { continue }
        $next = Get-JsonPropertyValue -Object $cur -Name $seg
        if ($null -eq $next -and $seg[0] -ne '#') { $next = Get-JsonPropertyValue -Object $cur -Name ('#' + $seg) }
        if ($null -eq $next) { return $null }
        $cur = $next
    }
    if ($cur -is [string]) {
        if ([string]::IsNullOrWhiteSpace($cur)) { return $null }
        return $cur
    }
    $oid = Get-JsonPropertyValue -Object $cur -Name '@odata.id'
    if ($null -ne $oid -and -not [string]::IsNullOrWhiteSpace([string]$oid)) { return [string]$oid }
    $target = Get-JsonPropertyValue -Object $cur -Name 'target'
    if ($null -ne $target -and -not [string]::IsNullOrWhiteSpace([string]$target)) { return [string]$target }
    return $null
}

# 容错 GET：失败返回 $null；传 Errors 时追加中文错误消息（不抛）。
function Get-RfDocSafe {
    param([string]$Path, $Errors, [string]$Label = '')
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    try {
        return (Get-Rf -Path $Path)
    } catch {
        if ($null -ne $Errors) {
            $name = $Label
            if ([string]::IsNullOrWhiteSpace($name)) { $name = $Path }
            [void]$Errors.Add(("资源解析失败：{0}（{1}）" -f $name, $_.Exception.Message))
        }
        return $null
    }
}

# 从集合选成员：显式 Id > profile 模式 > 首成员；集合不可用时按 idPattern 字面量或 '1' 回退构造路径。
function Select-RfCollectionMember {
    param(
        [string]$CollectionPath,
        [string]$ExplicitId = '',
        [string[]]$IdPatterns = @(),
        $Errors = $null,
        [string]$Label = '',
        [switch]$WarnNoPattern
    )
    $result = [pscustomobject]@{ Path = $null; Id = ''; Doc = $null }

    $coll = $null
    if (-not [string]::IsNullOrWhiteSpace($CollectionPath)) {
        try { $coll = Get-Rf -Path $CollectionPath } catch { $coll = $null }
    }

    $members = @()
    if ($null -ne $coll) {
        $m = Get-JsonPropertyValue -Object $coll -Name 'Members'
        if ($null -ne $m) { $members = @($m) }
    }

    $chosen = $null
    if ($members.Count -gt 0) {
        if (-not [string]::IsNullOrWhiteSpace($ExplicitId)) {
            foreach ($m in $members) {
                $oid = Get-JsonPropertyValue -Object $m -Name '@odata.id'
                if ($null -ne $oid -and (Get-RfPathId ([string]$oid)) -ieq $ExplicitId) { $chosen = $m; break }
            }
        }
        if ($null -eq $chosen -and [string]::IsNullOrWhiteSpace($ExplicitId) -and @($IdPatterns).Count -gt 0) {
            foreach ($pat in @($IdPatterns)) {
                if ([string]::IsNullOrWhiteSpace($pat)) { continue }
                foreach ($m in $members) {
                    $oid = Get-JsonPropertyValue -Object $m -Name '@odata.id'
                    $id = Get-RfPathId ([string]$oid)
                    if ($id -and $id -match [string]$pat) { $chosen = $m; break }
                }
                if ($null -ne $chosen) { break }
            }
        }
        # 显式 Id 未在集合中出现时保留显式 Id（走下方构造路径），不擅自改选首成员。
        if ($null -eq $chosen -and [string]::IsNullOrWhiteSpace($ExplicitId)) {
            $chosen = $members[0]
            if ($WarnNoPattern -and @($IdPatterns).Count -gt 0 -and $null -ne $Errors) {
                [void]$Errors.Add(("资源选择：{0} 成员未匹配 idPattern，已回退首成员" -f $Label))
            }
        }
        $oid = Get-JsonPropertyValue -Object $chosen -Name '@odata.id'
        if ($null -ne $oid -and -not [string]::IsNullOrWhiteSpace([string]$oid)) {
            $result.Path = [string]$oid
            $result.Id = Get-RfPathId $result.Path
        }
    }

    if ([string]::IsNullOrWhiteSpace($result.Path) -and -not [string]::IsNullOrWhiteSpace($CollectionPath)) {
        $id = $ExplicitId
        if ([string]::IsNullOrWhiteSpace($id)) {
            foreach ($pat in @($IdPatterns)) {
                if ([string]::IsNullOrWhiteSpace($pat)) { continue }
                # 仅当模式可作为字面 Id 时回退（含正则元字符则跳过）
                if ($pat -match '[\\\^\$\*\+\?\[\]\(\)\{\}\|]') { continue }
                $id = [string]$pat
                break
            }
        }
        if ([string]::IsNullOrWhiteSpace($id)) { $id = '1' }
        $result.Id = $id
        $result.Path = $CollectionPath.TrimEnd('/') + '/' + $id
    }

    if (-not [string]::IsNullOrWhiteSpace($result.Path) -and -not [string]::IsNullOrWhiteSpace($CollectionPath)) {
        $result.Doc = Get-RfDocSafe -Path $result.Path
    }
    return $result
}

# 解析统一资源并写入 $script:RfRes。参数均为显式覆盖（空则按 profile/文档推断）。
function Resolve-RfResources {
    param(
        [string]$Brand = '',
        [string]$SystemId = '',
        [string]$ManagerId = '',
        [string]$ChassisId = ''
    )

    $errors = New-Object System.Collections.ArrayList

    # 1) 品牌与 profile（显式覆盖优先；否则先取默认 profile 解析集合，再按文档识别品牌）
    $brandName = ''
    $profile = $null
    $forced = ConvertTo-RfBrandName -Name $Brand
    if (-not [string]::IsNullOrWhiteSpace($Brand)) {
        # 显式 -Brand 必须能解析到 profile（或显式 Unknown）；否则明确报错，不静默回落。
        if ($null -eq $forced -or ($forced -eq 'Unknown' -and $Brand.Trim() -ine 'Unknown')) {
            throw ("未找到品牌配置：{0}（scripts/brands/<brand>.brand.json 不存在或 profile.brand 不匹配）" -f $Brand.Trim())
        }
        $brandName = $forced
        $profile = Get-RfBrandProfile -Brand $forced
    } else {
        $profile = Get-RfBrandProfile -Brand ''
    }

    $resourcesCfg = Get-JsonPropertyValue -Object $profile -Name 'resources'

    # 2) Systems 集合 → 成员
    $systemCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'system'
    $systemCollection = '/redfish/v1/Systems'
    $collPath = [string](Get-JsonPropertyValue -Object $systemCfg -Name 'collection')
    if (-not [string]::IsNullOrWhiteSpace($collPath)) { $systemCollection = $collPath }
    $systemPatterns = Get-RfPatternArray (Get-JsonPropertyValue -Object $systemCfg -Name 'idPattern')
    $sysSel = Select-RfCollectionMember -CollectionPath $systemCollection -ExplicitId $SystemId -IdPatterns $systemPatterns
    $systemDoc = $sysSel.Doc
    if ($null -eq $systemDoc -and $null -ne $sysSel.Path) {
        [void]$errors.Add(("资源解析失败：ComputerSystem {0}" -f $sysSel.Path))
    }

    # 3) 未显式指定品牌时按文档识别
    if ([string]::IsNullOrWhiteSpace($brandName)) {
        # 检测提示：自动发现（$script:BmcVendor）已识别出的已知品牌作为 Override 提示。
        $hint = ''
        if (-not [string]::IsNullOrWhiteSpace($script:BmcVendor)) {
            $hintBrand = ConvertTo-RfBrandName -Name $script:BmcVendor
            if ($null -ne $hintBrand -and $hintBrand -ne 'Unknown') { $hint = $hintBrand }
        }
        $detected = Resolve-RfBrand -RootDoc $null -SystemDoc $systemDoc -ManagerDoc $null -Override $hint
        if ([string]::IsNullOrWhiteSpace($detected) -or $detected -eq 'Unknown') {
            # System 文档无法识别时，补读 Root 与 Manager 文档再识别一次（OEM 键常仅在 Root/Manager 暴露）。
            # 已能被 System 识别的品牌不触发额外请求，H3C 请求顺序保持不变。
            $rootDoc = Get-RfDocSafe -Path '/redfish/v1/'
            $mgrProbe = Select-RfCollectionMember -CollectionPath '/redfish/v1/Managers'
            $managerDoc = $mgrProbe.Doc
            $detected = Resolve-RfBrand -RootDoc $rootDoc -SystemDoc $systemDoc -ManagerDoc $managerDoc -Override $hint
        }
        $brandName = [string]$detected
        if ([string]::IsNullOrWhiteSpace($brandName)) { $brandName = 'Unknown' }
        $profile = Get-RfBrandProfile -Brand $brandName
        $resourcesCfg = Get-JsonPropertyValue -Object $profile -Name 'resources'
        $systemCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'system'
    }

    # 4) Bios 文档（路径取 System 链接，失败回退 {system}/Bios）
    $systemPath = $null
    if ($null -ne $systemDoc) { $systemPath = $sysSel.Path }
    $biosCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'bios'
    $biosLink = [string](Get-JsonPropertyValue -Object $biosCfg -Name 'link')
    $biosPath = $null
    $biosDoc = $null
    if (-not [string]::IsNullOrWhiteSpace($systemPath)) {
        $biosPath = Resolve-RfLinkPath -Doc $systemDoc -LinkPath $biosLink
        if ([string]::IsNullOrWhiteSpace($biosPath)) {
            if ([string]::IsNullOrWhiteSpace($biosLink)) { $biosLink = 'Bios' }
            $biosPath = $systemPath.TrimEnd('/') + '/' + $biosLink
        }
        $biosDoc = Get-RfDocSafe -Path $biosPath -Errors $errors -Label 'Bios'
        if ($null -eq $biosDoc) { $biosPath = $null }
    }

    # 5) BiosSettings（标准 SettingsObject 链接；否则按 profile fallback 候选链探测）
    $settingsPath = $null
    $settingsCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'biosSettings'
    if ($null -ne $biosDoc) {
        $settingsLink = [string](Get-JsonPropertyValue -Object $settingsCfg -Name 'link')
        if (-not [string]::IsNullOrWhiteSpace($settingsLink)) {
            $settingsPath = Resolve-RfLinkPath -Doc $biosDoc -LinkPath $settingsLink
        }
        if ([string]::IsNullOrWhiteSpace($settingsPath)) {
            $varsBios = @{ bios = $biosPath; system = $systemPath }
            foreach ($fb in (Get-RfPatternArray (Get-JsonPropertyValue -Object $settingsCfg -Name 'fallback'))) {
                $candidate = Expand-RfResourceTemplate -Template $fb -Variables $varsBios
                if ([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '\{') { continue }
                $doc = Get-RfDocSafe -Path $candidate
                if ($null -ne $doc) { $settingsPath = $candidate; break }
            }
        }
    }

    # 6) Managers 集合 → 成员（消费 identity.managerIdPatterns；无匹配回退首成员并告警）
    $managerCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'manager'
    $managerCollection = '/redfish/v1/Managers'
    $mColl = [string](Get-JsonPropertyValue -Object $managerCfg -Name 'collection')
    if (-not [string]::IsNullOrWhiteSpace($mColl)) { $managerCollection = $mColl }
    $identity = Get-JsonPropertyValue -Object $profile -Name 'identity'
    $managerPatterns = Get-RfPatternArray (Get-JsonPropertyValue -Object $identity -Name 'managerIdPatterns')
    if (@($managerPatterns).Count -eq 0) {
        $managerPatterns = Get-RfPatternArray (Get-JsonPropertyValue -Object $managerCfg -Name 'idPattern')
    }
    $mgrSel = Select-RfCollectionMember -CollectionPath $managerCollection -ExplicitId $ManagerId -IdPatterns $managerPatterns -Errors $errors -Label 'Manager' -WarnNoPattern
    $managerPath = $mgrSel.Path

    # 7) EthernetInterfaces（优先集合；集合不可用时按管理口 fallbackId 构造）
    $eiCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'ethernetInterfaces'
    $eiLink = [string](Get-JsonPropertyValue -Object $eiCfg -Name 'link')
    if ([string]::IsNullOrWhiteSpace($eiLink)) { $eiLink = 'EthernetInterfaces' }
    $eiPatterns = Get-RfPatternArray (Get-JsonPropertyValue -Object $eiCfg -Name 'idPattern')
    $interfaces = New-Object System.Collections.ArrayList
    if (-not [string]::IsNullOrWhiteSpace($managerPath)) {
        $eiCollPath = $managerPath.TrimEnd('/') + '/' + $eiLink
        $eiColl = $null
        try { $eiColl = Get-Rf -Path $eiCollPath } catch { $eiColl = $null }
        if ($null -ne $eiColl) {
            foreach ($m in @(Get-JsonPropertyValue -Object $eiColl -Name 'Members')) {
                if ($null -eq $m) { continue }
                $oid = [string](Get-JsonPropertyValue -Object $m -Name '@odata.id')
                if ([string]::IsNullOrWhiteSpace($oid)) { continue }
                $id = Get-RfPathId $oid
                $keep = $true
                if (@($eiPatterns).Count -gt 0) {
                    $keep = $false
                    foreach ($pat in @($eiPatterns)) {
                        if ($id -match [string]$pat) { $keep = $true; break }
                    }
                }
                if ($keep) { [void]$interfaces.Add($oid) }
            }
        }
        if ($interfaces.Count -eq 0) {
            $mgmtCfgTmp = Get-JsonPropertyValue -Object $resourcesCfg -Name 'managementInterface'
            $fbId = [string](Get-JsonPropertyValue -Object $mgmtCfgTmp -Name 'fallbackId')
            if (-not [string]::IsNullOrWhiteSpace($fbId)) {
                $fbPath = $managerPath.TrimEnd('/') + '/' + $eiLink + '/' + $fbId
                if ($null -ne (Get-RfDocSafe -Path $fbPath)) { [void]$interfaces.Add($fbPath) }
            }
        }
    }

    # 8) 管理口（idPattern 命中 > select 策略 > fallbackId）
    $mgmtCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'managementInterface'
    $mgmtPath = $null
    $mgmtPattern = [string](Get-JsonPropertyValue -Object $mgmtCfg -Name 'idPattern')
    if (-not [string]::IsNullOrWhiteSpace($mgmtPattern)) {
        foreach ($p in $interfaces) {
            if ((Get-RfPathId ([string]$p)) -match $mgmtPattern) { $mgmtPath = [string]$p; break }
        }
    }
    if ([string]::IsNullOrWhiteSpace($mgmtPath) -and $interfaces.Count -gt 0) {
        $select = [string](Get-JsonPropertyValue -Object $mgmtCfg -Name 'select')
        if ($select -eq 'first' -or [string]::IsNullOrWhiteSpace($select)) {
            $mgmtPath = [string]$interfaces[0]
        } elseif ($select -eq 'first-with-ipv4' -or $select -eq 'first-enabled') {
            foreach ($p in $interfaces) {
                $doc = Get-RfDocSafe -Path ([string]$p)
                if ($null -eq $doc) { continue }
                if ($select -eq 'first-enabled') {
                    $enabled = Get-JsonPropertyValue -Object $doc -Name 'InterfaceEnabled'
                    if ($null -eq $enabled -or [bool]$enabled) { $mgmtPath = [string]$p; break }
                } else {
                    $addrs = @(Get-JsonPropertyValue -Object $doc -Name 'IPv4Addresses')
                    $hasIp = $false
                    foreach ($a in $addrs) {
                        if ($null -eq $a) { continue }
                        $addr = [string](Get-JsonPropertyValue -Object $a -Name 'Address')
                        if (-not [string]::IsNullOrWhiteSpace($addr) -and $addr -ne '0.0.0.0') { $hasIp = $true; break }
                    }
                    if ($hasIp) { $mgmtPath = [string]$p; break }
                }
            }
            if ([string]::IsNullOrWhiteSpace($mgmtPath)) { $mgmtPath = [string]$interfaces[0] }
        }
    }
    if ([string]::IsNullOrWhiteSpace($mgmtPath)) {
        $fbId = [string](Get-JsonPropertyValue -Object $mgmtCfg -Name 'fallbackId')
        if (-not [string]::IsNullOrWhiteSpace($fbId) -and -not [string]::IsNullOrWhiteSpace($managerPath)) {
            $mgmtPath = $managerPath.TrimEnd('/') + '/' + $eiLink + '/' + $fbId
        }
    }

    # 9) Chassis（仅用于 Id；集合不可用时按 idPattern 回退）
    $chassisCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'chassis'
    $chassisCollection = '/redfish/v1/Chassis'
    $cColl = [string](Get-JsonPropertyValue -Object $chassisCfg -Name 'collection')
    if (-not [string]::IsNullOrWhiteSpace($cColl)) { $chassisCollection = $cColl }
    $chassisPatterns = Get-RfPatternArray (Get-JsonPropertyValue -Object $chassisCfg -Name 'idPattern')
    $chSel = Select-RfCollectionMember -CollectionPath $chassisCollection -ExplicitId $ChassisId -IdPatterns $chassisPatterns

    # 10) AccountService / Accounts / PasswordPolicy
    $accountPath = $null
    $accountsPath = $null
    $passwordPolicyPath = $null
    $accountDoc = $null
    $acctCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'accountService'
    $acctScope = [string](Get-JsonPropertyValue -Object $acctCfg -Name 'scope')
    $acctFallback = [string](Get-JsonPropertyValue -Object $acctCfg -Name 'fallback')
    $acctVars = @{ manager = $managerPath; system = $systemPath; chassis = $chSel.Path }

    # profile 候选链：支持“AccountService 文档”与“直接是账号集合”两种形态（如 Dell {manager}/Accounts）。
    $acctResolved = $false
    foreach ($acctCandidate in @(Get-RfPatternArray (Get-JsonPropertyValue -Object $acctCfg -Name 'candidates'))) {
        $candidatePath = Expand-RfResourceTemplate -Template ([string]$acctCandidate) -Variables $acctVars
        if ([string]::IsNullOrWhiteSpace($candidatePath) -or $candidatePath -match '\{') { continue }
        $candidateDoc = Get-RfDocSafe -Path $candidatePath
        if ($null -eq $candidateDoc) { continue }
        $candidateNames = @($candidateDoc.PSObject.Properties.Name)

        # 形态 A：AccountService 文档（含 Accounts 链接）
        $candidateAccounts = Resolve-RfLinkPath -Doc $candidateDoc -LinkPath 'Accounts'
        if (-not [string]::IsNullOrWhiteSpace($candidateAccounts)) {
            $accountPath = $candidatePath
            $accountDoc = $candidateDoc
            $accountsPath = $candidateAccounts
            $passwordPolicyPath = Resolve-RfLinkPath -Doc $candidateDoc -LinkPath 'PasswordPolicy'
            if ([string]::IsNullOrWhiteSpace($passwordPolicyPath)) {
                $passwordPolicyPath = $candidatePath.TrimEnd('/') + '/PasswordPolicy'
            }
            $acctResolved = $true
            break
        }

        # 形态 B：候选本身就是账号集合（Dell ManagerAccountCollection）
        if ($candidateNames -contains 'Members' -or $candidateNames -contains 'Members@odata.count') {
            $accountPath = $candidatePath
            $accountDoc = $candidateDoc
            $accountsPath = $candidatePath
            $passwordPolicyPath = $candidatePath.TrimEnd('/') + '/PasswordPolicy'
            $acctResolved = $true
            break
        }
    }

    if (-not $acctResolved) {
        if ($acctScope -eq 'manager') {
            if (-not [string]::IsNullOrWhiteSpace($acctFallback)) {
                $accountPath = Expand-RfResourceTemplate -Template $acctFallback -Variables $acctVars
            } elseif (-not [string]::IsNullOrWhiteSpace($managerPath)) {
                $accountPath = $managerPath.TrimEnd('/') + '/AccountService'
            }
        } else {
            $accountPath = '/redfish/v1/AccountService'
        }
        $accountDoc = Get-RfDocSafe -Path $accountPath -Errors $errors -Label 'AccountService'
        if ($null -eq $accountDoc -and -not [string]::IsNullOrWhiteSpace($acctFallback)) {
            $fbAccount = Expand-RfResourceTemplate -Template $acctFallback -Variables $acctVars
            if ($fbAccount -ne $accountPath) {
                $accountDoc = Get-RfDocSafe -Path $fbAccount
                if ($null -ne $accountDoc) { $accountPath = $fbAccount }
            }
        }
        if ($null -eq $accountDoc) { $accountPath = $null }
        if ($null -ne $accountDoc) {
            $accountsPath = Resolve-RfLinkPath -Doc $accountDoc -LinkPath 'Accounts'
            if ([string]::IsNullOrWhiteSpace($accountsPath)) { $accountsPath = $accountPath.TrimEnd('/') + '/Accounts' }
            $passwordPolicyPath = Resolve-RfLinkPath -Doc $accountDoc -LinkPath 'PasswordPolicy'
            if ([string]::IsNullOrWhiteSpace($passwordPolicyPath)) { $passwordPolicyPath = $accountPath.TrimEnd('/') + '/PasswordPolicy' }
        }
    }

    # 11) ResetAction / StorageCollection（优先资源链接，失败按 profile link 构造）
    $resetPath = $null
    if ($null -ne $systemDoc) {
        $resetLink = [string](Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $resourcesCfg -Name 'resetAction') -Name 'link')
        if (-not [string]::IsNullOrWhiteSpace($resetLink)) {
            $resetPath = Resolve-RfLinkPath -Doc $systemDoc -LinkPath $resetLink
            if ([string]::IsNullOrWhiteSpace($resetPath)) { $resetPath = $systemPath.TrimEnd('/') + '/' + $resetLink }
        }
    }
    $storagePath = $null
    if ($null -ne $systemDoc) {
        $storageCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'storage'
        $storageLinks = Get-RfPatternArray (Get-JsonPropertyValue -Object $storageCfg -Name 'links')
        foreach ($l in @($storageLinks)) {
            $p = Resolve-RfLinkPath -Doc $systemDoc -LinkPath ([string]$l)
            if (-not [string]::IsNullOrWhiteSpace($p)) { $storagePath = $p; break }
        }
        if ([string]::IsNullOrWhiteSpace($storagePath) -and @($storageLinks).Count -gt 0) {
            $storagePath = $systemPath.TrimEnd('/') + '/' + [string]$storageLinks[0]
        }
    }

    # 12) BiosRegistry 占位（优先 Bios.AttributeRegistry，否则首个非通配候选；实际解析见 Resolve-BiosRegistry）
    $registryPath = $null
    if ($null -ne $biosDoc) {
        $attrId = [string](Get-JsonPropertyValue -Object $biosDoc -Name 'AttributeRegistry')
        if (-not [string]::IsNullOrWhiteSpace($attrId)) { $registryPath = '/redfish/v1/Registries/' + $attrId }
    }
    if ([string]::IsNullOrWhiteSpace($registryPath)) {
        $regCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'biosRegistry'
        $regVars = @{
            system        = $systemPath
            manager       = $managerPath
            chassis       = $chSel.Path
            bios          = $biosPath
            registries    = '/redfish/v1/Registries'
            registryStore = [string](Get-JsonPropertyValue -Object $resourcesCfg -Name 'registryStore')
            schemas       = '/redfish/v1/schemas'
        }
        foreach ($c in @(Get-JsonPropertyValue -Object $regCfg -Name 'candidates')) {
            if ($null -eq $c) { continue }
            $t = [string]$c
            if ($t -match '\*') { continue }
            $expanded = Expand-RfResourceTemplate -Template $t -Variables $regVars
            if (-not [string]::IsNullOrWhiteSpace($expanded) -and $expanded -notmatch '\{') { $registryPath = $expanded; break }
        }
    }

    # 13) Capabilities / ProfilePath
    $capabilities = Get-JsonPropertyValue -Object $profile -Name 'capabilities'
    if ($null -eq $capabilities) { $capabilities = [pscustomobject]@{} }
    $profileBase = Get-RfBrandFileBase -Brand $brandName
    if ($brandName -eq 'Unknown') { $profileBase = '_default' }
    $profilePath = Resolve-RfBrandFilePath -Directory (Join-Path $script:RfBrandLibDir 'brands') -Name $profileBase -Extension '.brand.json'

    $rf = [pscustomobject]@{
        Brand              = $brandName
        SystemId           = $sysSel.Id
        ManagerId          = $mgrSel.Id
        ChassisId          = $chSel.Id
        System             = $systemPath
        Bios               = $biosPath
        BiosSettings       = $settingsPath
        BiosRegistry       = $registryPath
        AccountService     = $accountPath
        Accounts           = $accountsPath
        PasswordPolicy     = $passwordPolicyPath
        EthernetInterfaces = @($interfaces)
        ManagementInterface = $mgmtPath
        ResetAction        = $resetPath
        StorageCollection  = $storagePath
        Capabilities       = $capabilities
        ProfilePath        = $profilePath
        Errors             = @($errors)
    }
    $script:RfRes = $rf
    return $rf
}

# 入口脚本品牌上下文：显式 -Brand 且与当前解析品牌不同 → 用该品牌重新解析资源/能力；
# 无 -Brand → 沿用 Connect-HDM 后的识别结果；显式品牌无 profile 时抛错（不静默回落）。
function Resolve-RfActiveBrand {
    param([string]$Brand)
    if (-not [string]::IsNullOrWhiteSpace($Brand)) {
        $canonical = ConvertTo-RfBrandName -Name $Brand
        if ($null -eq $canonical -or ($canonical -eq 'Unknown' -and $Brand.Trim() -ine 'Unknown')) {
            throw ("未找到品牌配置：{0}（scripts/brands/<brand>.brand.json 不存在或 profile.brand 不匹配）" -f $Brand.Trim())
        }
        $current = ''
        if ($null -ne $script:RfRes) { $current = [string](Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand') }
        if ($canonical -ne $current) { $null = Resolve-RfResources -Brand $canonical }
        return $canonical
    }
    if ($null -ne $script:RfRes) {
        $current = [string](Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand')
        if (-not [string]::IsNullOrWhiteSpace($current)) { return $current }
    }
    return 'Unknown'
}

# 枚举 $script:RfRes.EthernetInterfaces 下的管理网口，逐个 GET 取 MAC / 链路状态 / IPv4[0]。
# 返回 @({Path,Id,Mac,AddressOrigin,Address,Enabled,IsManagement})；单口读取失败跳过（不抛）。
function Get-ManagementInterfaces {
    $out = New-Object System.Collections.ArrayList
    $paths = @()
    if ($null -ne $script:RfRes) { $paths = @($script:RfRes.EthernetInterfaces) }
    foreach ($p in $paths) {
        $path = [string]$p
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        $doc = $null
        try { $doc = Get-Rf -Path $path } catch { $doc = $null }
        if ($null -eq $doc) { continue }

        $id = [string](Get-JsonPropertyValue -Object $doc -Name 'Id')
        if ([string]::IsNullOrWhiteSpace($id)) { $id = Get-RfPathId $path }

        # IPv4 展示：优先 Address 非空且非 0.0.0.0 的条目；全部无效时回退首条（用于展示来源/地址）。
        $ip0 = $null
        $firstIp = $null
        foreach ($a in @(Get-JsonPropertyValue -Object $doc -Name 'IPv4Addresses')) {
            if ($null -eq $a) { continue }
            if ($null -eq $firstIp) { $firstIp = $a }
            $candidateAddr = [string](Get-JsonPropertyValue -Object $a -Name 'Address')
            if (-not [string]::IsNullOrWhiteSpace($candidateAddr) -and $candidateAddr -ne '0.0.0.0') { $ip0 = $a; break }
        }
        if ($null -eq $ip0) { $ip0 = $firstIp }
        $address = ''
        $origin = ''
        if ($null -ne $ip0) {
            $address = [string](Get-JsonPropertyValue -Object $ip0 -Name 'Address')
            $origin = [string](Get-JsonPropertyValue -Object $ip0 -Name 'AddressOrigin')
        }

        $enabled = $true
        $enRaw = Get-JsonPropertyValue -Object $doc -Name 'InterfaceEnabled'
        if ($null -ne $enRaw) { $enabled = [bool]$enRaw }

        $isManagement = $false
        if ($null -ne $script:RfRes) {
            $mgmt = [string](Get-JsonPropertyValue -Object $script:RfRes -Name 'ManagementInterface')
            if (-not [string]::IsNullOrWhiteSpace($mgmt)) {
                if ($mgmt -ieq $path -or (Get-RfPathId $mgmt) -ieq $id) { $isManagement = $true }
            }
        }

        [void]$out.Add([pscustomobject]@{
            Path           = $path
            Id             = $id
            Mac            = [string](Get-JsonPropertyValue -Object $doc -Name 'MACAddress')
            AddressOrigin  = $origin
            Address        = $address
            Enabled        = $enabled
            IsManagement   = $isManagement
        })
    }
    return @($out.ToArray())
}

# 选定管理网口：-PreferredId 覆盖 > profile 管理口规则（idPattern > RfRes 解析结果 > select 策略）
# > 首个启用接口。无可用接口时返回 $null 并打印原因。
function Select-ManagementInterface {
    param([string]$PreferredId = '')

    $ifaces = @(Get-ManagementInterfaces)
    if ($ifaces.Count -eq 0) {
        Write-Host '未找到可用的 BMC 管理网口（EthernetInterfaces 为空或不可读）。'
        return $null
    }

    if (-not [string]::IsNullOrWhiteSpace($PreferredId)) {
        foreach ($i in $ifaces) {
            if ($i.Id -ieq $PreferredId -or $i.Path -ieq $PreferredId) { return $i }
        }
        $avail = (@($ifaces | ForEach-Object { $_.Id }) -join ', ')
        Write-Host ("未找到接口 {0}；可用接口：{1}" -f $PreferredId, $avail)
        return $null
    }

    # profile 管理口规则
    $brand = ''
    if ($null -ne $script:RfRes) { $brand = [string](Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand') }
    $pattern = ''
    $select = ''
    try {
        $profile = Get-RfBrandProfile -Brand $brand
        $mgmt = Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $profile -Name 'resources') -Name 'managementInterface'
        if ($null -ne $mgmt) {
            $pattern = [string](Get-JsonPropertyValue -Object $mgmt -Name 'idPattern')
            $select = [string](Get-JsonPropertyValue -Object $mgmt -Name 'select')
        }
    } catch { }

    if (-not [string]::IsNullOrWhiteSpace($pattern)) {
        foreach ($i in $ifaces) {
            if ($i.Id -match $pattern) { return $i }
        }
    }

    # 统一资源解析已选中的管理口（避免与 Resolve-RfResources 结论不一致）
    if ($null -ne $script:RfRes) {
        $mgmtPath = [string](Get-JsonPropertyValue -Object $script:RfRes -Name 'ManagementInterface')
        if (-not [string]::IsNullOrWhiteSpace($mgmtPath)) {
            foreach ($i in $ifaces) {
                if ($i.Path -ieq $mgmtPath) { return $i }
            }
        }
    }

    if ($select -eq 'first-with-ipv4') {
        foreach ($i in $ifaces) {
            if (-not [string]::IsNullOrWhiteSpace($i.Address) -and $i.Address -ne '0.0.0.0') { return $i }
        }
    }
    if ($select -eq 'first' -or $select -eq '') {
        return $ifaces[0]
    }

    # first-enabled（及 first-with-ipv4 无地址时的兜底）
    foreach ($i in $ifaces) {
        if ($i.Enabled) { return $i }
    }
    Write-Host '未找到已启用的 BMC 管理网口。'
    return $null
}

# 命中后统一写缓存与 $script:RfRes.BiosRegistry（URI 字符串）。
function Complete-RfRegistryResolution {
    param($Resources, $Registry)
    $uri = Get-JsonPropertyValue -Object $Registry -Name '@odata.id'
    if ($null -ne $Resources -and $null -ne $uri -and -not [string]::IsNullOrWhiteSpace([string]$uri)) {
        try { $Resources.BiosRegistry = [string]$uri } catch { }
    }
    $script:BiosRegistryCache = $Registry
    return $Registry
}

# 在注册表集合里按名称通配找成员（最多 Max 个），返回命中的注册表本体。
function Find-RfRegistryInCollection {
    param(
        [string]$CollectionPath,
        [string]$NamePattern,
        [hashtable]$TriedIds,
        [int]$Max = 3
    )
    $coll = $null
    try { $coll = Get-Rf -Path $CollectionPath } catch { return $null }
    if ($null -eq $coll) { return $null }
    $probed = 0
    foreach ($m in @(Get-JsonPropertyValue -Object $coll -Name 'Members')) {
        if ($null -eq $m) { continue }
        $oid = [string](Get-JsonPropertyValue -Object $m -Name '@odata.id')
        if ([string]::IsNullOrWhiteSpace($oid)) { continue }
        $id = Get-RfPathId $oid
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if ($NamePattern -and ($id -notlike $NamePattern)) { continue }
        $key = $id.ToLowerInvariant()
        if ($null -ne $TriedIds -and $TriedIds.ContainsKey($key)) { continue }
        $probed++
        if ($probed -gt $Max) { break }
        if ($null -ne $TriedIds) { $TriedIds[$key] = $true }
        $reg = Get-RegistryForId -Id $id
        if ($null -ne $reg) { return $reg }
    }
    return $null
}

# 设计 §5.2：按品牌 profile 候选链 + 集合枚举找 BIOS 注册表；返回含 RegistryEntries.Attributes 的文档或 $null。
function Resolve-BiosRegistry {
    param($Resources, $BiosDoc = $null)

    if ($null -eq $Resources -and $null -ne $script:RfRes) { $Resources = $script:RfRes }

    $brand = ''
    $biosPath = ''
    if ($null -ne $Resources) {
        $b = Get-JsonPropertyValue -Object $Resources -Name 'Brand'
        if ($null -ne $b) { $brand = [string]$b }
        $bp = Get-JsonPropertyValue -Object $Resources -Name 'Bios'
        if ($null -ne $bp) { $biosPath = [string]$bp }
    }
    if ($null -eq $BiosDoc -and -not [string]::IsNullOrWhiteSpace($biosPath)) {
        try { $BiosDoc = Get-Rf -Path $biosPath } catch { $BiosDoc = $null }
    }

    $triedIds = @{}
    $triedPaths = @{}

    # 1) Bios 文档引用的注册表 Id（H3C 保留历史已知 id 优先，保持现有请求顺序）
    $ids = New-Object System.Collections.ArrayList
    if ($brand -eq 'H3C') {
        if (-not $ids.Contains('BiosAttributeRegistryH65.5.97')) { [void]$ids.Add('BiosAttributeRegistryH65.5.97') }
    }
    if ($null -ne $BiosDoc) {
        $attrId = Get-JsonPropertyValue -Object $BiosDoc -Name 'AttributeRegistry'
        if ($null -ne $attrId -and -not [string]::IsNullOrWhiteSpace([string]$attrId)) {
            if (-not $ids.Contains([string]$attrId)) { [void]$ids.Add([string]$attrId) }
        }
    }
    foreach ($id in $ids) {
        $key = ([string]$id).ToLowerInvariant()
        if ($triedIds.ContainsKey($key)) { continue }
        $triedIds[$key] = $true
        $reg = Get-RegistryForId -Id ([string]$id)
        if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }
    }

    # 2) profile 候选链（{system}/{manager}/{chassis}/{bios}/{registries}/{registryStore}/{schemas}）
    $profile = Get-RfBrandProfile -Brand $brand
    $resourcesCfg = Get-JsonPropertyValue -Object $profile -Name 'resources'
    $regCfg = Get-JsonPropertyValue -Object $resourcesCfg -Name 'biosRegistry'
    $systemPath = ''
    $managerPath = ''
    $chassisPath = ''
    if ($null -ne $Resources) {
        $v = Get-JsonPropertyValue -Object $Resources -Name 'System'
        if ($null -ne $v) { $systemPath = [string]$v }
        $v = Get-JsonPropertyValue -Object $Resources -Name 'ManagementInterface'
        if ($null -ne $v) {
            $managerPath = [string]$v
            if ($managerPath -match '^(.*?)/EthernetInterfaces/') { $managerPath = $Matches[1] }
        }
        $cid = Get-JsonPropertyValue -Object $Resources -Name 'ChassisId'
        if ($null -ne $cid -and -not [string]::IsNullOrWhiteSpace([string]$cid)) { $chassisPath = '/redfish/v1/Chassis/' + [string]$cid }
    }
    $vars = @{
        system        = $systemPath
        manager       = $managerPath
        chassis       = $chassisPath
        bios          = $biosPath
        registries    = '/redfish/v1/Registries'
        registryStore = [string](Get-JsonPropertyValue -Object $resourcesCfg -Name 'registryStore')
        schemas       = '/redfish/v1/schemas'
    }

    $schemaCandidate = $false
    foreach ($c in @(Get-JsonPropertyValue -Object $regCfg -Name 'candidates')) {
        if ($null -eq $c) { continue }
        $template = [string]$c
        if ($template -match '\{schemas\}') { $schemaCandidate = $true }
        $expanded = Expand-RfResourceTemplate -Template $template -Variables $vars
        if ([string]::IsNullOrWhiteSpace($expanded) -or $expanded -match '\{') { continue }
        if ($expanded -match '\*') {
            $idx = $expanded.LastIndexOf('/')
            if ($idx -gt 0) {
                $collPath = $expanded.Substring(0, $idx)
                $namePattern = $expanded.Substring($idx + 1)
                $reg = Find-RfRegistryInCollection -CollectionPath $collPath -NamePattern $namePattern -TriedIds $triedIds
                if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }
            }
            continue
        }
        $key = $expanded.ToLowerInvariant()
        if ($triedPaths.ContainsKey($key)) { continue }
        $triedPaths[$key] = $true
        $doc = $null
        try { $doc = Get-Rf -Path $expanded } catch { $doc = $null }
        $reg = Resolve-RegistryDoc -Doc $doc
        if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }
    }

    # 3) 华为风格 RegistryStore（仅当 profile 声明 resources.registryStore）
    $registryStore = [string]$vars['registryStore']
    if (-not [string]::IsNullOrWhiteSpace($registryStore)) {
        $rid = ''
        if ($null -ne $BiosDoc) {
            $attrId = Get-JsonPropertyValue -Object $BiosDoc -Name 'AttributeRegistry'
            if ($null -ne $attrId) { $rid = [string]$attrId }
        }
        if ([string]::IsNullOrWhiteSpace($rid)) { $rid = 'BiosAttributeRegistry' }
        $storePath = $registryStore.TrimEnd('/') + '/en/' + $rid + '.json'
        $key = $storePath.ToLowerInvariant()
        if (-not $triedPaths.ContainsKey($key)) {
            $triedPaths[$key] = $true
            $doc = $null
            try { $doc = Get-Rf -Path $storePath } catch { $doc = $null }
            $reg = Resolve-RegistryDoc -Doc $doc
            if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }
        }
    }

    # 4) 联想风格 schemas/registries（仅当 profile 用到 {schemas}）
    if ($schemaCandidate) {
        foreach ($name in @('BiosAttributeRegistry.1.0.0.json', 'BiosAttributeRegistry.json')) {
            $p = '/redfish/v1/schemas/registries/' + $name
            $key = $p.ToLowerInvariant()
            if ($triedPaths.ContainsKey($key)) { continue }
            $triedPaths[$key] = $true
            $doc = $null
            try { $doc = Get-Rf -Path $p } catch { $doc = $null }
            $reg = Resolve-RegistryDoc -Doc $doc
            if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }
        }
    }

    # 5) 兜底：枚举 /redfish/v1/Registries，最多探测 3 个成员（命中即返回，不再继续）
    $reg = Find-RfRegistryInCollection -CollectionPath '/redfish/v1/Registries' -NamePattern '' -TriedIds $triedIds -Max 3
    if ($null -ne $reg) { return (Complete-RfRegistryResolution -Resources $Resources -Registry $reg) }

    return $null
}

# 取品牌对应的 profile 文件基名（用于定位同名 .brand.ps1）；找不到 profile 时返回品牌名本身。
function Get-RfBrandFileBase {
    param([string]$Brand)
    if ([string]::IsNullOrWhiteSpace($Brand)) { return '' }
    $name = $Brand.Trim()
    $dir = Join-Path $script:RfBrandLibDir 'brands'
    $direct = Resolve-RfBrandFilePath -Directory $dir -Name $name -Extension '.brand.json'
    if ($null -ne $direct) { return ([System.IO.Path]::GetFileName($direct) -replace '\.brand\.json$', '') }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.brand.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $candidate = Read-RfBrandProfileFile -Path $f.FullName
        if ($null -eq $candidate) { continue }
        $candidateBrand = [string](Get-JsonPropertyValue -Object $candidate -Name 'brand')
        if (-not [string]::IsNullOrWhiteSpace($candidateBrand) -and $candidateBrand -ieq $name) {
            return ($f.Name -replace '\.brand\.json$', '')
        }
    }
    return $name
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
        # 钩子文件与 profile 文件同名（基名一致）；品牌名≠文件名时按 profile 的 brand 字段反查
        $hookBase = Get-RfBrandFileBase -Brand $brandName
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

# ===== BIOS 语义清单与品牌映射编译（设计 §7：双来源、单执行路径）=====

# 读取并解析必需 JSON（需求清单 / 品牌映射）；缺失或解析失败直接抛带路径的错误，不静默回落。
function Read-RfBiosProfileJson {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ("{0}不存在：{1}" -f $Label, $Path)
    }
    $obj = $null
    try {
        $obj = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8) | ConvertFrom-Json
    } catch {
        throw ("{0} JSON 解析失败：{1}（{2}）" -f $Label, $Path, $_.Exception.Message)
    }
    if ($null -eq $obj) { throw ("{0}内容为空：{1}" -f $Label, $Path) }
    return $obj
}

# ===== BIOS 属性目录 × 用户目标表（设计 §7.4 / §8）=====

# 归一化目标表 apply 取值：缺省 true；兼容布尔与 true/True/1/yes 与 false/False/0/no；
# 其它取值直接报错（不静默猜测，避免 "False" 被误判为真）。
function ConvertTo-BiosApplyFlag {
    param([AllowNull()]$Value, [string]$Context = '')
    if ($null -eq $Value) { return $true }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) { return ([double]$Value -ne 0) }
    $s = ([string]$Value).Trim()
    if ($s -eq '') { return $true }
    if ($s -imatch '^(1|true|yes|y)$') { return $true }
    if ($s -imatch '^(0|false|no|n)$') { return $false }
    $prefix = ''
    if (-not [string]::IsNullOrWhiteSpace($Context)) { $prefix = $Context + ' ' }
    throw ("{0}apply 取值非法：{1}（仅支持 true/false/1/0）" -f $prefix, $s)
}

# 解析品牌 BIOS 属性目录路径：scripts/bios-profiles/<brand>.catalog.json（文件名大小写不敏感）。
# 品牌名与文件名不一致时（如 XorcoreBMC ↔ xorcore.catalog.json），按 profile 的 biosMapFile 基名反查。
# 文件不存在返回 $null（调用方据此回退现有语义行）。
function Get-BiosCatalogPath {
    param([string]$Brand)

    if ([string]::IsNullOrWhiteSpace($Brand)) { return $null }
    $name = $Brand.Trim()
    $profilesDir = Join-Path $script:RfBrandLibDir 'bios-profiles'
    if (-not (Test-Path -LiteralPath $profilesDir -PathType Container)) { return $null }

    $bases = New-Object System.Collections.ArrayList
    [void]$bases.Add($name)
    $canonical = ConvertTo-RfBrandName -Name $name
    if (-not [string]::IsNullOrWhiteSpace($canonical) -and $canonical -ine $name) { [void]$bases.Add($canonical) }
    $profile = Get-RfBrandProfile -Brand $name
    $mapFile = [string](Get-JsonPropertyValue -Object $profile -Name 'biosMapFile')
    if (-not [string]::IsNullOrWhiteSpace($mapFile)) {
        if ($mapFile -imatch '\.map\.json$') { [void]$bases.Add(($mapFile -ireplace '\.map\.json$', '')) }
        else { [void]$bases.Add([System.IO.Path]::GetFileNameWithoutExtension($mapFile)) }
    }

    foreach ($b in $bases) {
        $candidate = [string]$b
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if ($candidate -match '[\\/\*\?\:\|\<\>"]') { continue }
        $p = Resolve-RfBrandFilePath -Directory $profilesDir -Name $candidate -Extension '.catalog.json'
        if ($null -ne $p) { return $p }
    }
    return $null
}

# 读取用户目标表（CSV 或 JSON），统一为 { brand; version; items=[{field,target,apply,group,note}] }。
# CSV：UTF-8 BOM/中文/引号内逗号/空行均可；JSON：按 items[]。
# apply 缺省 true（见 ConvertTo-BiosApplyFlag）；空 field 整行的空记录跳过，其余缺 field 视为非法行直接报错。
function Read-BiosTargetTable {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'Read-BiosTargetTable：缺少 -Path（目标表 .csv / .json）'
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ("目标表不存在：{0}" -f $Path)
    }

    $brand = ''
    $version = 0
    $rawItems = @()
    $ext = [System.IO.Path]::GetExtension($Path)
    if ($ext -ieq '.json') {
        $doc = $null
        try {
            $doc = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8) | ConvertFrom-Json
        } catch {
            throw ("目标表 JSON 解析失败：{0}（{1}）" -f $Path, $_.Exception.Message)
        }
        if ($null -eq $doc) { throw ("目标表内容为空：{0}" -f $Path) }
        $brand = [string](Get-JsonPropertyValue -Object $doc -Name 'brand')
        $rawVersion = Get-JsonPropertyValue -Object $doc -Name 'version'
        if ($null -ne $rawVersion) { $version = [int]$rawVersion }
        $rawItems = @(Get-JsonPropertyValue -Object $doc -Name 'items')
    } elseif ($ext -ieq '.csv') {
        try {
            $rawItems = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
        } catch {
            throw ("目标表 CSV 解析失败：{0}（{1}）" -f $Path, $_.Exception.Message)
        }
    } else {
        throw ("目标表扩展名不受支持（仅 .csv / .json）：{0}" -f $Path)
    }

    $items = New-Object System.Collections.ArrayList
    $rowNo = 0
    foreach ($raw in $rawItems) {
        if ($null -eq $raw) { continue }
        $rowNo++
        $field = [string](Get-JsonPropertyValue -Object $raw -Name 'field')
        if ([string]::IsNullOrWhiteSpace($field)) {
            $allEmpty = $true
            foreach ($p in $raw.PSObject.Properties) {
                if (-not [string]::IsNullOrWhiteSpace([string]$p.Value)) { $allEmpty = $false; break }
            }
            if ($allEmpty) { continue }
            throw ("目标表第 {0} 行缺少 field：{1}" -f $rowNo, $Path)
        }
        $apply = $true
        $applyRaw = Get-JsonPropertyValue -Object $raw -Name 'apply'
        if ($null -ne $applyRaw) {
            $apply = ConvertTo-BiosApplyFlag -Value $applyRaw -Context ('目标表第 ' + $rowNo + ' 行 field=' + $field)
        }
        [void]$items.Add([pscustomobject]@{
            field  = $field.Trim()
            target = [string](Get-JsonPropertyValue -Object $raw -Name 'target')
            apply  = $apply
            group  = [string](Get-JsonPropertyValue -Object $raw -Name 'group')
            note   = [string](Get-JsonPropertyValue -Object $raw -Name 'note')
        })
    }

    return [pscustomobject]@{
        brand   = $brand
        version = $version
        items   = @($items.ToArray())
    }
}

# 目录（属性元数据）+ 目标表（用户点名/取值）→ 合并行。
# 行字段：key,label,field,target,mode,status,group,risk,type,values,bounds,readonly,curated,priority,configured,note,menu。
# 规则（设计 §7.4 / §8）：
#   1. 目标表按 field 大小写不敏感匹配；apply=true 且给了非空 target 的行 mode=change；未点名 / apply=false / 未给 target 的行 mode=confirm（不可写）；
#   2. 同字段重复：目标相同合并为一行（apply 取或、group/note 取首个非空），目标不同整批拒绝；
#   3. 目标表中不在目录内的字段以 status=unknown-field 的行返回，由 Get-ActiveManifest 分流到 unsupported（不产生 bios 行、不静默丢弃）；
#   4. 档位覆盖冲突：目标表写入 ApplicationProfileConfiguration（值非 Manual Mode）时，禁止同批写入其它 group='perf' 且 curated 的项 → 整批拒绝。
#      说明文档未列明"受档位覆盖的项"清单，故采用回退规则（同批任意 group='perf' 且 curated=true 的其它项即视为冲突）。
function Merge-BiosCatalogWithTargets {
    param($Catalog, $Targets)

    if ($null -eq $Catalog) { throw 'Merge-BiosCatalogWithTargets：缺少 -Catalog（品牌属性目录）' }
    $catalogItems = @(Get-JsonPropertyValue -Object $Catalog -Name 'items')
    $targetItems = @()
    if ($null -ne $Targets) { $targetItems = @(Get-JsonPropertyValue -Object $Targets -Name 'items') }

    # ---- 目录字段索引（小写 field → 目录项）----
    $catByField = @{}
    foreach ($ci in $catalogItems) {
        if ($null -eq $ci) { continue }
        $f = [string](Get-JsonPropertyValue -Object $ci -Name 'field')
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        $catByField[$f.Trim().ToLowerInvariant()] = $ci
    }

    # ---- 目标表去重排序 + 同字段冲突检测 ----
    $order = New-Object System.Collections.ArrayList
    $byField = @{}
    $rowNo = 0
    foreach ($ti in $targetItems) {
        if ($null -eq $ti) { continue }
        $rowNo++
        $f = [string](Get-JsonPropertyValue -Object $ti -Name 'field')
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        $f = $f.Trim()
        $key = $f.ToLowerInvariant()
        $apply = $true
        $applyRaw = Get-JsonPropertyValue -Object $ti -Name 'apply'
        if ($null -ne $applyRaw) {
            $apply = ConvertTo-BiosApplyFlag -Value $applyRaw -Context ('目标表第 ' + $rowNo + ' 行 field=' + $f)
        }
        $target = [string](Get-JsonPropertyValue -Object $ti -Name 'target')
        $group = [string](Get-JsonPropertyValue -Object $ti -Name 'group')
        $note = [string](Get-JsonPropertyValue -Object $ti -Name 'note')

        if ($byField.ContainsKey($key)) {
            $prev = $byField[$key]
            if ($prev.target -ine $target) {
                throw ("同字段冲突：目标表中 {0} 同时给出不同目标值（{1} / {2}），整批拒绝；请只保留一行" -f $prev.field, $prev.target, $target)
            }
            $prev.apply = ($prev.apply -or $apply)
            if ([string]::IsNullOrWhiteSpace([string]$prev.group) -and -not [string]::IsNullOrWhiteSpace($group)) { $prev.group = $group }
            if ([string]::IsNullOrWhiteSpace([string]$prev.note) -and -not [string]::IsNullOrWhiteSpace($note)) { $prev.note = $note }
            continue
        }
        $byField[$key] = [pscustomobject]@{ field = $f; target = $target; apply = $apply; group = $group; note = $note }
        [void]$order.Add($key)
    }

    # ---- 档位覆盖冲突（回退规则）----
    $profileKey = 'applicationprofileconfiguration'
    if ($byField.ContainsKey($profileKey)) {
        $profileEntry = $byField[$profileKey]
        $profileTarget = ([string]$profileEntry.target).Trim()
        if ($profileEntry.apply -and -not [string]::IsNullOrWhiteSpace($profileTarget) -and $profileTarget -ine 'Manual Mode') {
            $conflicts = @()
            foreach ($k in $order) {
                if ($k -eq $profileKey) { continue }
                $entry = $byField[$k]
                if (-not $entry.apply) { continue }
                if (-not $catByField.ContainsKey($k)) { continue }
                $ci = $catByField[$k]
                $grp = [string](Get-JsonPropertyValue -Object $ci -Name 'group')
                $curated = Get-JsonPropertyValue -Object $ci -Name 'curated'
                if ($grp -ieq 'perf' -and $null -ne $curated -and [bool]$curated) { $conflicts += [string]$entry.field }
            }
            if ($conflicts.Count -gt 0) {
                throw ("档位覆盖冲突：目标表写入 ApplicationProfileConfiguration={0}，同时写入受档位覆盖的 perf 项（{1}），整批拒绝；请置为 Manual Mode 或分批下发" -f $profileTarget, ($conflicts -join '、'))
            }
        }
    }

    # ---- 生成目录行（目录全量；未点名项 configured=false / mode=confirm / target 空）----
    $rows = New-Object System.Collections.ArrayList
    foreach ($ci in $catalogItems) {
        if ($null -eq $ci) { continue }
        $field = [string](Get-JsonPropertyValue -Object $ci -Name 'field')
        if ([string]::IsNullOrWhiteSpace($field)) { continue }
        $t = $null
        if ($byField.ContainsKey($field.Trim().ToLowerInvariant())) { $t = $byField[$field.Trim().ToLowerInvariant()] }

        $target = ''
        $mode = 'confirm'
        if ($null -ne $t) {
            $target = [string]$t.target
            if ($t.apply -and -not [string]::IsNullOrWhiteSpace($target)) { $mode = 'change' }
        }
        $status = [string](Get-JsonPropertyValue -Object $ci -Name 'status')
        if ([string]::IsNullOrWhiteSpace($status)) { $status = 'mapped' }
        $group = [string](Get-JsonPropertyValue -Object $ci -Name 'group')
        if ([string]::IsNullOrWhiteSpace($group) -and $null -ne $t) { $group = [string]$t.group }

        $values = @()
        foreach ($v in @(Get-JsonPropertyValue -Object $ci -Name 'values')) {
            if ($null -ne $v) { $values += $v }
        }
        $lowerBound = Get-JsonPropertyValue -Object $ci -Name 'lowerBound'
        $upperBound = Get-JsonPropertyValue -Object $ci -Name 'upperBound'
        $bounds = $null
        if ($null -ne $lowerBound -or $null -ne $upperBound) {
            $bounds = [pscustomobject]@{ lowerBound = $lowerBound; upperBound = $upperBound }
        }

        # note：目标表（用户意图）优先，未点名时用目录注记，避免默认模板与目录重复拼接
        $note = ''
        if ($null -ne $t -and -not [string]::IsNullOrWhiteSpace([string]$t.note)) { $note = [string]$t.note }
        else { $note = [string](Get-JsonPropertyValue -Object $ci -Name 'note') }

        $priority = 100
        $priorityRaw = Get-JsonPropertyValue -Object $ci -Name 'priority'
        if ($null -ne $priorityRaw) { $priority = [int]$priorityRaw }

        [void]$rows.Add([pscustomobject]@{
            key        = [string](Get-JsonPropertyValue -Object $ci -Name 'key')
            label      = [string](Get-JsonPropertyValue -Object $ci -Name 'label')
            field      = $field
            target     = $target
            mode       = $mode
            status     = $status
            group      = $group
            risk       = [string](Get-JsonPropertyValue -Object $ci -Name 'risk')
            type       = [string](Get-JsonPropertyValue -Object $ci -Name 'type')
            values     = @($values)
            bounds     = $bounds
            readonly   = [bool](Get-JsonPropertyValue -Object $ci -Name 'readonly')
            curated    = [bool](Get-JsonPropertyValue -Object $ci -Name 'curated')
            priority   = $priority
            configured = ($null -ne $t)
            note       = $note
            menu       = [string](Get-JsonPropertyValue -Object $ci -Name 'menu')
        })
    }

    # ---- 目标表中不在目录内的字段：以 status=unknown-field 的行返回（调用方分流到 unsupported）----
    foreach ($k in $order) {
        if ($catByField.ContainsKey($k)) { continue }
        $t = $byField[$k]
        [void]$rows.Add([pscustomobject]@{
            key        = [string]$t.field
            label      = [string]$t.field
            field      = [string]$t.field
            target     = [string]$t.target
            mode       = 'confirm'
            status     = 'unknown-field'
            group      = [string]$t.group
            risk       = ''
            type       = ''
            values     = @()
            bounds     = $null
            readonly   = $false
            curated    = $false
            priority   = 100
            configured = $true
            note       = [string]$t.note
            menu       = ''
        })
    }

    return @($rows.ToArray())
}

# 统一 manifest 入口：H3C 原样返回 bios-targets.json（Legacy）；非 H3C 把
# requirements.json + <brand>.map.json 编译成现有 manifest 行（Semantic），
# 复用 New-BiosPlan / Get-Verdict / CheckAll，不新增并行执行路径。
# 非 H3C 且存在品牌属性目录（<brand>.catalog.json）时，用"目录 + 目标表"合并结果替换语义行，
# 并把目录 groups 挂到返回值（GUI 分栏展示）；-TargetPath 缺省用 <brand>.targets.default.json，
# 该文件不存在则回退现有语义行。
# -ManifestPath 仅 H3C 生效；-MapPath / -TargetPath 仅非 H3C 生效；误传只提示不抛错。
function Get-ActiveManifest {
    param(
        [string]$Brand,
        [string]$ManifestPath = '',
        [string]$MapPath = '',
        [string]$TargetPath = ''
    )

    if ([string]::IsNullOrWhiteSpace($Brand)) {
        throw 'Get-ActiveManifest：缺少 -Brand（由品牌决定 H3C/非 H3C 执行路径）'
    }
    $brandName = ConvertTo-RfBrandName -Name $Brand
    if ($null -eq $brandName) { $brandName = $Brand.Trim() }

    # ---- H3C：Legacy，清单原样返回 ----
    if ($brandName -ieq 'H3C') {
        if (-not [string]::IsNullOrWhiteSpace($MapPath)) {
            Write-Warning ("该参数仅对 非 H3C 品牌 生效，已忽略：-MapPath {0}" -f $MapPath)
        }
        if (-not [string]::IsNullOrWhiteSpace($TargetPath)) {
            Write-Warning ("该参数仅对 非 H3C 品牌 生效，已忽略：-TargetPath {0}" -f $TargetPath)
        }
        $path = $ManifestPath
        if ([string]::IsNullOrWhiteSpace($path)) {
            $path = Join-Path $script:RfBrandLibDir 'bios-targets.json'
        }
        $manifest = Get-Manifest -Path $path
        if ($null -eq $manifest.PSObject.Properties['Mode']) {
            $manifest | Add-Member -NotePropertyName Mode -NotePropertyValue 'Legacy'
        } else {
            $manifest.Mode = 'Legacy'
        }
        if ($null -eq $manifest.PSObject.Properties['unsupported']) {
            $manifest | Add-Member -NotePropertyName unsupported -NotePropertyValue @()
        } else {
            $manifest.unsupported = @()
        }
        return $manifest
    }

    # ---- 非 H3C：-ManifestPath 默认值不读取/不校验；仅显式非默认值时提示 ----
    if (-not [string]::IsNullOrWhiteSpace($ManifestPath)) {
        $defaultPath = Join-Path $script:RfBrandLibDir 'bios-targets.json'
        $isDefault = ($ManifestPath -ieq $defaultPath) -or ([System.IO.Path]::GetFileName($ManifestPath) -ieq 'bios-targets.json')
        if (-not $isDefault) {
            Write-Warning ("该参数仅对 H3C 生效，已忽略：-ManifestPath {0}" -f $ManifestPath)
        }
    }

    # ---- 读取需求清单与品牌映射 ----
    $profilesDir = Join-Path $script:RfBrandLibDir 'bios-profiles'
    $requirements = Read-RfBiosProfileJson -Path (Join-Path $profilesDir 'requirements.json') -Label 'BIOS 语义需求清单'

    $profile = Get-RfBrandProfile -Brand $brandName
    $mapFileName = [string](Get-JsonPropertyValue -Object $profile -Name 'biosMapFile')
    if ([string]::IsNullOrWhiteSpace($mapFileName)) {
        $mapFileName = $brandName.ToLowerInvariant() + '.map.json'
    }
    $resolvedMapPath = $MapPath
    if ([string]::IsNullOrWhiteSpace($resolvedMapPath)) {
        $resolvedMapPath = Join-Path $profilesDir $mapFileName
    }
    $map = Read-RfBiosProfileJson -Path $resolvedMapPath -Label ('品牌 BIOS 映射（' + $brandName + '）')
    $mapItems = Get-JsonPropertyValue -Object $map -Name 'items'
    if ($null -eq $mapItems) {
        throw ("品牌 BIOS 映射缺少 items：{0}" -f $resolvedMapPath)
    }

    # ---- 编译 bios 行 / unsupported ----
    $bios = New-Object System.Collections.ArrayList
    $unsupported = New-Object System.Collections.ArrayList

    foreach ($reqItem in @(Get-JsonPropertyValue -Object $requirements -Name 'items')) {
        if ($null -eq $reqItem) { continue }
        $key = [string](Get-JsonPropertyValue -Object $reqItem -Name 'key')
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        $label = [string](Get-JsonPropertyValue -Object $reqItem -Name 'label')
        $reqMode = [string](Get-JsonPropertyValue -Object $reqItem -Name 'mode')
        $defaultTarget = [string](Get-JsonPropertyValue -Object $reqItem -Name 'defaultTarget')

        $mapItem = Get-JsonPropertyValue -Object $mapItems -Name $key
        if ($null -eq $mapItem) {
            [void]$unsupported.Add([pscustomobject]@{
                key    = $key
                label  = $label
                status = 'unsupported'
                reason = '品牌映射未声明该语义项'
            })
            continue
        }

        $status = [string](Get-JsonPropertyValue -Object $mapItem -Name 'status')
        if ([string]::IsNullOrWhiteSpace($status)) { $status = 'needs-confirm' }
        $statusLower = $status.ToLowerInvariant()
        $reason = [string](Get-JsonPropertyValue -Object $mapItem -Name 'reason')

        # unsupported / not-applicable：不进入 bios
        if ($statusLower -eq 'unsupported' -or $statusLower -eq 'not-applicable') {
            [void]$unsupported.Add([pscustomobject]@{
                key    = $key
                label  = $label
                status = $status
                reason = $reason
            })
            continue
        }

        # 收集有效属性（过滤 $null）
        $attrList = New-Object System.Collections.ArrayList
        foreach ($a in @(Get-JsonPropertyValue -Object $mapItem -Name 'attributes')) {
            if ($null -ne $a) { [void]$attrList.Add($a) }
        }

        # mapped/needs-confirm 但无属性名 → 无法编译成行，按未支持项保留状态（供 CheckAll 单列）
        if ($attrList.Count -eq 0) {
            $noAttrReason = $reason
            if ([string]::IsNullOrWhiteSpace($noAttrReason)) { $noAttrReason = '品牌映射未提供属性名' }
            [void]$unsupported.Add([pscustomobject]@{
                key    = $key
                label  = $label
                status = $status
                reason = $noAttrReason
            })
            continue
        }

        # 编译模式：mapped 跟随需求（change / make-sure 均表示“确保目标值”，编译为 change；
        # 计划逻辑会在已满足时跳过，因此不会无谓写入）；needs-confirm/未知状态一律 confirm（只核对、不写）。
        $rowMode = 'confirm'
        if ($statusLower -eq 'mapped' -and ($reqMode -eq 'change' -or $reqMode -eq 'make-sure')) { $rowMode = 'change' }

        $statusNote = ''
        if ($statusLower -eq 'needs-confirm') {
            $statusNote = '品牌映射待确认'
        } elseif ($statusLower -ne 'mapped') {
            $statusNote = ('品牌映射状态未知（{0}），仅核对不写入' -f $status)
        }

        $attrCount = $attrList.Count
        for ($i = 0; $i -lt $attrCount; $i++) {
            $attr = $attrList[$i]
            $name = [string](Get-JsonPropertyValue -Object $attr -Name 'name')
            if ([string]::IsNullOrWhiteSpace($name)) {
                [void]$unsupported.Add([pscustomobject]@{
                    key    = $key
                    label  = $label
                    status = $status
                    reason = '品牌映射属性缺少 name'
                })
                continue
            }
            $target = [string](Get-JsonPropertyValue -Object $attr -Name 'target')
            if ([string]::IsNullOrWhiteSpace($target)) { $target = $defaultTarget }

            $rowKey = $key
            if ($attrCount -gt 1) { $rowKey = $key + '#' + ($i + 1) }

            $note = [string](Get-JsonPropertyValue -Object $attr -Name 'note')
            if (-not [string]::IsNullOrWhiteSpace($statusNote)) {
                if ([string]::IsNullOrWhiteSpace($note)) { $note = $statusNote }
                else { $note = $statusNote + '；' + $note }
            }

            $rowData = @{
                key    = $rowKey
                field  = $name
                target = $target
                mode   = $rowMode
            }
            # needs-confirm 标记：应用层据此无条件跳过（即便 -IncludeConfirm），CheckAll 强制“需确认”。
            if ($statusLower -eq 'needs-confirm') { $rowData['status'] = 'needs-confirm' }

            $prereq = Get-JsonPropertyValue -Object $attr -Name 'prereq'
            if ($null -ne $prereq) {
                $pf = [string](Get-JsonPropertyValue -Object $prereq -Name 'field')
                $pt = [string](Get-JsonPropertyValue -Object $prereq -Name 'target')
                if (-not [string]::IsNullOrWhiteSpace($pf) -and -not [string]::IsNullOrWhiteSpace($pt)) {
                    $rowData['prereq'] = [pscustomobject]@{ field = $pf; target = $pt }
                }
            }
            $fallback = [string](Get-JsonPropertyValue -Object $attr -Name 'fallback')
            if (-not [string]::IsNullOrWhiteSpace($fallback)) { $rowData['fallback'] = $fallback }
            if (-not [string]::IsNullOrWhiteSpace($note)) { $rowData['note'] = $note }

            [void]$bios.Add([pscustomobject]$rowData)
        }
    }

    # ---- accounts / account_policy：需求清单默认值 ----
    $accounts = New-Object System.Collections.ArrayList
    foreach ($a in @(Get-JsonPropertyValue -Object $requirements -Name 'accounts')) {
        if ($null -eq $a) { continue }
        $u = [string](Get-JsonPropertyValue -Object $a -Name 'username')
        $m = [string](Get-JsonPropertyValue -Object $a -Name 'mode')
        if ([string]::IsNullOrWhiteSpace($u) -or [string]::IsNullOrWhiteSpace($m)) { continue }
        [void]$accounts.Add([pscustomobject]@{ username = $u; mode = $m })
    }
    if ($accounts.Count -eq 0) {
        [void]$accounts.Add([pscustomobject]@{ username = 'admin'; mode = 'reset-if-exists' })
        [void]$accounts.Add([pscustomobject]@{ username = 'taobao'; mode = 'create-or-reset' })
    }

    $pcc = $false
    $policy = Get-JsonPropertyValue -Object $requirements -Name 'account_policy'
    if ($null -ne $policy) {
        $v = Get-JsonPropertyValue -Object $policy -Name 'password_complexity_check'
        if ($null -ne $v) { $pcc = [bool]$v }
    }
    $accountPolicy = [pscustomobject]@{ password_complexity_check = $pcc }

    # ---- bmc_network：profile 管理口 fallbackId / 字面量 idPattern / eth1 ----
    $mgmt = Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $profile -Name 'resources') -Name 'managementInterface'
    $iface = [string](Get-JsonPropertyValue -Object $mgmt -Name 'fallbackId')
    if ([string]::IsNullOrWhiteSpace($iface)) {
        $pattern = [string](Get-JsonPropertyValue -Object $mgmt -Name 'idPattern')
        # 仅接受字面量 Id；含正则元字符的模式无法用作接口名
        if (-not [string]::IsNullOrWhiteSpace($pattern) -and $pattern -notmatch '[\\\^\$\*\+\?\[\]\(\)\{\}\|]') {
            $iface = $pattern
        }
    }
    if ([string]::IsNullOrWhiteSpace($iface)) { $iface = 'eth1' }
    $bmcNetwork = @([pscustomobject]@{
        key           = 'bmc_ip_source'
        interface     = $iface
        addressOrigin = 'DHCP'
    })

    # ---- 品牌属性目录 + 目标表：存在目录时用合并结果全量替换语义行（设计 §8）----
    $catalogPath = Get-BiosCatalogPath -Brand $brandName
    $catalogGroups = $null
    if ($null -ne $catalogPath) {
        $catalog = Read-RfBiosProfileJson -Path $catalogPath -Label ('品牌 BIOS 属性目录（' + $brandName + '）')
        $resolvedTargetPath = $TargetPath
        if ([string]::IsNullOrWhiteSpace($resolvedTargetPath)) {
            $catFileBase = [System.IO.Path]::GetFileName($catalogPath)
            if ($catFileBase -imatch '\.catalog\.json$') { $catFileBase = $catFileBase -ireplace '\.catalog\.json$', '' }
            $defaultTargetPath = Join-Path (Split-Path -Parent $catalogPath) ($catFileBase + '.targets.default.json')
            if (Test-Path -LiteralPath $defaultTargetPath -PathType Leaf) { $resolvedTargetPath = $defaultTargetPath }
        }
        if (-not [string]::IsNullOrWhiteSpace($resolvedTargetPath)) {
            $targets = Read-BiosTargetTable -Path $resolvedTargetPath
            $mergedRows = @(Merge-BiosCatalogWithTargets -Catalog $catalog -Targets $targets)
            $bios = New-Object System.Collections.ArrayList
            $unsupported = New-Object System.Collections.ArrayList
            foreach ($row in $mergedRows) {
                if ([string]$row.status -ieq 'unknown-field') {
                    [void]$unsupported.Add([pscustomobject]@{
                        key    = [string]$row.key
                        label  = [string]$row.label
                        status = 'unknown-field'
                        reason = ('目标表字段不在品牌属性目录内：' + [string]$row.field)
                    })
                } else {
                    [void]$bios.Add($row)
                }
            }
            $catalogGroups = @()
            foreach ($g in @(Get-JsonPropertyValue -Object $catalog -Name 'groups')) {
                if ($null -ne $g) { $catalogGroups += $g }
            }
        }
    }

    $result = [pscustomobject]@{
        Mode           = 'Semantic'
        bios           = @($bios.ToArray())
        accounts       = @($accounts.ToArray())
        account_policy = $accountPolicy
        bmc_network    = $bmcNetwork
        unsupported    = @($unsupported.ToArray())
    }
    if ($null -ne $catalogGroups) {
        $result | Add-Member -NotePropertyName groups -NotePropertyValue $catalogGroups
    }
    return $result
}
