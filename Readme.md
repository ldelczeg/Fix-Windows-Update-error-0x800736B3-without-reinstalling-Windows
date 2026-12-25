# Fix Windows Update error 0x800736B3 without reinstalling Windows

> **Warning:** this script edits the Windows component store registry (`HKLM\COMPONENTS`). Use it at your own risk, and only if your logs match [Step 1](#step-1-confirm-it-is-this-problem). It backs up the hive and creates a restore point before it changes anything, and every change can be undone.

**Requirements:** Windows 11 (tested on 11 Pro 26H2; Windows 10 uses the same component store but is untested), administrator rights, and Windows PowerShell 5.1 (`powershell.exe`, not PowerShell 7).

## Quick start

```powershell
# 1. Report only - changes nothing
powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1 -ReportOnly

# 2. Apply - backs up first, then asks you to type STOP and APPLY
powershell -ExecutionPolicy Bypass -File .\Fix-StagedMarks.ps1

# 3. Clean up and repair, restart, then run Windows Update
DISM /Online /Cleanup-Image /StartComponentCleanup
DISM /Online /Cleanup-Image /RestoreHealth
```

The sections below explain how to check that this is your problem, what the script does and how to undo it.

## Summary

If Windows Update keeps failing with **0x800736B3** and DISM /RestoreHealth does not help, the cause may be a half-finished earlier update. Its component records in the registry carry a “pinned” mark but not the matching “staged” mark, so every later update aborts when it tries to clean them up.

The script [`Fix-StagedMarks.ps1`](Fix-StagedMarks.ps1) finds those records, backs up the component store and adds the missing marks. No reinstall is needed. It fixed a Windows 11 Pro 26H2 PC in December 2026 (see [Tested on](#tested-on)).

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

Download [`Fix-StagedMarks.ps1`](Fix-StagedMarks.ps1): open it and click the download button at the top right of the file view. Run it in an elevated **Windows PowerShell** (powershell.exe), not PowerShell 7. Close other programs that install updates first.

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

## Tested on

On a Windows 11 Pro 26H2 PC (build 26300.10075), KB5143579 installed on 25 December 2026 after the fix. KB5135566 had never finished installing (13 December), and every later attempt failed, ending with 0x800736B3.

| Step | Result |
| --- | --- |
| Report | 5,123 component records; 7,393 existing p!/s! pairs, all identical; 1,033 missing s! marks, 1,030 of them from KB5135566 packages (10.0.26100.10248) |
| Apply | 1,033 marks written, 0 failed; re-scan found 0 missing; 55 MB hive backup and restore point created |
| DISM cleanup | KB5135566 removed, which had failed with 0x800736B3 on 18 and 20 December |
| DISM ScanHealth and RestoreHealth | ScanHealth reported 24 corrupt items; RestoreHealth found 661 and repaired all 661 |
| Windows Update | After a shutdown, KB5143579 installed through a two-stage restart; build 26300.10251 |

After the restart, Windows Update still logged error 0x8024200D for KB5143579, although `Get-HotFix` lists it as installed.

## License

MIT, see [LICENSE](LICENSE).

## Credits

Diagnosis, script and guide developed together with Claude (Anthropic).
