# Read-only: find deployments that are pinned (p!) by a package but lack the matching staged (s!) mark.
& reg.exe query HKLM\COMPONENTS *> $null
$weLoaded = $false
if ($LASTEXITCODE -ne 0) {
    & reg.exe load HKLM\COMPONENTS C:\Windows\System32\config\COMPONENTS | Out-Null
    if ($LASTEXITCODE -ne 0) { "Could not load COMPONENTS hive"; return }
    $weLoaded = $true
}
"hive loaded by this script: $weLoaded"

$base = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('COMPONENTS\CanonicalData\Deployments')
$names = $base.GetSubKeyNames()
"total deployments: $($names.Count)"
$bad = New-Object System.Collections.Generic.List[object]
foreach ($n in $names) {
    $k = $base.OpenSubKey($n)
    $vals = $k.GetValueNames()
    $k.Close()
    $p = @(); $s = @()
    foreach ($v in $vals) {
        if ($v.StartsWith('p!')) { $p += $v.Substring(2) }
        elseif ($v.StartsWith('s!')) { $s += $v.Substring(2) }
    }
    foreach ($x in $p) {
        if ($s -notcontains $x) {
            $ver = if ($n -match '_(\d+\.\d+\.\d+\.\d+)_[0-9a-f]{16}$') { $Matches[1] } else { '?' }
            $bad.Add([pscustomobject]@{ Version = $ver; Deployment = $n; PinnedBy = $x })
        }
    }
}
$base.Close()

"`n=== pinned-but-not-staged, count per version ==="
$bad | Group-Object Version | Sort-Object Name | Select-Object Name, Count | Format-Table -AutoSize | Out-String -Width 200
"=== 10248 entries (up to 40) ==="
$bad | Where-Object Version -eq '10.0.26100.10248' | Select-Object -First 40 | ForEach-Object { "$($_.Deployment)   pinned by $($_.PinnedBy)" }
$bad | Export-Csv (Join-Path $PSScriptRoot 'missing-marks.csv') -NoTypeInformation

"`n=== wow64 IIS HttpErrors deployment keys present? ==="
$names | Where-Object { $_ -match 'eed7eb98fc87f3b1|421c35efff5b8cad|422ef349ff4dec4c' }

[GC]::Collect(); [GC]::WaitForPendingFinalizers()
if ($weLoaded) { & reg.exe unload HKLM\COMPONENTS | Out-Null; "unload exit code: $LASTEXITCODE" }
