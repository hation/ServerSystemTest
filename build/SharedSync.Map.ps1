# SharedSync.Map.ps1
# shared/ canonical -> 各工具目标路径的物化映射（单一事实来源，纯数据、无副作用）。
# 被 build/Sync-Shared.ps1 与 build/Test-SharedSync.ps1 dot-source；本文件只定义映射变量，不执行拷贝。
# 注意：本文件含中文注释，必须存为 UTF-8 带 BOM（PS 5.1 否则按 GBK 误读）。
#
# 物化映射（与 Task 3 一致）：
#   shared/powershell/H3C-Redfish-Lib.ps1          -> h3c-bios-config/scripts/*、aoto-dev-ops/vendor/*
#   shared/powershell/H3C-Brand-Lib.ps1            -> h3c-bios-config/scripts/*、aoto-dev-ops/vendor/*
#   shared/powershell/brands/*                     -> h3c-bios-config/scripts/brands/、aoto-dev-ops/vendor/brands/
#                                                     aoto-dev-ops/gui/brands/h3c.brand.json（仅该文件）
#   shared/powershell/discovery/Invoke-HdmDiscovery.ps1   -> h3c-bios-config/scripts/discovery/*、aoto-dev-ops/components/HdmDiscovery/*
#   shared/powershell/discovery/HdmDiscovery.contract.md  -> h3c-bios-config/scripts/discovery/*、aoto-dev-ops/components/HdmDiscovery/*
# 不物化（h3c 专属源文件，保持原状）：h3c-bios-config/scripts/bios-profiles/**、bios-targets.json

# canonical 源根（相对仓库根）
$SharedSync_SharedRel = 'shared\powershell'

# 单文件映射：Name = canonical 相对 shared 根的路径；TargetRel = 目标相对仓库根的路径
$SharedSync_SingleFileMap = @(
    @{ Name = 'H3C-Redfish-Lib.ps1';                Label = 'h3c-bios-config/scripts';             TargetRel = 'h3c-bios-config\scripts\H3C-Redfish-Lib.ps1' }
    @{ Name = 'H3C-Redfish-Lib.ps1';                Label = 'aoto-dev-ops/vendor';                 TargetRel = 'aoto-dev-ops\vendor\H3C-Redfish-Lib.ps1' }
    @{ Name = 'H3C-Brand-Lib.ps1';                  Label = 'h3c-bios-config/scripts';             TargetRel = 'h3c-bios-config\scripts\H3C-Brand-Lib.ps1' }
    @{ Name = 'H3C-Brand-Lib.ps1';                  Label = 'aoto-dev-ops/vendor';                 TargetRel = 'aoto-dev-ops\vendor\H3C-Brand-Lib.ps1' }
    @{ Name = 'discovery\Invoke-HdmDiscovery.ps1';  Label = 'h3c-bios-config/scripts/discovery';   TargetRel = 'h3c-bios-config\scripts\discovery\Invoke-HdmDiscovery.ps1' }
    @{ Name = 'discovery\Invoke-HdmDiscovery.ps1';  Label = 'aoto-dev-ops/components/HdmDiscovery'; TargetRel = 'aoto-dev-ops\components\HdmDiscovery\Invoke-HdmDiscovery.ps1' }
    @{ Name = 'discovery\HdmDiscovery.contract.md'; Label = 'h3c-bios-config/scripts/discovery';   TargetRel = 'h3c-bios-config\scripts\discovery\HdmDiscovery.contract.md' }
    @{ Name = 'discovery\HdmDiscovery.contract.md'; Label = 'aoto-dev-ops/components/HdmDiscovery'; TargetRel = 'aoto-dev-ops\components\HdmDiscovery\HdmDiscovery.contract.md' }
)

# 品牌目录映射：canonical <SharedSync_BrandDirRel>/* 展开到整目录目标 / 单文件目标
$SharedSync_BrandDirRel = 'brands'

# 品牌整目录目标：canonical brands/* -> 目标目录（保持原文件名）
$SharedSync_BrandTargetDirs = @(
    @{ Label = 'h3c-bios-config/scripts/brands'; Rel = 'h3c-bios-config\scripts\brands' }
    @{ Label = 'aoto-dev-ops/vendor/brands';     Rel = 'aoto-dev-ops\vendor\brands' }
)

# 品牌单文件目标：canonical brands/<Only> -> 单个目标文件
$SharedSync_BrandSingleTarget = @{ Label = 'aoto-dev-ops/gui/brands'; Rel = 'aoto-dev-ops\gui\brands\h3c.brand.json'; Only = 'h3c.brand.json' }
