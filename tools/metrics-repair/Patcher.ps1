param(
    [ValidateSet("Repair")]
    [string]$Action = "Repair"
)

$ErrorActionPreference = "Stop"
$BackupSuffix = ".smrpc-v031.bak"
$OverlayName = "ScreenRPCOverlay"

function Write-Info([string]$Message) {
    Write-Host "  $Message" -ForegroundColor Cyan
}

function Write-Success([string]$Message) {
    Write-Host "  $Message" -ForegroundColor Green
}

function Write-WarningText([string]$Message) {
    Write-Host "  $Message" -ForegroundColor Yellow
}

function Select-StepManiaRoot {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Select the main StepMania 5.0.12 folder containing Themes\_fallback\metrics.ini."
    $dialog.ShowNewFolderButton = $false

    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        throw "No StepMania folder was selected."
    }

    $root = [IO.Path]::GetFullPath($dialog.SelectedPath)
    if (-not (Test-Path -LiteralPath (Join-Path $root "Themes\_fallback\metrics.ini"))) {
        throw "The selected folder does not contain Themes\_fallback\metrics.ini. Select the main StepMania installation folder."
    }

    return $root
}

function Assert-StepManiaClosed {
    $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^StepMania' })
    if ($running.Count -gt 0) {
        throw "Close StepMania before repairing the metrics."
    }
}

function Read-TextDocument([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $offset = 0
    $encoding = $null

    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
        $encoding = [Text.UTF8Encoding]::new($true)
        $offset = 3
    }
    elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 255 -and $bytes[1] -eq 254) {
        $encoding = [Text.Encoding]::Unicode
        $offset = 2
    }
    elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 254 -and $bytes[1] -eq 255) {
        $encoding = [Text.Encoding]::BigEndianUnicode
        $offset = 2
    }
    else {
        try {
            $strict = [Text.UTF8Encoding]::new($false, $true)
            [void]$strict.GetString($bytes)
            $encoding = [Text.UTF8Encoding]::new($false)
        }
        catch {
            $encoding = [Text.Encoding]::Default
        }
    }

    $text = $encoding.GetString($bytes, $offset, $bytes.Length - $offset)
    $newline = "`r`n"
    if ($text.Contains("`n") -and -not $text.Contains("`r`n")) {
        $newline = "`n"
    }
    elseif ($text.Contains("`r") -and -not $text.Contains("`n")) {
        $newline = "`r"
    }

    return [pscustomobject]@{
        Text = $text
        Encoding = $encoding
        Newline = $newline
    }
}

function Save-Backup([string]$Path) {
    $backup = "$Path$BackupSuffix"
    if (-not (Test-Path -LiteralPath $backup)) {
        Copy-Item -LiteralPath $Path -Destination $backup
        Write-Info "Created backup: $backup"
    }
}

function Get-LineList([string]$Text) {
    $list = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in [regex]::Split($Text, "\r\n|\n|\r")) {
        $list.Add($line)
    }
    return ,$list
}

function Find-Section([System.Collections.Generic.List[string]]$Lines, [string]$Section) {
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match ('^\s*\[' + [regex]::Escape($Section) + '\]\s*(?:[;#].*)?$')) {
            $end = $Lines.Count
            for ($j = $i + 1; $j -lt $Lines.Count; $j++) {
                if ($Lines[$j] -match '^\s*\[[^\]]+\]') {
                    $end = $j
                    break
                }
            }
            return [pscustomobject]@{ Start = $i; End = $end }
        }
    }
    return $null
}

function Get-SectionValue([System.Collections.Generic.List[string]]$Lines, [string]$SectionName, [string]$Key) {
    $section = Find-Section $Lines $SectionName
    if (-not $section) { return $null }
    $values = @()
    for ($i = $section.Start + 1; $i -lt $section.End; $i++) {
        if ($Lines[$i] -match ('^\s*' + [regex]::Escape($Key) + '\s*=\s*(?<value>[^;#]*?)\s*(?:[;#].*)?$')) {
            $values += $Matches['value'].Trim().Trim('"').Trim("'")
        }
    }
    if ($values.Count -gt 1) {
        throw "The [$SectionName] section contains multiple $Key metrics. No change was made."
    }
    if ($values.Count -eq 1) { return $values[0] }
    return $null
}

function Ensure-ScreenRPCFallback([string]$Text, [string]$Newline, [bool]$Required) {
    $lines = Get-LineList $Text
    $section = Find-Section $lines $OverlayName

    if (-not $section) {
        if ($Required) {
            throw "The [$OverlayName] section is missing from Themes\_fallback\metrics.ini. The v0.3 installation may not be present."
        }
        return [pscustomobject]@{ Text = $Text; Changed = $false }
    }

    $class = Get-SectionValue $lines $OverlayName "Class"
    if ($class -ne "ScreenSystemLayer") {
        throw "[$OverlayName] must have Class=ScreenSystemLayer. Found '$class'. No change was made."
    }

    $fallback = Get-SectionValue $lines $OverlayName "Fallback"
    if ($fallback -and $fallback -ne "ScreenSystemLayer") {
        throw "[$OverlayName] already has Fallback='$fallback'. It was not overwritten."
    }

    if ($fallback -eq "ScreenSystemLayer") {
        return [pscustomobject]@{ Text = $Text; Changed = $false }
    }

    $lines.Insert($section.End, 'Fallback="ScreenSystemLayer"')
    return [pscustomobject]@{
        Text = [string]::Join($Newline, $lines)
        Changed = $true
    }
}

function Patch-Metrics([string]$Path, [bool]$Required) {
    $doc = Read-TextDocument $Path
    $lines = Get-LineList $doc.Text

    if ($Required) {
        $screenFallback = Get-SectionValue $lines "ScreenSystemLayer" "Fallback"
        $baseMetric = Get-SectionValue $lines "Screen" "AllowOperatorMenuButton"
        if ($screenFallback -ne "Screen" -or [string]::IsNullOrWhiteSpace($baseMetric)) {
            throw "The fallback metrics do not contain the expected StepMania 5.0.12 ScreenSystemLayer -> Screen metric chain. No change was made."
        }
    }

    $result = Ensure-ScreenRPCFallback $doc.Text $doc.Newline $Required
    if ($result.Changed) {
        Save-Backup $Path
        [IO.File]::WriteAllText($Path, $result.Text, $doc.Encoding)
        Write-Success "Added Fallback=ScreenSystemLayer: $Path"
        return $true
    }

    return $false
}

function Repair-Controller {
    $root = Select-StepManiaRoot
    Assert-StepManiaClosed

    $themes = Join-Path $root "Themes"
    $fallbackMetrics = Join-Path $themes "_fallback\metrics.ini"
    $changed = 0

    if (Patch-Metrics $fallbackMetrics $true) {
        $changed++
    }

    $themeRoots = @($themes)
    $userThemes = Join-Path $env:APPDATA "StepMania 5\Themes"
    if ((Test-Path -LiteralPath $userThemes) -and -not ($themeRoots -contains $userThemes)) {
        $themeRoots += $userThemes
    }

    foreach ($themeRoot in $themeRoots) {
        if (-not (Test-Path -LiteralPath $themeRoot)) { continue }
        foreach ($directory in Get-ChildItem -LiteralPath $themeRoot -Directory) {
            if ($directory.Name -eq "_fallback") { continue }
            $metrics = Join-Path $directory.FullName "metrics.ini"
            if (Test-Path -LiteralPath $metrics) {
                if (Patch-Metrics $metrics $false) {
                    $changed++
                }
            }
        }
    }

    Write-Host ""
    if ($changed -gt 0) {
        Write-Success "Repair completed. Metrics files updated: $changed"
    }
    else {
        Write-Success "The required fallback metric was already present. No files needed changing."
    }
    Write-Info "The ScreenRPCOverlay now inherits ScreenSystemLayer metrics, including AllowOperatorMenuButton."
    Write-Info "No DLL, Runtime Lua, or theme BGAnimations/default.lua file was modified."
    Write-WarningText "Start StepMania and check whether the metrics error is gone."
}

try {
    Write-Host ""
    Write-Host "  StepMania RPC Sections v0.3.1 - Metrics Repair" -ForegroundColor White
    Write-Host "  StepMania 5.0.12 | Fix ScreenRPCOverlay metric inheritance" -ForegroundColor DarkGray
    Write-Host ""
    Repair-Controller
}
catch {
    Write-Host ""
    Write-Host "  ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""
    Write-WarningText "No automatic rollback was performed. Existing metrics were left unchanged unless a successful write was reported."
    exit 1
}
