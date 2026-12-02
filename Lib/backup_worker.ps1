param(
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$Destination,
    [Parameter(Mandatory = $true)][string]$BackupRoot,
    [Parameter(Mandatory = $true)][int]$Keep,
    [Parameter(Mandatory = $true)][string]$ResultFile
)

$result = $null
try {
    if (-not (Test-Path -LiteralPath $SourcePath -PathType Container)) {
        throw "Source folder does not exist: $SourcePath"
    }
    if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) {
        throw "Backup folder does not exist: $BackupRoot"
    }

    $robocopy = Join-Path $env:SystemRoot "System32\robocopy.exe"
    & $robocopy $SourcePath $Destination /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP
    $copyCode = $LASTEXITCODE
    if ($copyCode -ge 8) {
        if (Test-Path -LiteralPath $Destination) {
            Remove-Item -LiteralPath $Destination -Recurse -Force -ErrorAction SilentlyContinue
        }
        throw "Robocopy failed with exit code $copyCode"
    }

    $removed = 0
    if ($Keep -gt 0) {
        $backups = @(Get-ChildItem -LiteralPath $BackupRoot -Directory |
            Where-Object { $_.Name -match '^autohotkey_\d{8}_\d{6}$' } |
            Sort-Object Name)
        $removeCount = [Math]::Max(0, $backups.Count - $Keep)
        for ($i = 0; $i -lt $removeCount; $i++) {
            Remove-Item -LiteralPath $backups[$i].FullName -Recurse -Force
            $removed++
        }
    }
    $result = "OK`n$removed"
}
catch {
    $result = "ERROR`n$($_.Exception.Message)"
}

$temporaryResult = "$ResultFile.tmp"
$encoding = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($temporaryResult, $result, $encoding)
Move-Item -LiteralPath $temporaryResult -Destination $ResultFile -Force
