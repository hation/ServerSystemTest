param([switch]$Integration)

$root = $PSScriptRoot
# -Integration selects integration tests only; default excludes them.
# The filter value has no spaces, so each array element is one token in PS 5.1.
$filter = if ($Integration) { 'Category=Integration' } else { 'Category!=Integration' }

# NOTE: $args is an automatic PowerShell variable, do not overwrite it.
$dotnetArgs = @('test', (Join-Path $root 'AotoDevOpsGui.sln'), '-c', 'Release', '--nologo', '--filter', $filter)

& dotnet @dotnetArgs
exit $LASTEXITCODE
