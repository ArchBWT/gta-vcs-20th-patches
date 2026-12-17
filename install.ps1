<#
.SYNOPSIS
Zero-dependency Windows installer/patcher for GTA Vice City Stories 20th Anniversary Edition.
Uses the shared patches.json manifest and configs/ files. Compatible with PowerShell 5.1+ and 7+.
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

function Get-AllPatchIds {
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Manifest.exe.patches) { $ids.Add($p.id) }
    foreach ($p in $Manifest.img_patches) { $ids.Add($p.id) }
    foreach ($c in $Manifest.configs) { $ids.Add($c.id) }
    return ,$ids
}

if ($List) {
    Write-Host ("Patches for {0} (v{1}):`n" -f $Manifest.game, $Manifest.version)
    Write-Host "[Executable patches -> gta_vcs.exe]"
    foreach ($p in $Manifest.exe.patches) {
        Write-Host ("  {0,-16} {1}" -f $p.id, $p.name)
        Write-Host ("  {0,-16} {1}" -f "", $p.description)
    }
    Write-Host "`n[Archive patches -> Models/gta3.img]"
    foreach ($p in $Manifest.img_patches) {
        Write-Host ("  {0,-16} {1}" -f $p.id, $p.name)
        Write-Host ("  {0,-16} {1}" -f "", $p.description)
    }
    Write-Host "`n[Config files]"
    foreach ($c in $Manifest.configs) {
        $dw = if ($c.default_windows) { "on" } else { "off (use -WithDxvk)" }
        Write-Host ("  {0,-16} {1} [default on Windows: {2}]" -f $c.id, $c.name, $dw)
        Write-Host ("  {0,-16} {1}" -f "", $c.description)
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
    Write-Host "gta_vcs.exe      sha256=$exeSha"
    $bakPath = "$exePath.bak"
    if (Test-Path -LiteralPath $bakPath -PathType Leaf) {
        $bakSha = Get-FileSha256 $bakPath
        $tag = if ($bakSha -eq $Manifest.exe.clean_sha256) { "CLEAN MATCH" } else { "DIFFERS FROM CLEAN" }
        Write-Host "gta_vcs.exe.bak  sha256=$bakSha ($tag)"
    } else {
        Write-Host "gta_vcs.exe.bak  (not present)"
    }
    $vp = $Manifest.exe.pe_text_vsize_patch
    $vcur = New-Object byte[] 4
    [System.Array]::Copy($exeBytes, [int]$vp.offset, $vcur, 0, 4)
    Write-Host ("  PE .text VirtualSize bytes @ 0x{0:x}: {1} (patched={2})" -f [int]$vp.offset, (Convert-BytesToHex $vcur), $vp.patched)

    foreach ($p in $Manifest.exe.patches) {
        $st = Get-ExePatchState $exeBytes $p
        Write-Host ("  [{0,-16}] {1,-14} - {2}" -f $st, $p.id, $p.name)
    }

    Write-Host ""
    foreach ($ip in $Manifest.img_patches) {
        $dirP = Resolve-RelPath $TargetDir $ip.dir_path
        $imgP = Resolve-RelPath $TargetDir $ip.img_path
        if (-not ((Test-Path -LiteralPath $dirP) -and (Test-Path -LiteralPath $imgP))) {
            Write-Host ("  [{0,-16}] {1,-14} - Missing archive files" -f "MISSING", $ip.id)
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
        $st = if ($csha -eq $ip.patched_sha256) { "APPLIED" } elseif ($csha -eq $ip.clean_sha256) { "STOCK" } else { "MODIFIED/UNKNOWN" }
        Write-Host ("  [{0,-16}] {1,-14} ({2} @ 0x{3:x}, sha256={4}...)" -f $st, $ip.id, $entry.Name, $entry.Offset, $csha.Substring(0, 12))
        $imgBak = "$imgP.bak"
        Write-Host ("  gta3.img.bak     {0}" -f $(if (Test-Path -LiteralPath $imgBak) { "present" } else { "not present" }))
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
    $exeBak = "$exePath.bak"
    if (Test-Path -LiteralPath $exeBak -PathType Leaf) {
        $bakSha = Get-FileSha256 $exeBak
        if ((Get-FileSha256 $exePath) -eq $bakSha) {
            Write-Host "  [OK] gta_vcs.exe already matches gta_vcs.exe.bak"
        } elseif ($DryRun) {
            Write-Host "  [DRY-RUN] Would restore gta_vcs.exe from gta_vcs.exe.bak"
        } else {
            [System.IO.File]::Copy($exeBak, $exePath, $true)
            Write-Host "  [RESTORED] gta_vcs.exe from gta_vcs.exe.bak"
        }
    } else {
        Write-Host "  [SKIP] gta_vcs.exe.bak not found"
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
    foreach ($p in $Manifest.exe.patches) { $null = $Selected.Add($p.id) }
    foreach ($p in $Manifest.img_patches) { $null = $Selected.Add($p.id) }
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
$ChosenExe = @($Manifest.exe.patches | Where-Object { $Selected.Contains($_.id) })
if ($ChosenExe.Count -gt 0) {
    $exePath = Join-Path $TargetDir $Manifest.exe.filename
    $bakPath = "$exePath.bak"
    $curBytes = [System.IO.File]::ReadAllBytes($exePath)
    $curSha = Get-BytesSha256 $curBytes
    $cleanSha = $Manifest.exe.clean_sha256

    $baseBytes = $null
    if ($curSha -eq $cleanSha) {
        $baseBytes = $curBytes
        if (-not (Test-Path -LiteralPath $bakPath -PathType Leaf)) {
            if ($DryRun) {
                Write-Host "[DRY-RUN] Would create backup gta_vcs.exe.bak"
            } else {
                [System.IO.File]::Copy($exePath, $bakPath, $false)
                Write-Host ("[BACKUP] Created gta_vcs.exe.bak (sha256={0}...)" -f $cleanSha.Substring(0, 12))
            }
        }
    } elseif ((Test-Path -LiteralPath $bakPath -PathType Leaf) -and ((Get-FileSha256 $bakPath) -eq $cleanSha)) {
        $baseBytes = [System.IO.File]::ReadAllBytes($bakPath)
        Write-Host ("[EXE] Using clean base from gta_vcs.exe.bak (sha256={0}...)" -f $cleanSha.Substring(0, 12))
    } else {
        $needsCave = (@($ChosenExe | Where-Object { $_.uses_cave }).Count -gt 0)
        $allApplied = $true
        foreach ($p in $ChosenExe) {
            if ((Get-ExePatchState $curBytes $p) -ne "APPLIED") { $allApplied = $false; break }
        }
        $vp = $Manifest.exe.pe_text_vsize_patch
        $vpBytes = Convert-HexToBytes $vp.patched
        $vpOk = (-not $needsCave) -or (Compare-ByteRange $curBytes ([int]$vp.offset) $vpBytes)
        if ($allApplied -and $vpOk) {
            Write-Host "[EXE] All selected gta_vcs.exe patches are already applied."
        } else {
            throw "gta_vcs.exe SHA-256 ($curSha) does not match clean executable ($cleanSha) and no clean .bak backup was found."
        }
    }

    if ($null -ne $baseBytes) {
        $out = New-Object byte[] $baseBytes.Length
        [System.Array]::Copy($baseBytes, $out, $baseBytes.Length)

        if (@($ChosenExe | Where-Object { $_.uses_cave }).Count -gt 0) {
            $vp = $Manifest.exe.pe_text_vsize_patch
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
            Write-Host ("  [PATCH] {0,-14} -> OK ({1})" -f $p.id, $p.name)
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
        Write-Host ("  [PATCH] {0,-14} -> already applied ({1})" -f $ip.id, $entry.Name)
        continue
    }
    if ($curSha -ne $ip.clean_sha256) {
        throw "$($entry.Name) in $($ip.img_path) has unexpected SHA-256 ($curSha); expected clean ($($ip.clean_sha256))."
    }

    $imgBak = "$imgP.bak"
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

    $newSha = Get-BytesSha256 $chunk
    if ($newSha -ne $ip.patched_sha256) {
        throw "Post-patch SHA-256 mismatch for $($entry.Name): $newSha"
    }
    if ($DryRun) {
        Write-Host ("[DRY-RUN] Would patch {0} in gta3.img (sha256={1}...)" -f $entry.Name, $newSha.Substring(0, 12))
    } else {
        $fw = [System.IO.File]::Open($imgP, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        try {
            $null = $fw.Seek($entry.Offset, [System.IO.SeekOrigin]::Begin)
            $fw.Write($chunk, 0, $chunk.Length)
            $fw.Flush($true)
        } finally {
            $fw.Dispose()
        }
        Write-Host ("  [PATCH] {0,-14} -> OK ({1}, sha256={2}...)" -f $ip.id, $entry.Name, $newSha.Substring(0, 12))
    }
}

# 3. Configs
foreach ($cfg in $Manifest.configs) {
    if (-not $Selected.Contains($cfg.id)) { continue }
    $src = Resolve-RelPath $ScriptDir $cfg.source
    $dst = Resolve-RelPath $TargetDir $cfg.target
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Missing bundled config file: $src"
    }
    if (Test-Path -LiteralPath $dst -PathType Leaf) {
        if ((Get-FileSha256 $dst) -eq (Get-FileSha256 $src)) {
            Write-Host ("  [CONF ] {0,-14} -> already up to date" -f $cfg.target)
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
        Write-Host ("  [CONF ] {0,-14} -> installed" -f $cfg.target)
    }
}

Write-Host "`nDone! Run '.\install.bat -Verify' anytime to check status, or '.\install.bat -Restore' to revert."
