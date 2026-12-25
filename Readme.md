# Fix Windows Update error 0x800736B3 without reinstalling Windows

Dec 25, 2026 · 

Diagnosis, script and guide developed together with Claude (Anthropic).

## Summary

If Windows Update keeps failing with **0x800736B3** and DISM /RestoreHealth does not help, the cause may be a half-finished earlier update. Its component records in the registry carry a “pinned” mark but not the matching “staged” mark, so every later update aborts when it tries to clean them up.

The script at the end of this page finds those records, backs up the component store and adds the missing marks. No reinstall is needed. It fixed a Windows 11 Pro 26H2 PC in December 2026 (see Result on the original PC).

The script edits the COMPONENTS registry hive, so use it at your own risk and only if your logs match Step 1. It backs up the hive and creates a restore point before it changes anything, and every change can be undone.

## Step 1: confirm it is this problem

The fix applies only when all three checks below match. Run the commands in an admin PowerShell.

1. **CBS log: the error happens while unstaging.** CBS.log is rotated often, so search the archived `CbsPersist_*.log` files too. If you only search CBS.log, you may find nothing.

```powershell
Select-String -Path C:\Windows\Logs\CBS\*.log -Pattern 'was not marked by this installer','MarkTlcUnstaged' | Select-Object -Last 6 | ForEach-Object Line
```

A match looks like this (the component name and version will differ):

```
Error  CSI  (F) The TLC [...'microsoft-w..-deployment_31bf3856ad364e35_10.0.26100.10248_e4834146c82731b6'] was not marked by this installer[gle=0x80004005]
Error  CSI  (F) ...csd_pin.cpp(639): Error STATUS_SXS_ASSEMBLY_NOT_FOUND originated in function CCSDirectTransaction::MarkTlcUnstaged
```

2. **Setup event log: an older update cannot be removed.** Look for “Package KBxxxxxxx failed to be changed to the Absent state. Status: 0x800736b3”.

```powershell
Get-WinEvent -LogName Setup -MaxEvents 200 | Where-Object Message -match '800736b3' | Format-List TimeCreated, Message
```

3. **The script’s report finds missing marks.** Run it with `-ReportOnly` (Step 2). It changes nothing. If it reports 0 missing marks, this is not your problem.

If your CBS log only shows errors such as 0x800F0993 or “Repair failed: Missing replacement payload”, the cause is damaged files, not missing records. DISM /RestoreHealth or an in-place repair is the fix for that.

## What is actually wrong

Windows keeps its components in `C:\Windows\WinSxS` and records which update package owns each one in the COMPONENTS registry hive. Under `HKLM\COMPONENTS\CanonicalData\Deployments`, every component record carries marks per package: `p!CBS_<package>` (pinned) and `s!CBS_<package>` (staged).

When an update install is cut off, some of its packages can end up with the `p!` mark but no `s!` mark. Causes include a crash, a forced restart or the update service failing mid-install. CBS still lists these packages as Staged (registry state 0x20). The next update has to unstage them, finds no `s!` mark and aborts the whole install with 0x800736B3 (ERROR\_SXS\_ASSEMBLY\_NOT\_FOUND).

DISM /RestoreHealth and SFC cannot fix this. They replace damaged files with downloaded copies but cannot rebuild missing records. Windows’ own automatic repair tries to remove the stuck update and fails with the same error. Microsoft’s usual answer is an in-place repair, which reinstalls Windows.

On a healthy record, the `s!` value is a byte-for-byte copy of the `p!` value: a length followed by the package name. The script restores each missing `s!` by copying its `p!`. Before it writes anything, it checks that rule against every existing pair on your PC.

## Step 2: run the fix

Save the script from the end of this page as `Fix-StagedMarks.ps1`. Run it in an elevated **Windows PowerShell** (powershell.exe), not PowerShell 7. Close other programs that install updates first.

1. **Report only.** This changes nothing.

```powershell
powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1 -ReportOnly
```

Check three things in the report:

- “Existing p!/s! pairs checked” shows every pair as identical. If not, the script stops by itself.
- “Missing s! marks for Staged packages” is above 0.
- The per-package list names mostly one update version, the one that was cut off (10.0.26100.10248 on the original PC).

2. **Apply.** Backups go to `C:\ComponentStoreFix-backup` unless you add `-BackupRoot D:\ComponentStoreFix-backup`.

```powershell
powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1
```

The script asks you to type:

- `STOP` to stop Windows Update and TrustedInstaller while it edits
- `ENABLE` or `CONTINUE`, only if no restore point could be created
- `APPLY` to write the missing marks, after the hive backup and restore point exist

The re-scan at the end should show 0 missing marks.

3. **Clean up, repair, then update.**

```powershell
DISM /Online /Cleanup-Image /StartComponentCleanup
DISM /Online /Cleanup-Image /ScanHealth
DISM /Online /Cleanup-Image /RestoreHealth
```

The cleanup removes the stuck update that blocked everything. ScanHealth only reports damage; RestoreHealth repairs it. Then shut down or restart, open Settings > Windows Update, check for updates and install. The update finishes during a restart, which may run in two stages.

## Undo and if it still fails

Each run creates a folder `<BackupRoot>\<date-time>\` with the log, the hive backup (`COMPONENTS.hiv`), the planned changes, an undo script and `HOW-TO-UNDO.txt`. There are three ways back:

- **Exact undo:** with Windows Update stopped, run `undo-remove-added-marks.ps1` from that folder in an admin PowerShell. It removes only the marks the script added.
- **Whole hive:** stop Windows Update and TrustedInstaller, then run `reg restore HKLM\COMPONENTS <folder>\COMPONENTS.hiv` while the hive is loaded.
- **System Restore:** use the point named “Before component store fix \<date-time>”.

If Windows Update still fails after the fix, search the newest CBS logs for the new error code. That is a separate problem. The fallback is an in-place repair: Settings > System > Recovery > Fix problems using Windows Update > Reinstall now. It keeps your files and apps.

Right after the restart, Windows Update may still list an error for the update it just installed. Run `winver` or `Get-HotFix`. If the new build or KB number shows up, the update is installed.

## Result on the original PC

On a Windows 11 Pro 26H2 PC (build 26300.10075), KB5143579 installed on 25 December 2026 after the fix. KB5135566 had never finished installing (13 December), and every later attempt failed, ending with 0x800736B3.

| Step | Result |
| --- | --- |
| Report | 5,123 component records; 7,393 existing p!/s! pairs, all identical; 1,033 missing s! marks, 1,030 of them from KB5135566 packages (10.0.26100.10248) |
| Apply | 1,033 marks written, 0 failed; re-scan found 0 missing; 55 MB hive backup and restore point created |
| DISM cleanup | KB5135566 removed, which had failed with 0x800736B3 on 18 and 20 December |
| DISM ScanHealth and RestoreHealth | ScanHealth reported 24 corrupt items; RestoreHealth found 661 and repaired all 661 |
| Windows Update | After a shutdown, KB5143579 installed through a two-stage restart; build 26300.10251 |

After the restart, Windows Update still logged error 0x8024200D for KB5143579, although `Get-HotFix` lists it as installed.

## The script

Save this as `Fix-StagedMarks.ps1` and run it as described in Step 2. It needs Windows PowerShell 5.1 and administrator rights.

```powershell
<#
.SYNOPSIS
  Fixes Windows Update error 0x800736B3 caused by missing "staged" (s!) marks in the component store.

.DESCRIPTION
  An interrupted update can leave packages that CBS lists as Staged (CurrentState 0x20) whose component
  records in HKLM\COMPONENTS\CanonicalData\Deployments carry the "p!CBS_<package>" (pinned) mark but not
  the matching "s!CBS_<package>" (staged) mark. Unstaging them later fails with ERROR_SXS_ASSEMBLY_NOT_FOUND
  (CBS.log: "The TLC [...] was not marked by this installer" / CCSDirectTransaction::MarkTlcUnstaged).

  On a healthy record the s! value is a byte-for-byte copy of the p! value. This script:
    1. Checks it runs elevated in Windows PowerShell 5.1 and that the backup drive has room.
    2. Stops Windows Update / TrustedInstaller (asks first) so nothing writes to the store meanwhile.
    3. Loads the COMPONENTS hive and scans it READ-ONLY:
         - verifies the copy rule against every existing p!/s! pair (must be 100% identical, 100+ pairs)
         - lists p! marks without s! whose package CBS lists as Staged (0x20)
    4. Backs up the whole COMPONENTS hive (reg save).
    5. Creates a System Restore point.
    6. Asks you to type APPLY, then adds only the missing s! marks (copies of the matching p! values).
    7. Re-scans, writes an undo script, unloads the hive and restarts Windows Update.

  Use at your own risk. Run with -ReportOnly first and read the report.

.PARAMETER ReportOnly
  Scan and report only. Changes nothing.

.PARAMETER BackupRoot
  Folder for the log, hive backup and undo script. Default: <system drive>\ComponentStoreFix-backup

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1 -ReportOnly
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1 -BackupRoot D:\ComponentStoreFix-backup
#>
#Requires -RunAsAdministrator
param(
    [switch]$ReportOnly,
    [string]$BackupRoot = "$env:SystemDrive\ComponentStoreFix-backup"
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Run this in Windows PowerShell (powershell.exe), not PowerShell 7.' }

function Say([string]$m, [string]$c = 'Gray') { Write-Host $m -ForegroundColor $c }

# ---------- 1. Preflight ----------
New-Item -ItemType Directory -Force $BackupRoot | Out-Null
$drv = (Resolve-Path $BackupRoot).Drive
if ($drv -and $drv.Free -lt 2GB) { throw "Less than 2 GB free on $($drv.Name):." }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bk = Join-Path $BackupRoot $stamp
New-Item -ItemType Directory -Force $bk | Out-Null
Start-Transcript -Path "$bk\run.log" | Out-Null
Say "Log and backups: $bk" Cyan

$stoppedByUs = @()
$weLoaded = $false

function Get-MarkPackage([byte[]]$data) {
    # p!/s! data = 4-byte length, 4 bytes, then ASCII "<package identity>.<update name>"
    if ($data.Length -lt 9) { return $null }
    $len = [BitConverter]::ToUInt32($data, 0)
    if ($len -eq 0 -or (8 + $len) -gt $data.Length) { return $null }
    $s = [Text.Encoding]::ASCII.GetString($data, 8, [int]$len)
    if ($s -match '^(?<pkg>[^~]+~[^~]*~[^~]*~[^~]*~\d+(?:\.\d+){3})\.(?<upd>.+)$') { return $Matches['pkg'] }
    return $null
}

function Get-PackageStates {
    $h = @{}
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages')
    foreach ($n in $root.GetSubKeyNames()) {
        $k = $root.OpenSubKey($n)
        if ($k) { $h[$n] = [int]$k.GetValue('CurrentState', -1); $k.Close() }
    }
    $root.Close()
    return $h
}

function Invoke-Scan($pkgState) {
    $r = [pscustomobject]@{ Total = 0; Pairs = 0; Diff = New-Object System.Collections.Generic.List[string]
                            Todo = New-Object System.Collections.Generic.List[object]; Skipped = @{} }
    $dep = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('COMPONENTS\CanonicalData\Deployments')
    $names = $dep.GetSubKeyNames()
    $r.Total = $names.Count
    foreach ($n in $names) {
        $k = $dep.OpenSubKey($n)
        if (-not $k) { continue }
        $vn = $k.GetValueNames()
        $set = @{}; foreach ($v in $vn) { $set[$v] = $true }
        foreach ($v in $vn) {
            if (-not $v.StartsWith('p!')) { continue }
            if ($k.GetValueKind($v) -ne [Microsoft.Win32.RegistryValueKind]::Binary) { $r.Skipped['p! not binary'] = 1 + [int]$r.Skipped['p! not binary']; continue }
            $pData = [byte[]]$k.GetValue($v)
            $sName = 's!' + $v.Substring(2)
            if ($set.ContainsKey($sName)) {
                $r.Pairs++
                $sData = $k.GetValue($sName)
                if (-not ($sData -is [byte[]]) -or [Convert]::ToBase64String($pData) -ne [Convert]::ToBase64String([byte[]]$sData)) { $r.Diff.Add("$n | $v") }
                continue
            }
            $pkg = Get-MarkPackage $pData
            if (-not $pkg) { $r.Skipped['package name not readable'] = 1 + [int]$r.Skipped['package name not readable']; continue }
            if (-not $pkgState.ContainsKey($pkg)) { $r.Skipped['package not in CBS'] = 1 + [int]$r.Skipped['package not in CBS']; continue }
            $st = $pkgState[$pkg]
            if ($st -ne 0x20) { $key = 'package state 0x{0:X} (not Staged) - left alone' -f $st; $r.Skipped[$key] = 1 + [int]$r.Skipped[$key]; continue }
            $r.Todo.Add([pscustomobject]@{ Deployment = $n; Name = $sName; Data = $pData; Package = $pkg })
        }
        $k.Close()
    }
    $dep.Close()
    return $r
}

try {
    # ---------- 2. Stop servicing (apply mode only) ----------
    if (-not $ReportOnly) {
        $running = @('wuauserv', 'TrustedInstaller') | Where-Object { (Get-Service $_).Status -eq 'Running' }
        if ($running) {
            Say "Running now: $($running -join ', '). They must be stopped while the component store is edited." Yellow
            Say 'They start again on their own later (this script also restarts Windows Update at the end).' Yellow
            if ((Read-Host 'Type STOP to stop them, anything else to quit') -cne 'STOP') { Say 'Quit - nothing changed.'; return }
            foreach ($s in $running) { Stop-Service $s -Force; $stoppedByUs += $s }
            Start-Sleep -Seconds 3
        }
    }

    # ---------- 3. Load hive + read-only scan ----------
    $probe = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('COMPONENTS')
    if ($probe) { $probe.Close() } else {
        & reg.exe load HKLM\COMPONENTS "$env:windir\System32\config\COMPONENTS" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not load the COMPONENTS hive.' }
        $weLoaded = $true
    }

    $pkgState = Get-PackageStates
    $staged = @($pkgState.GetEnumerator() | Where-Object { $_.Value -eq 0x20 } | ForEach-Object { $_.Key })
    Say "`nCBS packages in Staged state (0x20): $($staged.Count)" Cyan

    Say 'Scanning component store (read-only)...'
    $scan = Invoke-Scan $pkgState
    Say "Deployments scanned:                 $($scan.Total)"
    Say "Existing p!/s! pairs checked:        $($scan.Pairs)  (identical: $($scan.Pairs - $scan.Diff.Count))"
    Say "Missing s! marks for Staged packages: $($scan.Todo.Count)" Cyan
    Say "`nMissing marks per package:"
    $scan.Todo | Group-Object Package | Sort-Object Count -Descending | Select-Object Count, Name | Format-Table -AutoSize | Out-String -Width 250 | Write-Host
    Say 'Other p!-without-s! entries (not touched):'
    $scan.Skipped.GetEnumerator() | Sort-Object Name | ForEach-Object { Say ("  {0,5}  {1}" -f $_.Value, $_.Name) }
    $scan.Todo | Select-Object Deployment, Name, Package, @{n='DataHex'; e={ [BitConverter]::ToString($_.Data) }} |
        Export-Csv "$bk\planned-changes.csv" -NoTypeInformation

    # Safety gates
    if ($scan.Diff.Count -gt 0) {
        Say "`nSTOP: $($scan.Diff.Count) existing p!/s! pairs are NOT identical, so 'copy p! to s!' is not a safe rule here. Examples:" Red
        $scan.Diff | Select-Object -First 10 | ForEach-Object { Say "  $_" Red }
        return
    }
    if ($scan.Pairs -lt 100) { Say "`nSTOP: only $($scan.Pairs) existing pairs to check the rule against - not enough evidence." Red; return }
    if ($scan.Todo.Count -eq 0) { Say "`nNothing to fix - this is not the cause of your error." Green; return }
    if ($ReportOnly) { Say "`nReport only - nothing changed. Planned changes: $bk\planned-changes.csv" Green; return }

    # ---------- 4. Hive backup ----------
    Say "`nBacking up the COMPONENTS hive..." Cyan
    & reg.exe save HKLM\COMPONENTS "$bk\COMPONENTS.hiv" /y | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$bk\COMPONENTS.hiv") -or (Get-Item "$bk\COMPONENTS.hiv").Length -lt 1MB) {
        throw 'Hive backup failed - nothing changed.'
    }
    Say ("Saved {0} ({1:N0} MB)" -f "$bk\COMPONENTS.hiv", ((Get-Item "$bk\COMPONENTS.hiv").Length / 1MB)) Green

    # ---------- 5. Restore point ----------
    $rpDesc = "Before component store fix $stamp"
    $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    function New-RP {
        $old = (Get-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
        try {
            New-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value 0 -PropertyType DWord -Force | Out-Null  # lift the 1-per-24h limit for this one
            Checkpoint-Computer -Description $rpDesc -RestorePointType MODIFY_SETTINGS
        } catch { Say "Restore point error: $($_.Exception.Message)" Yellow }
        finally {
            if ($null -eq $old) { Remove-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
            else { New-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value $old -PropertyType DWord -Force | Out-Null }
        }
        return [bool](Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object Description -eq $rpDesc)
    }
    Say "`nCreating restore point..." Cyan
    $rpOk = New-RP
    if (-not $rpOk) {
        Say 'Restore point was NOT created (System Protection is probably off for C:).' Yellow
        $a = Read-Host 'Type ENABLE to turn on System Protection for C: and retry, CONTINUE to go on with only the hive backup, anything else to quit'
        if ($a -ceq 'ENABLE') {
            try { Enable-ComputerRestore -Drive "$env:SystemDrive\"; $rpOk = New-RP } catch { Say "Could not enable System Protection: $($_.Exception.Message)" Yellow }
            if (-not $rpOk) {
                Say 'Still no restore point. You can enable it in System Properties > System Protection.' Yellow
                if ((Read-Host 'Type CONTINUE to go on with only the hive backup, anything else to quit') -cne 'CONTINUE') { Say 'Quit - nothing changed.'; return }
            }
        }
        elseif ($a -cne 'CONTINUE') { Say 'Quit - nothing changed.'; return }
    }
    if ($rpOk) { Say "Restore point created: $rpDesc" Green }

    # ---------- 6. Apply ----------
    $undo = "$bk\undo-remove-added-marks.ps1"
    $undoLines = New-Object System.Collections.Generic.List[string]
    $undoLines.Add('#Requires -RunAsAdministrator')
    $undoLines.Add('# Removes exactly the s! marks that Fix-StagedMarks.ps1 added. Stop Windows Update first.')
    $undoLines.Add('$p = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(''COMPONENTS''); $loaded = $false')
    $undoLines.Add('if ($p) { $p.Close() } else { & reg.exe load HKLM\COMPONENTS "$env:windir\System32\config\COMPONENTS" | Out-Null; $loaded = $true }')
    foreach ($t in $scan.Todo) { $undoLines.Add(('& reg.exe delete "HKLM\COMPONENTS\CanonicalData\Deployments\{0}" /v "{1}" /f' -f $t.Deployment, $t.Name)) }
    $undoLines.Add('[GC]::Collect(); [GC]::WaitForPendingFinalizers(); if ($loaded) { & reg.exe unload HKLM\COMPONENTS }')
    $undoLines | Set-Content -Path $undo -Encoding ASCII
@"
How to undo
-----------
Option A (exact): in an admin Windows PowerShell, with Windows Update stopped:
    powershell -ExecutionPolicy Bypass -File "$undo"

Option B (whole hive): stop Windows Update + TrustedInstaller, then in an admin prompt:
    reg load HKLM\COMPONENTS C:\Windows\System32\config\COMPONENTS   (skip if already loaded)
    reg restore HKLM\COMPONENTS "$bk\COMPONENTS.hiv"
    reg unload HKLM\COMPONENTS

Option C: System Restore point "$rpDesc" (if it was created).
"@ | Set-Content -Path "$bk\HOW-TO-UNDO.txt" -Encoding ASCII

    Say "`nReady to add $($scan.Todo.Count) missing s! marks (copies of the matching p! values)." Cyan
    Say "Backup: $bk\COMPONENTS.hiv   Undo: $undo"
    if ((Read-Host 'Type APPLY to write them, anything else to quit') -cne 'APPLY') { Say 'Quit - nothing changed.'; return }

    $ok = 0; $fail = New-Object System.Collections.Generic.List[string]
    $dep = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('COMPONENTS\CanonicalData\Deployments', $true)
    foreach ($t in $scan.Todo) {
        try {
            $k = $dep.OpenSubKey($t.Deployment, $true)
            $k.SetValue($t.Name, [byte[]]$t.Data, [Microsoft.Win32.RegistryValueKind]::Binary)
            $k.Close(); $ok++
        } catch { $fail.Add("$($t.Deployment) | $($t.Name): $($_.Exception.Message)") }
    }
    $dep.Close()
    Say "Written: $ok   Failed: $($fail.Count)" $(if ($fail.Count) { 'Yellow' } else { 'Green' })
    $fail | Select-Object -First 20 | ForEach-Object { Say "  $_" Yellow }
    if ($fail.Count) { $fail | Set-Content "$bk\failed-writes.txt" }

    # ---------- 7. Verify ----------
    Say "`nRe-scanning..." Cyan
    $after = Invoke-Scan $pkgState
    Say "Missing s! marks for Staged packages now: $($after.Todo.Count)" $(if ($after.Todo.Count -eq 0) { 'Green' } else { 'Yellow' })
    Say "Existing p!/s! pairs now: $($after.Pairs) (all identical: $($after.Diff.Count -eq 0))"
    Say "`nDone. Next: DISM /Online /Cleanup-Image /StartComponentCleanup, then /RestoreHealth, then retry Windows Update." Green
}
finally {
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    if ($weLoaded) {
        & reg.exe unload HKLM\COMPONENTS | Out-Null
        if ($LASTEXITCODE -ne 0) { Say 'Note: hive could not be unloaded (harmless, it unloads on restart).' Yellow }
    }
    foreach ($s in $stoppedByUs) { if ($s -eq 'wuauserv') { Start-Service wuauserv -ErrorAction SilentlyContinue } }
    Stop-Transcript | Out-Null
}
```
