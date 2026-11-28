Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($PSVersionTable.PSVersion -lt [version]"7.4") {
    throw "PowerShell 7.4 or newer is required. Run this script with pwsh.exe."
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget was not found. Install or update 'App Installer' from the Microsoft Store first."
}

$packageMap = @{
    "affinity"       = @{ Id = "Canva.Affinity";        Source = "winget" }
    "bambu-studio"   = @{ Id = "Bambulab.Bambustudio";  Source = "winget" }
    "epic-games"     = @{ Id = "EpicGames.EpicGamesLauncher"; Source = "winget" }
    "icloud"         = @{ Id = "9PKTQ5699M62";          Source = "msstore" }
    "powertoys"      = @{ Id = "Microsoft.PowerToys";   Source = "winget" }
    "steam"          = @{ Id = "Valve.Steam";            Source = "winget" }
    "synology-drive" = @{ Id = "Synology.DriveClient";  Source = "winget" }
    "vlc"            = @{ Id = "VideoLAN.VLC";          Source = "winget" }
    "whatsapp"       = @{ Id = "9NKSQGP7F2NH";          Source = "msstore" }
    "win32yank"      = @{ Id = "equalsraf.win32yank";   Source = "winget" }
}

$failed = @()

function Install-WingetPackage {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Id,

        [Parameter(Mandatory)]
        [string]$Source
    )

    & winget list --id $Id --exact --accept-source-agreements --disable-interactivity | Out-Null

    if ($LASTEXITCODE -eq 0) {
        Write-Host "$Name ($Id) is already installed." -ForegroundColor DarkGray
        return
    }

    Write-Host "Installing $Name ($Id)..." -ForegroundColor Cyan

    & winget install --id $Id --exact --source $Source --accept-package-agreements --accept-source-agreements --silent --disable-interactivity

    if ($LASTEXITCODE -ne 0) {
        throw "winget failed to install $Name (exit code $LASTEXITCODE)"
    }
}

function Register-FontFiles {
    param(
        [Parameter(Mandatory)]
        [System.IO.FileInfo[]]$Fonts
    )

    if (-not ("FontRegistration.NativeMethods" -as [type])) {
        Add-Type @"
namespace FontRegistration {
    using System;
    using System.Runtime.InteropServices;

    public static class NativeMethods {
        [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
        public static extern int AddFontResourceEx(string fileName, uint flags, IntPtr reserved);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern bool SendNotifyMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
    }
}
"@
    }

    foreach ($font in $Fonts) {
        [FontRegistration.NativeMethods]::AddFontResourceEx($font.FullName, 0, [IntPtr]::Zero) | Out-Null
    }

    $hwndBroadcast = [IntPtr]0xffff
    $wmFontChange = 0x001d
    [FontRegistration.NativeMethods]::SendNotifyMessage($hwndBroadcast, $wmFontChange, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
}

function Install-FiraCodeNerdFont {
    $fontRegistry = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    $fontDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $fontFilter = "FiraCodeNerdFont*.ttf"

    New-Item -ItemType Directory -Path $fontDirectory -Force | Out-Null
    $fonts = @(Get-ChildItem -LiteralPath $fontDirectory -Filter $fontFilter -File)

    if ($fonts.Count -eq 0) {
        $temporaryDirectory = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ("FiraCodeNerdFont-" + [guid]::NewGuid()))
        $archive = Join-Path $temporaryDirectory.FullName "FiraCode.zip"

        try {
            Write-Host "Installing FiraCode Nerd Font..." -ForegroundColor Cyan
            Invoke-WebRequest `
                -Uri "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/FiraCode.zip" `
                -OutFile $archive
            Expand-Archive -LiteralPath $archive -DestinationPath $temporaryDirectory.FullName

            $extractedFonts = @(Get-ChildItem -LiteralPath $temporaryDirectory.FullName -Filter $fontFilter -File -Recurse)
            if ($extractedFonts.Count -eq 0) {
                throw "The FiraCode Nerd Font archive did not contain the expected font files."
            }

            Copy-Item -LiteralPath $extractedFonts.FullName -Destination $fontDirectory -Force
            $fonts = @(Get-ChildItem -LiteralPath $fontDirectory -Filter $fontFilter -File)
        }
        finally {
            Remove-Item -LiteralPath $temporaryDirectory.FullName -Recurse -Force
        }
    }

    if (-not (Test-Path -LiteralPath $fontRegistry)) {
        New-Item -Path $fontRegistry -Force | Out-Null
    }
    foreach ($font in $fonts) {
        New-ItemProperty `
            -LiteralPath $fontRegistry `
            -Name "$($font.BaseName) (TrueType)" `
            -Value $font.FullName `
            -PropertyType String `
            -Force | Out-Null
    }

    Register-FontFiles -Fonts $fonts
}

try {
    Install-FiraCodeNerdFont
}
catch {
    Write-Warning $_
    $failed += "font-fira-code-nerd-font"
}

foreach ($entry in ($packageMap.GetEnumerator() | Sort-Object -Property Name)) {
    $app = $entry.Name
    $package = $entry.Value

    try {
        Install-WingetPackage -Name $app -Id $package.Id -Source $package.Source
    }
    catch {
        Write-Warning $_
        $failed += $app
    }
}

if ($failed.Count -gt 0) {
    throw "Failed Windows app installs: $($failed -join ', ')"
}

Write-Host ""
Write-Host "Upgrading all winget packages..." -ForegroundColor Cyan

& winget upgrade --all --accept-package-agreements --accept-source-agreements --silent --disable-interactivity

$noAvailableUpgrade = -1978335189
$upgradeAllHasFailures = -1978335188
if ($LASTEXITCODE -eq $upgradeAllHasFailures) {
    Write-Warning "One or more WinGet package upgrades failed. See the WinGet output above for details."
}
elseif ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $noAvailableUpgrade) {
    throw "winget failed to upgrade installed packages (exit code $LASTEXITCODE)"
}

Write-Host ""
Write-Host "Windows apps are installed." -ForegroundColor Green
