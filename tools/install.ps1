param(
    [string]$GamePath,
    [switch]$Uninstall,
    [switch]$InstallMissing
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$ModName = "EncostedMenu"
$SteamAppId = "1623730"
$Ue4ssRepository = "Okaetsu/RE-UE4SS"
$Ue4ssAssetPattern = "^UE4SS-Palworld.*\.zip$"
$Win64 = "Pal\Binaries\Win64"
$ModFolders = @("$Win64\ue4ss\Mods", "$Win64\Mods", "Mods\NativeMods\UE4SS\Mods")
$Source = Join-Path (Split-Path $PSScriptRoot -Parent) "src\$ModName"

function Get-SteamPath {
    $steam = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -ErrorAction SilentlyContinue).SteamPath
    if ($steam -and (Test-Path $steam)) {
        return $steam
    }
    return $null
}

function Get-SteamLibraries {
    $steam = Get-SteamPath
    if (-not $steam) {
        return @()
    }
    $libraries = @($steam)
    $manifest = Join-Path $steam "steamapps\libraryfolders.vdf"
    if (Test-Path $manifest) {
        Select-String -Path $manifest -Pattern '"path"\s+"([^"]+)"' | ForEach-Object {
            $libraries += ($_.Matches[0].Groups[1].Value -replace '\\\\', '\')
        }
    }
    return $libraries | Select-Object -Unique
}

function Test-GameFolder([string]$Game) {
    return [bool]($Game -and (Test-Path (Join-Path $Game $Win64)))
}

function Find-Game {
    foreach ($library in Get-SteamLibraries) {
        $candidate = Join-Path $library "steamapps\common\Palworld"
        if (Test-GameFolder $candidate) {
            return $candidate
        }
    }
    return $null
}

function Request-GameFolder {
    Write-Host "Palworld was not found in your Steam libraries."
    Write-Host "  1  Type the folder where Palworld is installed"
    Write-Host "  2  Open Steam to install Palworld"
    Write-Host "  3  Cancel"
    $answer = Read-Host "Choose 1, 2 or 3"
    if ($answer -eq "1") {
        $typed = (Read-Host "Palworld folder").Trim().Trim('"')
        if (Test-GameFolder $typed) {
            return $typed
        }
        Write-Host "That folder does not contain Palworld."
        return $null
    }
    if ($answer -eq "2") {
        if (Get-SteamPath) {
            Start-Process "steam://install/$SteamAppId"
            Write-Host "Steam is opening the Palworld install window."
        } else {
            Start-Process "https://store.steampowered.com/about/"
            Write-Host "Steam is not installed. Install Steam and then Palworld."
        }
        Write-Host "Run this installer again when Palworld has finished downloading."
    }
    return $null
}

function Find-ModsFolder([string]$Game) {
    foreach ($relative in $ModFolders) {
        $candidate = Join-Path $Game $relative
        if (Test-Path $candidate) {
            return $candidate
        }
    }
    return $null
}

function Install-Ue4ss([string]$Game) {
    $binaries = Join-Path $Game $Win64
    if (Test-Path (Join-Path $binaries "dwmapi.dll")) {
        throw "Found dwmapi.dll in $binaries but no UE4SS Mods folder. Another loader may be installed. Remove it or install UE4SS by hand."
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $agent = @{ "User-Agent" = "$ModName-installer" }
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Ue4ssRepository/releases/latest" -Headers $agent
    $asset = $release.assets |
        Where-Object { $_.name -match $Ue4ssAssetPattern -and $_.name -notmatch "zDev" } |
        Select-Object -First 1
    if (-not $asset) {
        throw "The latest $Ue4ssRepository release has no UE4SS package for Palworld."
    }

    $work = Join-Path ([IO.Path]::GetTempPath()) ("$ModName-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $archive = Join-Path $work $asset.name
        $megabytes = [math]::Round($asset.size / 1MB, 1)
        Write-Host "Downloading $($asset.name) ($megabytes MB) from github.com/$Ue4ssRepository"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive -Headers $agent -UseBasicParsing

        $hash = (Get-FileHash -Path $archive -Algorithm SHA256).Hash.ToLower()
        if ($asset.digest) {
            if (($asset.digest -replace "^sha256:", "").ToLower() -ne $hash) {
                throw "The UE4SS download does not match the checksum published by GitHub."
            }
        } elseif ((Get-Item $archive).Length -ne $asset.size) {
            throw "The UE4SS download is incomplete."
        }

        $unpacked = Join-Path $work "unpacked"
        Expand-Archive -Path $archive -DestinationPath $unpacked
        $hasLoader = Test-Path (Join-Path $unpacked "dwmapi.dll")
        $hasCore = Test-Path (Join-Path $unpacked "ue4ss\UE4SS.dll")
        if (-not ($hasLoader -and $hasCore)) {
            throw "The UE4SS package does not have the expected layout."
        }
        Copy-Item -Path (Join-Path $unpacked "*") -Destination $binaries -Recurse
        Write-Host "UE4SS $($release.tag_name) installed in $binaries"
    } finally {
        Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
    }
}

function Remove-FromList([string]$List) {
    if (Test-Path $List) {
        $kept = @(Get-Content $List | Where-Object { $_ -notmatch "^\s*$ModName\s*:" })
        Set-Content -Path $List -Value $kept -Encoding ascii
    }
}

function Add-ToList([string]$List) {
    if (-not (Test-Path $List)) {
        return
    }
    $lines = @(Get-Content $List)
    if ($lines -match "^\s*$ModName\s*:") {
        return
    }
    $before = @()
    $after = @()
    $found = $false
    foreach ($line in $lines) {
        if (-not $found -and $line -match "^\s*Keybinds\s*:") {
            $found = $true
            if ($before.Count -gt 0 -and $before[-1] -match "^\s*;") {
                $after += $before[-1]
                $before = @($before | Select-Object -SkipLast 1)
            }
        }
        if ($found) {
            $after += $line
        } else {
            $before += $line
        }
    }
    Set-Content -Path $List -Value ($before + "$ModName : 1" + $after) -Encoding ascii
}

try {
    $game = $GamePath
    if (-not $game) {
        $game = Find-Game
    }
    if ($game -and -not (Test-GameFolder $game)) {
        Write-Host "$game does not contain Palworld."
        exit 1
    }
    if (-not $game -and $InstallMissing -and -not $Uninstall) {
        $game = Request-GameFolder
        if (-not $game) {
            exit 1
        }
    }
    if (-not $game) {
        Write-Host 'Palworld was not found. Run again with -GamePath "C:\path\to\Palworld".'
        exit 1
    }
    Write-Host "Palworld: $game"

    if (Get-Process -Name "Palworld*" -ErrorAction SilentlyContinue) {
        Write-Host "Palworld is running. Close the game and run this installer again."
        exit 1
    }

    $mods = Find-ModsFolder $game
    if ($Uninstall) {
        if ($mods) {
            $target = Join-Path $mods $ModName
            if (Test-Path $target) {
                Remove-Item -Recurse -Force $target
            }
            Remove-FromList (Join-Path $mods "mods.txt")
        }
        Write-Host "Removed $ModName. UE4SS was left in place."
        exit 0
    }

    if (-not (Test-Path (Join-Path $Source "Scripts\main.lua"))) {
        Write-Host "The mod files were not found in $Source."
        exit 1
    }

    if (-not $mods) {
        if (-not $InstallMissing) {
            Write-Host "UE4SS was not found in $game."
            Write-Host "Run install.bat to download it, or install UE4SS for Palworld by hand."
            exit 1
        }
        Write-Host "UE4SS was not found. Installing it now."
        Install-Ue4ss $game
        $mods = Find-ModsFolder $game
        if (-not $mods) {
            throw "UE4SS was installed but its Mods folder is missing."
        }
    } else {
        Write-Host "UE4SS: $mods"
    }

    $target = Join-Path $mods $ModName
    $settings = Join-Path $target "settings.txt"
    $saved = $null
    if (Test-Path $settings) {
        $saved = Get-Content $settings -Raw
    }
    if (Test-Path $target) {
        Remove-Item -Recurse -Force $target
    }
    Copy-Item -Recurse $Source $target
    if ($null -ne $saved) {
        Set-Content -Path $settings -Value $saved -NoNewline -Encoding ascii
    }
    Add-ToList (Join-Path $mods "mods.txt")

    Write-Host "Installed $ModName to $target"
    Write-Host "Start Palworld and press Insert in your world."
    exit 0
} catch {
    Write-Host "Install failed: $($_.Exception.Message)"
    exit 1
}
