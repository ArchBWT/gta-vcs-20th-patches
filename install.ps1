<#
.SYNOPSIS
Zero-dependency Windows installer/patcher for GTA Vice City Stories 20th Anniversary Edition.
Uses the shared patches.json (v2.1.0) manifest and configs/ files. Compatible with PowerShell 5.1+ and 7+.
Supports both x64_fast_fix2 (Dec 16) and Dec 14 Release builds, with automatic bundled upgrade
from Dec 14 Release to x64_fast_fix2.
#>
[CmdletBinding()]
param(
    [string]$GameDir = "",
    [string[]]$Only = @(),
    [string[]]$Skip = @(),
    [switch]$WithDxvk,
    [switch]$NoDxvk,
    [switch]$DryRun,
    [switch]$Verify,
    [switch]$Restore,
    [switch]$List
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ManifestPath = Join-Path $ScriptDir "patches.json"
$DefaultFolderName = "GTA Vice City Stories 20th Anniversary Edition"
$Latin1 = [System.Text.Encoding]::GetEncoding(28591)

if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
    throw "Missing patches.json next to install.ps1: $ManifestPath"
}

$Manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

function Convert-HexToBytes {
    param([string]$Hex)
    if ($Hex.Length % 2 -ne 0) { throw "Invalid hex length: $($Hex.Length)" }
    $len = $Hex.Length / 2
    $bytes = New-Object byte[] $len
    for ($i = 0; $i -lt $len; $i++) {
        $bytes[$i] = [Convert]::ToByte($Hex.Substring($i * 2, 2), 16)
    }
    return ,$bytes
}

function Convert-BytesToHex {
    param([byte[]]$Bytes)
    return ([System.BitConverter]::ToString($Bytes) -replace "-", "").ToLowerInvariant()
}

function Get-BytesSha256 {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Bytes)
        return (Convert-BytesToHex $hash)
    } finally {
        $sha.Dispose()
    }
}

function Get-FileSha256 {
    param([string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $hash = $sha.ComputeHash($fs)
        return (Convert-BytesToHex $hash)
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

function Compare-ByteRange {
    param([byte[]]$Buffer, [int]$Offset, [byte[]]$Expected)
    if ($Offset + $Expected.Length -gt $Buffer.Length) { return $false }
    for ($i = 0; $i -lt $Expected.Length; $i++) {
        if ($Buffer[$Offset + $i] -ne $Expected[$i]) { return $false }
    }
    return $true
}

function Set-ByteRange {
    param([byte[]]$Buffer, [int]$Offset, [byte[]]$Data)
    [System.Array]::Copy($Data, 0, $Buffer, $Offset, $Data.Length)
}

function Find-BytePattern {
    param([byte[]]$Haystack, [byte[]]$Needle)
    $hits = New-Object System.Collections.Generic.List[int]
    if ($Needle.Length -eq 0 -or $Needle.Length -gt $Haystack.Length) { return ,$hits }
    $limit = $Haystack.Length - $Needle.Length
    for ($i = 0; $i -le $limit; $i++) {
        if ($Haystack[$i] -ne $Needle[0]) { continue }
        $ok = $true
        for ($j = 1; $j -lt $Needle.Length; $j++) {
            if ($Haystack[$i + $j] -ne $Needle[$j]) { $ok = $false; break }
        }
        if ($ok) { $hits.Add($i) }
    }
    return ,$hits
}

function Replace-BytePatternOnce {
    param([byte[]]$Haystack, [int]$Offset, [byte[]]$OldBytes, [byte[]]$NewBytes)
    $out = New-Object byte[] ($Haystack.Length - $OldBytes.Length + $NewBytes.Length)
    if ($Offset -gt 0) {
        [System.Array]::Copy($Haystack, 0, $out, 0, $Offset)
    }
    [System.Array]::Copy($NewBytes, 0, $out, $Offset, $NewBytes.Length)
    $tailSrc = $Offset + $OldBytes.Length
    $tailLen = $Haystack.Length - $tailSrc
    if ($tailLen -gt 0) {
        [System.Array]::Copy($Haystack, $tailSrc, $out, $Offset + $NewBytes.Length, $tailLen)
    }
    return ,$out
}

function Resolve-RelPath {
    param([string]$Base, [string]$Rel)
    $cur = $Base
    foreach ($part in ($Rel -split "[/\\]")) {
        if (-not $part) { continue }
        $cur = Join-Path $cur $part
    }
    return $cur
}

function Test-GameDir {
    param([string]$Path)
    if (-not $Path) { return $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $Path "gta_vcs.exe") -PathType Leaf)
}

function Test-GameRunning {
    $procs = Get-Process -Name "gta_vcs" -ErrorAction SilentlyContinue
    return ($null -ne $procs -and @($procs).Count -gt 0)
}

function Find-GameDirs {
    $candidates = New-Object System.Collections.Generic.List[string]
    $seen = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    $tryAdd = {
        param([string]$Path)
        if (Test-GameDir $Path) {
            $full = [System.IO.Path]::GetFullPath($Path)
            if ($seen.Add($full)) {
                $candidates.Add($full)
            }
        }
    }

    & $tryAdd (Get-Location).Path
    & $tryAdd $ScriptDir
    & $tryAdd (Split-Path -Parent $ScriptDir)

    foreach ($drv in @("C:", "D:", "E:", "F:", "G:")) {
        & $tryAdd "$drv\Games\$DefaultFolderName"
        & $tryAdd "$drv\Program Files (x86)\$DefaultFolderName"
        & $tryAdd "$drv\Program Files\$DefaultFolderName"
    }
    & $tryAdd (Join-Path $env:USERPROFILE "Desktop\$DefaultFolderName")
    & $tryAdd (Join-Path $env:USERPROFILE "Games\$DefaultFolderName")

    return ,$candidates
}

function Select-GameDir {
    $found = Find-GameDirs
    if ($found.Count -eq 1) {
        Write-Host "[AUTO] Found game directory: $($found[0])"
        return $found[0]
    }
    if ($found.Count -gt 1) {
        Write-Host "Found multiple possible game directories:"
        for ($i = 0; $i -lt $found.Count; $i++) {
            Write-Host ("  [{0}] {1}" -f ($i + 1), $found[$i])
        }
        $choice = (Read-Host "Select number or paste path to game folder").Trim()
        if ($choice -match "^\d+$") {
            $idx = [int]$choice - 1
            if ($idx -ge 0 -and $idx -lt $found.Count) {
                return $found[$idx]
            }
        }
        $clean = $choice.Trim('"', "'")
        if (Test-GameDir $clean) { return [System.IO.Path]::GetFullPath($clean) }
        throw "gta_vcs.exe not found in: $clean"
    }

    $raw = (Read-Host "Paste full path to '$DefaultFolderName' (or leave empty to browse)").Trim()
    if (-not $raw) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = "Select folder containing gta_vcs.exe"
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $raw = $dlg.SelectedPath
            }
        } catch {
            # Headless fallback
        }
    }
    if (-not $raw) { throw "Aborted: no game directory provided." }
    $cleanPath = $raw.Trim('"', "'")
    if (-not (Test-GameDir $cleanPath)) {
        throw "gta_vcs.exe not found in: $cleanPath"
    }
    return [System.IO.Path]::GetFullPath($cleanPath)
}

function Split-CsvArgs {
    param([string[]]$Values)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($v in $Values) {
        if (-not $v) { continue }
        foreach ($part in ($v -split ",")) {
            $t = $part.Trim().ToLowerInvariant()
            if ($t) { $list.Add($t) }
        }
    }
    return ,$list
}

function Find-ImgEntry {
    param([string]$DirFile, [string]$EntryName)
    $data = [System.IO.File]::ReadAllBytes($DirFile)
    if ($data.Length % 32 -ne 0) {
        throw "Invalid .dir file size: $DirFile ($($data.Length) bytes)"
    }
    $want = $EntryName.ToLowerInvariant()
    for ($off = 0; $off -lt $data.Length; $off += 32) {
        $secOff = [System.BitConverter]::ToUInt32($data, $off)
        $secSz  = [System.BitConverter]::ToUInt32($data, $off + 4)
        $rawName = [System.Text.Encoding]::ASCII.GetString($data, $off + 8, 24)
        $nul = $rawName.IndexOf([char]0)
        if ($nul -ge 0) { $rawName = $rawName.Substring(0, $nul) }
        if ($rawName.ToLowerInvariant() -eq $want) {
            return @{
                Offset = [int64]$secOff * 2048L
                Size   = [int]$secSz * 2048
                Name   = $rawName
            }
        }
    }
    throw "Entry '$EntryName' not found in $DirFile"
}

function Get-DataPatchReplacements {
    param($Dp)
    $list = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Dp.replacements) {
        foreach ($r in $Dp.replacements) {
            $list.Add([PSCustomObject]@{
                Orig    = $Latin1.GetBytes($r.orig)
                Patched = $Latin1.GetBytes($r.patched)
            })
        }
    } else {
        $list.Add([PSCustomObject]@{
            Orig    = $Latin1.GetBytes($Dp.orig)
            Patched = $Latin1.GetBytes($Dp.patched)
        })
    }
    return ,$list
}

function Get-ExeBuilds {
    if ($null -ne $Manifest.exe.builds) {
        return @($Manifest.exe.builds)
    }
    return @(
        [PSCustomObject]@{
            id                  = "default"
            name                = "Default build"
            size                = $null
            clean_sha256        = $Manifest.exe.clean_sha256
            backup_candidates   = @("$($Manifest.exe.filename).bak")
            pe_text_vsize_patch = $Manifest.exe.pe_text_vsize_patch
            patches             = $Manifest.exe.patches
        }
    )
}

function Get-ExePatchState {
    param([byte[]]$Buffer, $Patch)
    $origCount = 0
    $patchedCount = 0
    $total = @($Patch.hunks).Count
    foreach ($h in $Patch.hunks) {
        $orig = Convert-HexToBytes $h.orig
        $patched = Convert-HexToBytes $h.patched
        if (Compare-ByteRange $Buffer ([int]$h.offset) $orig) {
            $origCount++
        } elseif (Compare-ByteRange $Buffer ([int]$h.offset) $patched) {
            $patchedCount++
        }
    }
    if ($patchedCount -eq $total) { return "APPLIED" }
    if ($origCount -eq $total) { return "STOCK" }
    return "MODIFIED/UNKNOWN"
}

function Get-BundledUpgradeBuild {
    foreach ($b in (Get-ExeBuilds)) {
        if ($null -ne $b.bundled_upgrade) { return $b }
    }
    return $null
}

function Read-BundledExeBytes {
    param($Build)
    $up = $Build.bundled_upgrade
    $zipPath = Resolve-RelPath $ScriptDir $up.zip_path
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        throw "Missing bundled build archive: $zipPath"
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $entry = $zip.GetEntry($up.entry_name)
        if ($null -eq $entry) {
            throw "Entry '$($up.entry_name)' not found inside $zipPath"
        }
        $stream = $entry.Open()
        $ms = New-Object System.IO.MemoryStream
        try {
            $stream.CopyTo($ms)
            $raw = $ms.ToArray()
        } finally {
            $ms.Dispose()
            $stream.Dispose()
        }
    } finally {
        $zip.Dispose()
    }
    $got = Get-BytesSha256 $raw
    if ($got -ne $Build.clean_sha256) {
        throw "Bundled $($up.entry_name) SHA-256 mismatch: got $got, expected $($Build.clean_sha256)"
    }
    return ,$raw
}

function Find-CleanBackup {
    param([string]$ExePath, $Build)
    $dir = Split-Path -Parent $ExePath
    foreach ($name in @($Build.backup_candidates)) {
        $cand = Join-Path $dir $name
        if ((Test-Path -LiteralPath $cand -PathType Leaf) -and ((Get-FileSha256 $cand) -eq $Build.clean_sha256)) {
            return $cand
        }
    }
    return $null
}

function Get-NewBackupPath {
    param([string]$ExePath, $Build)
    $dir = Split-Path -Parent $ExePath
    foreach ($name in @($Build.backup_candidates)) {
        $cand = Join-Path $dir $name
        if (-not (Test-Path -LiteralPath $cand -PathType Leaf)) {
            return $cand
        }
    }
    return "$ExePath.$($Build.id).bak"
}

function Detect-ExeBuild {
    param([string]$ExePath, [byte[]]$ExeBytes)
    $builds = Get-ExeBuilds
    $curSha = Get-BytesSha256 $ExeBytes
    $curSize = $ExeBytes.Length

    foreach ($b in $builds) {
        if ($curSha -eq $b.clean_sha256) {
            return @{ Build = $b; Mode = "clean"; BackupPath = (Find-CleanBackup $ExePath $b) }
        }
    }
    foreach ($b in $builds) {
        if (($null -eq $b.size) -or ($curSize -eq [int]$b.size)) {
            $bak = Find-CleanBackup $ExePath $b
            if ($null -ne $bak) {
                return @{ Build = $b; Mode = "backup"; BackupPath = $bak }
            }
        }
    }
    foreach ($b in $builds) {
        if (($null -eq $b.size) -or ($curSize -eq [int]$b.size)) {
            $anyApplied = $false
            $allStock = $true
            foreach ($p in $b.patches) {
                $st = Get-ExePatchState $ExeBytes $p
                if ($st -eq "APPLIED") { $anyApplied = $true }
                if ($st -ne "STOCK") { $allStock = $false }
            }
            if ($anyApplied -or $allStock) {
                return @{ Build = $b; Mode = "in_place"; BackupPath = $null }
            }
        }
    }
    foreach ($b in $builds) {
        if (($null -ne $b.size) -and ($curSize -eq [int]$b.size)) {
            return @{ Build = $b; Mode = "unknown"; BackupPath = $null }
        }
    }
    return @{ Build = $null; Mode = "unknown"; BackupPath = $null }
}

function Get-AllPatchIds {
    $ids = New-Object System.Collections.Generic.List[string]
    $seen = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    $push = {
        param([string]$Id)
        if ($seen.Add($Id)) { $ids.Add($Id) }
    }
    $upBuild = Get-BundledUpgradeBuild
    if ($null -ne $upBuild) { & $push $upBuild.bundled_upgrade.id }
    foreach ($b in (Get-ExeBuilds)) {
        foreach ($p in $b.patches) { & $push $p.id }
    }
    if ($null -ne $Manifest.img_patches) {
        foreach ($p in $Manifest.img_patches) { & $push $p.id }
    }
    if ($null -ne $Manifest.data_patches) {
        foreach ($p in $Manifest.data_patches) { & $push $p.id }
    }
    if ($null -ne $Manifest.configs) {
        foreach ($c in $Manifest.configs) { & $push $c.id }
    }
    return ,$ids
}

if ($List) {
    Write-Host ("Patches for {0} (v{1}):`n" -f $Manifest.game, $Manifest.version)
    $builds = Get-ExeBuilds
    Write-Host "Supported executable builds:"
    foreach ($b in $builds) {
        Write-Host ("  - {0,-16} {1} (clean sha256={2}...)" -f $b.id, $b.name, $b.clean_sha256.Substring(0, 12))
    }

    $upBuild = Get-BundledUpgradeBuild
    if ($null -ne $upBuild) {
        $up = $upBuild.bundled_upgrade
        Write-Host "`n[Build upgrade -> gta_vcs.exe]"
        Write-Host ("  {0,-20} {1} [default: on; skip with -Skip {0}]" -f $up.id, $up.name)
        Write-Host ("  {0,-20} {1}" -f "", $up.description)
    }

    Write-Host "`n[Executable patches -> gta_vcs.exe]"
    $seenMap = @{}
    $order = New-Object System.Collections.Generic.List[string]
    foreach ($b in $builds) {
        foreach ($p in $b.patches) {
            if (-not $seenMap.ContainsKey($p.id)) {
                $seenMap[$p.id] = @{ Patch = $p; Builds = (New-Object System.Collections.Generic.List[string]) }
                $order.Add($p.id)
            }
            $seenMap[$p.id].Builds.Add($b.id)
        }
    }
    foreach ($pidKey in $order) {
        $info = $seenMap[$pidKey]
        $tag = if ($info.Builds.Count -eq $builds.Count) { "" } else { " [" + ($info.Builds -join ", ") + " only]" }
        Write-Host ("  {0,-20} {1}{2}" -f $pidKey, $info.Patch.name, $tag)
        Write-Host ("  {0,-20} {1}" -f "", $info.Patch.description)
    }

    Write-Host "`n[Archive patches -> Models/gta3.img]"
    foreach ($p in $Manifest.img_patches) {
        Write-Host ("  {0,-20} {1}" -f $p.id, $p.name)
        Write-Host ("  {0,-20} {1}" -f "", $p.description)
    }

    if ($null -ne $Manifest.data_patches) {
        Write-Host "`n[Data file patches -> Data/*]"
        foreach ($p in $Manifest.data_patches) {
            Write-Host ("  {0,-20} {1} ({2})" -f $p.id, $p.name, $p.path)
            Write-Host ("  {0,-20} {1}" -f "", $p.description)
        }
    }

    Write-Host "`n[Config files]"
    foreach ($c in $Manifest.configs) {
        $dw = if ($c.default_windows) { "on" } else { "off (use -WithDxvk)" }
        Write-Host ("  {0,-20} {1} [default on Windows: {2}]" -f $c.id, $c.name, $dw)
        Write-Host ("  {0,-20} {1}" -f "", $c.description)
    }
    exit 0
}

if ($GameDir) {
    $CleanArg = $GameDir.Trim('"', "'")
    if (-not (Test-GameDir $CleanArg)) {
        throw "gta_vcs.exe not found in: $CleanArg"
    }
    $TargetDir = [System.IO.Path]::GetFullPath($CleanArg)
} else {
    $TargetDir = Select-GameDir
}

if ($Verify) {
    Write-Host "Verifying game directory: $TargetDir`n"
    $exePath = Join-Path $TargetDir $Manifest.exe.filename
    $exeBytes = [System.IO.File]::ReadAllBytes($exePath)
    $exeSha = Get-BytesSha256 $exeBytes
    $det = Detect-ExeBuild $exePath $exeBytes
    Write-Host "gta_vcs.exe      sha256=$exeSha (size=$($exeBytes.Length))"
    if ($null -eq $det.Build) {
        Write-Host "Detected build:  UNKNOWN"
    } else {
        Write-Host ("Detected build:  {0} ({1}, mode={2})" -f $det.Build.id, $det.Build.name, $det.Mode)
        if ($null -ne $det.BackupPath) {
            $bsha = Get-FileSha256 $det.BackupPath
            $bname = Split-Path -Leaf $det.BackupPath
            Write-Host ("Clean backup:    {0} (sha256={1}... CLEAN MATCH)" -f $bname, $bsha.Substring(0, 12))
        } else {
            Write-Host "Clean backup:    (not present for this build)"
        }
        $vp = $det.Build.pe_text_vsize_patch
        if ($null -ne $vp) {
            $vcur = New-Object byte[] 4
            [System.Array]::Copy($exeBytes, [int]$vp.offset, $vcur, 0, 4)
            Write-Host ("  PE .text VirtualSize bytes @ 0x{0:x}: {1} (patched={2})" -f [int]$vp.offset, (Convert-BytesToHex $vcur), $vp.patched)
        }
        foreach ($p in $det.Build.patches) {
            $st = Get-ExePatchState $exeBytes $p
            Write-Host ("  [{0,-16}] {1,-20} - {2}" -f $st, $p.id, $p.name)
        }
    }

    Write-Host ""
    foreach ($ip in $Manifest.img_patches) {
        $dirP = Resolve-RelPath $TargetDir $ip.dir_path
        $imgP = Resolve-RelPath $TargetDir $ip.img_path
        if (-not ((Test-Path -LiteralPath $dirP) -and (Test-Path -LiteralPath $imgP))) {
            Write-Host ("  [{0,-16}] {1,-20} - Missing archive files" -f "MISSING", $ip.id)
            continue
        }
        $entry = Find-ImgEntry $dirP $ip.entry_name
        $chunk = New-Object byte[] $entry.Size
        $fs = [System.IO.File]::OpenRead($imgP)
        try {
            $null = $fs.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
            $null = $fs.Read($chunk, 0, $entry.Size)
        } finally {
            $fs.Dispose()
        }
        $csha = Get-BytesSha256 $chunk
        $prevShas = @()
        if ($null -ne $ip.previous_patched_sha256s) { $prevShas = @($ip.previous_patched_sha256s) }
        $st = if ($csha -eq $ip.patched_sha256) {
            "APPLIED"
        } elseif ($prevShas -contains $csha) {
            "OUTDATED (v1)"
        } elseif ($csha -eq $ip.clean_sha256) {
            "STOCK"
        } else {
            "MODIFIED/UNKNOWN"
        }
        Write-Host ("  [{0,-16}] {1,-20} ({2} @ 0x{3:x}, sha256={4}...)" -f $st, $ip.id, $entry.Name, $entry.Offset, $csha.Substring(0, 12))
        $imgBak = "$imgP.bak"
        Write-Host ("  gta3.img.bak     {0}" -f $(if (Test-Path -LiteralPath $imgBak) { "present" } else { "not present" }))
    }

    if ($null -ne $Manifest.data_patches) {
        Write-Host ""
        foreach ($dp in $Manifest.data_patches) {
            $dpPath = Resolve-RelPath $TargetDir $dp.path
            if (-not (Test-Path -LiteralPath $dpPath -PathType Leaf)) {
                Write-Host ("  [{0,-16}] {1,-20} ({2})" -f "MISSING", $dp.id, $dp.path)
                continue
            }
            $raw = [System.IO.File]::ReadAllBytes($dpPath)
            $dsha = Get-BytesSha256 $raw
            $reps = Get-DataPatchReplacements $dp
            $allPatched = $true
            $allOrig = $true
            foreach ($r in $reps) {
                $hasOrig = (Find-BytePattern $raw $r.Orig).Count -gt 0
                $hasPatched = (Find-BytePattern $raw $r.Patched).Count -gt 0
                if (-not ($hasPatched -and -not $hasOrig)) { $allPatched = $false }
                if (-not ($hasOrig -and -not $hasPatched)) { $allOrig = $false }
            }
            $st = if ($dsha -eq $dp.patched_sha256) {
                "APPLIED"
            } elseif ($dsha -eq $dp.clean_sha256) {
                "STOCK"
            } elseif ($allPatched) {
                "APPLIED (custom)"
            } elseif ($allOrig) {
                "STOCK (custom)"
            } else {
                "MODIFIED/UNKNOWN"
            }
            $dpLeaf = Split-Path -Leaf $dpPath
            Write-Host ("  [{0,-16}] {1,-20} ({2}, sha256={3}...)" -f $st, $dp.id, $dp.path, $dsha.Substring(0, 12))
            Write-Host ("  {0,-16} {1}" -f "$dpLeaf.bak", $(if (Test-Path -LiteralPath "$dpPath.bak") { "present" } else { "not present" }))
        }
    }

    Write-Host ""
    foreach ($cfg in $Manifest.configs) {
        $src = Resolve-RelPath $ScriptDir $cfg.source
        $dst = Resolve-RelPath $TargetDir $cfg.target
        if (-not (Test-Path -LiteralPath $dst -PathType Leaf)) {
            Write-Host ("  [{0,-16}] {1}" -f "NOT INSTALLED", $cfg.target)
        } else {
            $same = (Get-FileSha256 $src) -eq (Get-FileSha256 $dst)
            $st = if ($same) { "INSTALLED" } else { "CUSTOM EXISTS" }
            Write-Host ("  [{0,-16}] {1}" -f $st, $cfg.target)
        }
    }
    exit 0
}

if (-not $DryRun -and (Test-GameRunning)) {
    throw "gta_vcs.exe is currently running. Please close the game before continuing."
}

if ($Restore) {
    $suffix = if ($DryRun) { " [DRY RUN]" } else { "" }
    Write-Host "Restoring clean files in: $TargetDir$suffix"
    $exePath = Join-Path $TargetDir $Manifest.exe.filename
    $exeBytes = [System.IO.File]::ReadAllBytes($exePath)
    $det = Detect-ExeBuild $exePath $exeBytes
    $exeBak = $det.BackupPath
    if ($null -eq $exeBak) {
        $fb = "$exePath.bak"
        if ((Test-Path -LiteralPath $fb -PathType Leaf) -and ((Get-Item -LiteralPath $fb).Length -eq $exeBytes.Length)) {
            $exeBak = $fb
        }
    }
    if ($null -ne $exeBak -and (Test-Path -LiteralPath $exeBak -PathType Leaf)) {
        $bakSha = Get-FileSha256 $exeBak
        $bakLeaf = Split-Path -Leaf $exeBak
        if ((Get-BytesSha256 $exeBytes) -eq $bakSha) {
            Write-Host "  [OK] gta_vcs.exe already matches $bakLeaf"
        } elseif ($DryRun) {
            Write-Host "  [DRY-RUN] Would restore gta_vcs.exe from $bakLeaf"
        } else {
            [System.IO.File]::Copy($exeBak, $exePath, $true)
            Write-Host "  [RESTORED] gta_vcs.exe from $bakLeaf"
        }
        $dec14Bak = Join-Path $TargetDir "gta_vcs.exe.bak"
        if ((Test-Path -LiteralPath $dec14Bak -PathType Leaf) -and ([System.IO.Path]::GetFullPath($dec14Bak) -ne [System.IO.Path]::GetFullPath($exeBak))) {
            Write-Host "  [INFO] Original backup is also preserved at gta_vcs.exe.bak"
        }
    } else {
        Write-Host "  [SKIP] No size-matching clean backup found for gta_vcs.exe"
    }

    foreach ($ip in $Manifest.img_patches) {
        $dirP = Resolve-RelPath $TargetDir $ip.dir_path
        $imgP = Resolve-RelPath $TargetDir $ip.img_path
        if (-not ((Test-Path -LiteralPath $dirP) -and (Test-Path -LiteralPath $imgP))) { continue }
        $imgBak = "$imgP.bak"
        $entry = Find-ImgEntry $dirP $ip.entry_name
        if (Test-Path -LiteralPath $imgBak -PathType Leaf) {
            $curChunk = New-Object byte[] $entry.Size
            $bakChunk = New-Object byte[] $entry.Size
            $fs1 = [System.IO.File]::OpenRead($imgP)
            try { $null = $fs1.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin); $null = $fs1.Read($curChunk, 0, $entry.Size) } finally { $fs1.Dispose() }
            $fs2 = [System.IO.File]::OpenRead($imgBak)
            try { $null = $fs2.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin); $null = $fs2.Read($bakChunk, 0, $entry.Size) } finally { $fs2.Dispose() }
            if ((Get-BytesSha256 $curChunk) -eq (Get-BytesSha256 $bakChunk)) {
                Write-Host "  [OK] $($entry.Name) already matches gta3.img.bak"
            } elseif ($DryRun) {
                Write-Host "  [DRY-RUN] Would restore gta3.img from gta3.img.bak"
            } else {
                [System.IO.File]::Copy($imgBak, $imgP, $true)
                Write-Host "  [RESTORED] gta3.img from gta3.img.bak"
            }
        } else {
            $chunk = New-Object byte[] $entry.Size
            $fs = [System.IO.File]::OpenRead($imgP)
            try { $null = $fs.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin); $null = $fs.Read($chunk, 0, $entry.Size) } finally { $fs.Dispose() }
            if ((Get-BytesSha256 $chunk) -eq $ip.patched_sha256) {
                foreach ($h in $ip.hunks) {
                    $orig = Convert-HexToBytes $h.orig
                    $patched = Convert-HexToBytes $h.patched
                    if (-not (Compare-ByteRange $chunk ([int]$h.offset) $patched)) {
                        throw "Mismatch reverting hunk 0x{0:x} in $($entry.Name)" -f [int]$h.offset
                    }
                    Set-ByteRange $chunk ([int]$h.offset) $orig
                }
                if ((Get-BytesSha256 $chunk) -ne $ip.clean_sha256) {
                    throw "Clean SHA-256 verification failed after reverting $($entry.Name)"
                }
                if ($DryRun) {
                    Write-Host "  [DRY-RUN] Would revert $($entry.Name) inside gta3.img"
                } else {
                    $fw = [System.IO.File]::Open($imgP, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
                    try {
                        $null = $fw.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
                        $fw.Write($chunk, 0, $chunk.Length)
                        $fw.Flush($true)
                    } finally {
                        $fw.Dispose()
                    }
                    Write-Host "  [REVERTED] $($entry.Name) inside gta3.img to clean SHA-256"
                }
            } else {
                Write-Host "  [SKIP] gta3.img.bak not found and $($entry.Name) is already clean or custom"
            }
        }
    }

    if ($null -ne $Manifest.data_patches) {
        foreach ($dp in $Manifest.data_patches) {
            $dpPath = Resolve-RelPath $TargetDir $dp.path
            if (-not (Test-Path -LiteralPath $dpPath -PathType Leaf)) { continue }
            $dpBak = "$dpPath.bak"
            $dpLeaf = Split-Path -Leaf $dpPath
            if (Test-Path -LiteralPath $dpBak -PathType Leaf) {
                if ((Get-FileSha256 $dpPath) -eq (Get-FileSha256 $dpBak)) {
                    Write-Host "  [OK] $($dp.path) already matches $dpLeaf.bak"
                } elseif ($DryRun) {
                    Write-Host "  [DRY-RUN] Would restore $($dp.path) from $dpLeaf.bak"
                } else {
                    [System.IO.File]::Copy($dpBak, $dpPath, $true)
                    Write-Host "  [RESTORED] $($dp.path) from $dpLeaf.bak"
                }
            } else {
                $raw = [System.IO.File]::ReadAllBytes($dpPath)
                $reps = Get-DataPatchReplacements $dp
                $canRevert = $true
                foreach ($r in $reps) {
                    if ((Find-BytePattern $raw $r.Patched).Count -ne 1) {
                        $canRevert = $false
                        break
                    }
                }
                if ($canRevert) {
                    $rev = $raw
                    foreach ($r in $reps) {
                        $hits = Find-BytePattern $rev $r.Patched
                        $rev = Replace-BytePatternOnce $rev $hits[0] $r.Patched $r.Orig
                    }
                    if ($DryRun) {
                        Write-Host "  [DRY-RUN] Would revert $($dp.path) ($($dp.id))"
                    } else {
                        $tmp = "$dpPath.tmp"
                        [System.IO.File]::WriteAllBytes($tmp, $rev)
                        [System.IO.File]::Copy($tmp, $dpPath, $true)
                        Remove-Item -LiteralPath $tmp -Force
                        Write-Host "  [REVERTED] $($dp.path) ($($dp.id))"
                    }
                } else {
                    Write-Host "  [SKIP] $dpLeaf.bak not found and patch $($dp.id) is already clean or custom"
                }
            }
        }
    }

    foreach ($cfg in $Manifest.configs) {
        $src = Resolve-RelPath $ScriptDir $cfg.source
        $dst = Resolve-RelPath $TargetDir $cfg.target
        if (-not (Test-Path -LiteralPath $dst -PathType Leaf)) { continue }
        $bak = "$dst.bak"
        if (Test-Path -LiteralPath $bak -PathType Leaf) {
            if ($DryRun) {
                Write-Host "  [DRY-RUN] Would restore $($cfg.target) from $($cfg.target).bak"
            } else {
                Move-Item -LiteralPath $bak -Destination $dst -Force
                Write-Host "  [RESTORED] $($cfg.target) from $($cfg.target).bak"
            }
        } elseif ((Get-FileSha256 $dst) -eq (Get-FileSha256 $src)) {
            if ($DryRun) {
                Write-Host "  [DRY-RUN] Would remove $($cfg.target)"
            } else {
                Remove-Item -LiteralPath $dst -Force
                Write-Host "  [REMOVED] $($cfg.target)"
            }
        }
    }
    exit 0
}

if ($WithDxvk -and $NoDxvk) {
    throw "Cannot pass both -WithDxvk and -NoDxvk."
}

$AllIds = Get-AllPatchIds
$OnlyList = Split-CsvArgs $Only
$SkipList = Split-CsvArgs $Skip
foreach ($id in ($OnlyList + $SkipList)) {
    if ($AllIds -notcontains $id) {
        throw "Unknown patch ID: $id. Run with -List to see valid IDs."
    }
}

$Selected = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
if ($OnlyList.Count -gt 0) {
    foreach ($id in $OnlyList) { $null = $Selected.Add($id) }
} else {
    $upBuildDefault = Get-BundledUpgradeBuild
    if ($null -ne $upBuildDefault) { $null = $Selected.Add($upBuildDefault.bundled_upgrade.id) }
    foreach ($b in (Get-ExeBuilds)) {
        foreach ($p in $b.patches) { $null = $Selected.Add($p.id) }
    }
    foreach ($p in $Manifest.img_patches) { $null = $Selected.Add($p.id) }
    if ($null -ne $Manifest.data_patches) {
        foreach ($p in $Manifest.data_patches) { $null = $Selected.Add($p.id) }
    }
    foreach ($c in $Manifest.configs) {
        if ($c.default_windows) { $null = $Selected.Add($c.id) }
    }
}
if ($WithDxvk) { $null = $Selected.Add("dxvk") }
if ($NoDxvk) { $null = $Selected.Remove("dxvk") }
foreach ($id in $SkipList) { $null = $Selected.Remove($id) }

$ShownIds = @($AllIds | Where-Object { $Selected.Contains($_) }) -join ", "
$DryTag = if ($DryRun) { " [DRY RUN]" } else { "" }
Write-Host "Target game directory: $TargetDir$DryTag"
Write-Host "Selected patches: $ShownIds`n"

# 1. Executable patches
$exePath = Join-Path $TargetDir $Manifest.exe.filename
$curBytes = [System.IO.File]::ReadAllBytes($exePath)
$curSha = Get-BytesSha256 $curBytes
$det = Detect-ExeBuild $exePath $curBytes
if ($null -eq $det.Build) {
    $supp = @((Get-ExeBuilds) | ForEach-Object { "{0} ({1}...)" -f $_.id, $_.clean_sha256.Substring(0, 12) }) -join ", "
    throw "Unrecognized gta_vcs.exe (sha256=$curSha, size=$($curBytes.Length)). Supported clean builds: $supp"
}
$Build = $det.Build
Write-Host ("[EXE] Detected build: {0} ({1})" -f $Build.id, $Build.name)

$upgraded = $false
$baseBytes = $null
$upBuild = Get-BundledUpgradeBuild
if (($null -ne $upBuild) -and $Selected.Contains($upBuild.bundled_upgrade.id)) {
    $upId = $upBuild.bundled_upgrade.id
    if ($Build.id -ne $upBuild.id) {
        if (($det.Mode -eq "clean") -and ($null -eq $det.BackupPath)) {
            $origBak = Get-NewBackupPath $exePath $Build
            $origLeaf = Split-Path -Leaf $origBak
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would back up original $($Build.id) -> $origLeaf"
            } else {
                [System.IO.File]::Copy($exePath, $origBak, $false)
                Write-Host ("[BACKUP] Saved original {0} -> {1} (sha256={2}...)" -f $Build.id, $origLeaf, $curSha.Substring(0, 12))
            }
        }
        $upBytes = Read-BundledExeBytes $upBuild
        if ($null -eq (Find-CleanBackup $exePath $upBuild)) {
            $upBak = Get-NewBackupPath $exePath $upBuild
            $upLeaf = Split-Path -Leaf $upBak
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would save clean $($upBuild.id) backup -> $upLeaf"
            } else {
                $tmpBak = "$upBak.tmp"
                [System.IO.File]::WriteAllBytes($tmpBak, $upBytes)
                [System.IO.File]::Copy($tmpBak, $upBak, $true)
                Remove-Item -LiteralPath $tmpBak -Force
                Write-Host ("[BACKUP] Saved clean {0} -> {1} (sha256={2}...)" -f $upBuild.id, $upLeaf, $upBuild.clean_sha256.Substring(0, 12))
            }
        }
        Write-Host ("  [UPGRADE] {0,-20} -> Upgrading gta_vcs.exe to {1}" -f $upId, $upBuild.name)
        $Build = $upBuild
        $baseBytes = $upBytes
        $upgraded = $true
    } else {
        Write-Host ("  [UPGRADE] {0,-20} -> already on {1}" -f $upId, $Build.id)
    }
}

$AllExeIds = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($b in (Get-ExeBuilds)) {
    foreach ($p in $b.patches) { $null = $AllExeIds.Add($p.id) }
}
$BuildPatchIds = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($p in $Build.patches) { $null = $BuildPatchIds.Add($p.id) }

foreach ($sid in $AllExeIds) {
    if ($Selected.Contains($sid) -and -not $BuildPatchIds.Contains($sid)) {
        Write-Host ("  [INFO ] {0,-20} -> skipped (not supported on {1} build)" -f $sid, $Build.id)
    }
}

$ChosenExe = @($Build.patches | Where-Object { $Selected.Contains($_.id) })
if (($ChosenExe.Count -gt 0) -or $upgraded) {
    $cleanSha = $Build.clean_sha256
    $vp = $Build.pe_text_vsize_patch
    $needsCave = ($null -ne $vp) -and (@($ChosenExe | Where-Object { $_.uses_cave }).Count -gt 0)

    if ($upgraded -and ($null -ne $baseBytes)) {
        # baseBytes already loaded from bundled upgrade archive
    } elseif ($det.Mode -eq "clean") {
        $baseBytes = $curBytes
        if ($null -eq $det.BackupPath) {
            $newBak = Get-NewBackupPath $exePath $Build
            $newLeaf = Split-Path -Leaf $newBak
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would create backup $newLeaf"
            } else {
                [System.IO.File]::Copy($exePath, $newBak, $false)
                Write-Host ("[BACKUP] Created {0} (sha256={1}...)" -f $newLeaf, $cleanSha.Substring(0, 12))
            }
        }
    } elseif ($det.Mode -eq "backup" -and $null -ne $det.BackupPath) {
        $baseBytes = [System.IO.File]::ReadAllBytes($det.BackupPath)
        $bakLeaf = Split-Path -Leaf $det.BackupPath
        Write-Host ("[EXE] Using clean base from {0} (sha256={1}...)" -f $bakLeaf, $cleanSha.Substring(0, 12))
    } else {
        $allApplied = $true
        foreach ($p in $ChosenExe) {
            if ((Get-ExePatchState $curBytes $p) -ne "APPLIED") { $allApplied = $false; break }
        }
        $vpOk = (-not $needsCave) -or (Compare-ByteRange $curBytes ([int]$vp.offset) (Convert-HexToBytes $vp.patched))
        if ($allApplied -and $vpOk) {
            Write-Host "[EXE] All selected gta_vcs.exe patches are already applied."
        } else {
            $bnames = @($Build.backup_candidates) -join ", "
            throw "gta_vcs.exe SHA-256 ($curSha) does not match clean $($Build.id) ($cleanSha) and no matching clean backup ($bnames) was found."
        }
    }

    if ($null -ne $baseBytes) {
        $out = New-Object byte[] $baseBytes.Length
        [System.Array]::Copy($baseBytes, $out, $baseBytes.Length)

        if ($needsCave) {
            $origVp = Convert-HexToBytes $vp.orig
            $newVp = Convert-HexToBytes $vp.patched
            if (-not (Compare-ByteRange $out ([int]$vp.offset) $origVp)) {
                throw "PE .text VirtualSize mismatch at 0x{0:x}" -f [int]$vp.offset
            }
            Set-ByteRange $out ([int]$vp.offset) $newVp
        }

        foreach ($p in $ChosenExe) {
            foreach ($h in $p.hunks) {
                $orig = Convert-HexToBytes $h.orig
                $patched = Convert-HexToBytes $h.patched
                if (($orig.Length -ne $patched.Length) -or (-not (Compare-ByteRange $out ([int]$h.offset) $orig))) {
                    throw "Original bytes mismatch in $($p.id) at 0x{0:x}" -f [int]$h.offset
                }
                Set-ByteRange $out ([int]$h.offset) $patched
            }
            Write-Host ("  [PATCH] {0,-20} -> OK ({1})" -f $p.id, $p.name)
        }

        $outSha = Get-BytesSha256 $out
        if ($outSha -eq $curSha) {
            Write-Host "[EXE] gta_vcs.exe already up to date."
        } elseif ($DryRun) {
            Write-Host ("[DRY-RUN] Would write patched gta_vcs.exe (sha256={0}...)" -f $outSha.Substring(0, 12))
        } else {
            $tmp = "$exePath.tmp"
            [System.IO.File]::WriteAllBytes($tmp, $out)
            [System.IO.File]::Copy($tmp, $exePath, $true)
            Remove-Item -LiteralPath $tmp -Force
            Write-Host "[EXE] Wrote gta_vcs.exe (sha256=$outSha)"
        }
    }
} else {
    Write-Host "[EXE] No applicable executable patches selected; skipping gta_vcs.exe."
}

# 2. IMG patches
foreach ($ip in $Manifest.img_patches) {
    if (-not $Selected.Contains($ip.id)) { continue }
    $dirP = Resolve-RelPath $TargetDir $ip.dir_path
    $imgP = Resolve-RelPath $TargetDir $ip.img_path
    if (-not ((Test-Path -LiteralPath $dirP -PathType Leaf) -and (Test-Path -LiteralPath $imgP -PathType Leaf))) {
        throw "Missing $($ip.dir_path) or $($ip.img_path) in $TargetDir"
    }
    $entry = Find-ImgEntry $dirP $ip.entry_name
    $chunk = New-Object byte[] $entry.Size
    $fr = [System.IO.File]::OpenRead($imgP)
    try {
        $null = $fr.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
        $null = $fr.Read($chunk, 0, $entry.Size)
    } finally {
        $fr.Dispose()
    }
    $curSha = Get-BytesSha256 $chunk
    if ($curSha -eq $ip.patched_sha256) {
        Write-Host ("  [PATCH] {0,-20} -> already applied ({1})" -f $ip.id, $entry.Name)
        continue
    }

    $prevShas = @()
    if ($null -ne $ip.previous_patched_sha256s) { $prevShas = @($ip.previous_patched_sha256s) }
    $imgBak = "$imgP.bak"
    $actionTag = "OK"

    if ($curSha -eq $ip.clean_sha256) {
        if (-not (Test-Path -LiteralPath $imgBak -PathType Leaf)) {
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would create backup gta3.img.bak"
            } else {
                Write-Host "[BACKUP] Copying gta3.img -> gta3.img.bak (247 MB)..."
                [System.IO.File]::Copy($imgP, $imgBak, $false)
            }
        }
        foreach ($h in $ip.hunks) {
            $orig = Convert-HexToBytes $h.orig
            $patched = Convert-HexToBytes $h.patched
            if (($orig.Length -ne $patched.Length) -or (-not (Compare-ByteRange $chunk ([int]$h.offset) $orig))) {
                throw "Original bytes mismatch in $($ip.id) at 0x{0:x}" -f [int]$h.offset
            }
            Set-ByteRange $chunk ([int]$h.offset) $patched
        }
    } elseif ($prevShas -contains $curSha) {
        if (Test-Path -LiteralPath $imgBak -PathType Leaf) {
            $bakChunk = New-Object byte[] $entry.Size
            $fb = [System.IO.File]::OpenRead($imgBak)
            try {
                $null = $fb.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
                $null = $fb.Read($bakChunk, 0, $entry.Size)
            } finally {
                $fb.Dispose()
            }
            if ((Get-BytesSha256 $bakChunk) -eq $ip.clean_sha256) {
                $chunk = $bakChunk
            }
        }
        foreach ($h in $ip.hunks) {
            $patched = Convert-HexToBytes $h.patched
            Set-ByteRange $chunk ([int]$h.offset) $patched
        }
        $actionTag = "UPGRADED v1->v2"
    } else {
        throw "$($entry.Name) in $($ip.img_path) has unexpected SHA-256 ($curSha); expected clean ($($ip.clean_sha256))."
    }

    $newSha = Get-BytesSha256 $chunk
    if ($newSha -ne $ip.patched_sha256) {
        throw "Post-patch SHA-256 mismatch for $($entry.Name): $newSha"
    }
    if ($DryRun) {
        Write-Host ("[DRY-RUN] Would patch {0} in gta3.img ({1}, sha256={2}...)" -f $entry.Name, $actionTag, $newSha.Substring(0, 12))
    } else {
        $fw = [System.IO.File]::Open($imgP, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        try {
            $null = $fw.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
            $fw.Write($chunk, 0, $chunk.Length)
            $fw.Flush($true)
        } finally {
            $fw.Dispose()
        }
        Write-Host ("  [PATCH] {0,-20} -> {1} ({2}, sha256={3}...)" -f $ip.id, $actionTag, $entry.Name, $newSha.Substring(0, 12))
    }
}

# 3. Data patches (e.g., Data/weapon.dat)
if ($null -ne $Manifest.data_patches) {
    foreach ($dp in $Manifest.data_patches) {
        if (-not $Selected.Contains($dp.id)) { continue }
        $dpPath = Resolve-RelPath $TargetDir $dp.path
        if (-not (Test-Path -LiteralPath $dpPath -PathType Leaf)) {
            throw "Missing $($dp.path) in $TargetDir"
        }
        $raw = [System.IO.File]::ReadAllBytes($dpPath)
        $curSha = Get-BytesSha256 $raw
        $reps = Get-DataPatchReplacements $dp
        $allApplied = $true
        foreach ($r in $reps) {
            $hasOrig = (Find-BytePattern $raw $r.Orig).Count -gt 0
            $hasPatched = (Find-BytePattern $raw $r.Patched).Count -gt 0
            if (-not ($hasPatched -and -not $hasOrig)) { $allApplied = $false; break }
        }

        if (($curSha -eq $dp.patched_sha256) -or $allApplied) {
            Write-Host ("  [PATCH] {0,-20} -> already applied ({1})" -f $dp.id, $dp.path)
            continue
        }

        $updated = $raw
        $repIdx = 0
        foreach ($r in $reps) {
            $repIdx++
            $hits = Find-BytePattern $updated $r.Orig
            if ($hits.Count -ne 1) {
                throw "Expected 1 matching pattern #$repIdx for $($dp.id) in $($dp.path), found $($hits.Count) (sha256=$curSha)."
            }
            $updated = Replace-BytePatternOnce $updated $hits[0] $r.Orig $r.Patched
        }

        if (($curSha -eq $dp.clean_sha256) -and ((Get-BytesSha256 $updated) -ne $dp.patched_sha256)) {
            throw "Post-patch SHA-256 mismatch for $($dp.path)"
        }

        $dpBak = "$dpPath.bak"
        $dpLeaf = Split-Path -Leaf $dpPath
        if (-not (Test-Path -LiteralPath $dpBak -PathType Leaf)) {
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would create backup $dpLeaf.bak"
            } else {
                [System.IO.File]::Copy($dpPath, $dpBak, $false)
                Write-Host ("[BACKUP] Created {0}.bak (sha256={1}...)" -f $dpLeaf, $curSha.Substring(0, 12))
            }
        }

        if ($DryRun) {
            Write-Host "[DRY-RUN] Would patch $($dp.path) ($($dp.id))"
        } else {
            $tmp = "$dpPath.tmp"
            [System.IO.File]::WriteAllBytes($tmp, $updated)
            [System.IO.File]::Copy($tmp, $dpPath, $true)
            Remove-Item -LiteralPath $tmp -Force
            Write-Host ("  [PATCH] {0,-20} -> OK ({1})" -f $dp.id, $dp.path)
        }
    }
}

# 4. Configs
foreach ($cfg in $Manifest.configs) {
    if (-not $Selected.Contains($cfg.id)) { continue }
    $src = Resolve-RelPath $ScriptDir $cfg.source
    $dst = Resolve-RelPath $TargetDir $cfg.target
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Missing bundled config file: $src"
    }
    if (Test-Path -LiteralPath $dst -PathType Leaf) {
        if ((Get-FileSha256 $dst) -eq (Get-FileSha256 $src)) {
            Write-Host ("  [CONF ] {0,-20} -> already up to date" -f $cfg.target)
            continue
        }
        $bak = "$dst.bak"
        if (-not (Test-Path -LiteralPath $bak -PathType Leaf)) {
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would back up existing $($cfg.target) -> $($cfg.target).bak"
            } else {
                [System.IO.File]::Copy($dst, $bak, $false)
                Write-Host "[BACKUP] Saved existing $($cfg.target) -> $($cfg.target).bak"
            }
        }
    }
    if ($DryRun) {
        Write-Host "[DRY-RUN] Would install $($cfg.target)"
    } else {
        [System.IO.File]::Copy($src, $dst, $true)
        Write-Host ("  [CONF ] {0,-20} -> installed" -f $cfg.target)
    }
}

Write-Host "`nDone! Run '.\install.bat -Verify' anytime to check status, or '.\install.bat -Restore' to revert."
