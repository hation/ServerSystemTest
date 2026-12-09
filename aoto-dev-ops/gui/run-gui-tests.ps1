param([switch]$Integration)

$root = $PSScriptRoot
$filter = if ($Integration) { '' } else { 'Category!=Integration' }

# NOTE: $args is an automatic PowerShell variable, do not overwrite it.
$dotnetArgs = @('test', (Join-Path $root 'AotoDevOpsGui.sln'), '-c', 'Release', '--nologo')
if ($filter) { $dotnetArgs += @('--filter', $filter) }

& dotnet @dotnetArgs
exit $LASTEXITCODE
