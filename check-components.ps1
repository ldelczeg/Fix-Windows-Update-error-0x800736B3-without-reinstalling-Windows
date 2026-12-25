# Read-only check of the component store registry for the IIS HttpErrors deployment.
# Run in an ADMIN PowerShell. Loads the COMPONENTS hive if needed, reads, then unloads it.
$out = Join-Path $PSScriptRoot 'components.txt'
"Run at $(Get-Date)" | Set-Content $out

& reg.exe query HKLM\COMPONENTS *> $null
$weLoaded = $false
if ($LASTEXITCODE -ne 0) {
    & reg.exe load HKLM\COMPONENTS C:\Windows\System32\config\COMPONENTS
    if ($LASTEXITCODE -ne 0) { "Could not load the COMPONENTS hive (are you admin?)" | Tee-Object -FilePath $out -Append; return }
    $weLoaded = $true
}

$root = 'HKLM\COMPONENTS\CanonicalData\Deployments'
$targets = [ordered]@{
    'amd64 10248 (the failing one)' = 'e4834146c82731b6'
    'wow64 10248'                   = 'eed7eb98fc87f3b1'
    'amd64 9974 (installed, healthy reference)' = '37c78b9dcafacab2'
}
foreach ($t in $targets.GetEnumerator()) {
    "`n==================== $($t.Key)  [$($t.Value)] ====================" | Add-Content $out
    $keys = & reg.exe query $root /f $t.Value /k 2>&1 | Where-Object { $_ -like 'HKEY_*' }
    if (-not $keys) { "  NO deployment key found in $root" | Add-Content $out; continue }
    foreach ($k in $keys) { & reg.exe query $k 2>&1 | Add-Content $out }
}

if ($weLoaded) { & reg.exe unload HKLM\COMPONENTS | Out-Null }
"`nDone. Output: $out"
