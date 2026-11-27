param(
    [switch]$GameArt
)

$ErrorActionPreference = "Stop"

$Root = Split-Path $PSScriptRoot -Parent
$Docs = Join-Path $Root "docs"
$Page = "file:///" + ((Join-Path $Root "preview\menu.html") -replace "\\", "/")
$Size = "1672,941"
$Shots = @(
    @{ Name = "menu"; State = "" },
    @{ Name = "automation"; State = "page=automation" },
    @{ Name = "map"; State = "page=map" },
    @{ Name = "travel"; State = "travel=flying&menu=closed" },
    @{ Name = "battle"; State = "page=battle" },
    @{ Name = "trip"; State = "trip=wait&menu=closed" },
    @{ Name = "hunt"; State = "hunt=capture&menu=closed" },
    @{ Name = "dungeons"; State = "show=dungeon&reach=plus3" },
    @{ Name = "alerts"; State = "alerts=test" }
)
$Crops = @(
    @{ Name = "travel-card"; From = "travel"; X = 566; Y = 0; Width = 540; Height = 140 },
    @{ Name = "matchup-card"; From = "travel"; X = 9; Y = 206; Width = 314; Height = 330 },
    @{ Name = "trip-strip"; From = "trip"; X = 462; Y = 128; Width = 748; Height = 118 },
    @{ Name = "minimap"; From = "travel"; X = 1426; Y = 9; Width = 238; Height = 260 },
    @{ Name = "hunt-card"; From = "hunt"; X = 566; Y = 0; Width = 540; Height = 140 },
    @{ Name = "alert-cards"; From = "alerts"; X = 1290; Y = 272; Width = 372; Height = 236 }
)
$Browsers = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
)

function Save-Crop($Crop) {
    Add-Type -AssemblyName System.Drawing
    $source = [System.Drawing.Bitmap]::FromFile((Join-Path $Docs ($Crop.From + ".png")))
    try {
        $area = New-Object System.Drawing.Rectangle $Crop.X, $Crop.Y, $Crop.Width, $Crop.Height
        $piece = $source.Clone($area, $source.PixelFormat)
        try {
            $piece.Save((Join-Path $Docs ($Crop.Name + ".png")), [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $piece.Dispose()
        }
    } finally {
        $source.Dispose()
    }
}

$browser = $Browsers | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $browser) {
    Write-Host "Edge or Chrome is required to capture the preview."
    exit 1
}

New-Item -ItemType Directory -Force $Docs | Out-Null
$session = Join-Path ([IO.Path]::GetTempPath()) ("encosted-capture-" + [guid]::NewGuid().ToString("N"))
try {
    foreach ($shot in $Shots) {
        $state = @($shot.State)
        if (-not $GameArt) {
            $state += "art=off"
        }
        $url = $Page + "#" + (($state | Where-Object { $_ }) -join "&")
        $target = Join-Path $Docs ($shot.Name + ".png")
        if (Test-Path $target) {
            Remove-Item $target
        }
        $arguments = @(
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--window-size=$Size",
            "--virtual-time-budget=3000",
            "`"--user-data-dir=$session`"",
            "`"--screenshot=$target`"",
            "`"$url`""
        )
        Start-Process -FilePath $browser -ArgumentList $arguments -Wait -WindowStyle Hidden
        if (-not (Test-Path $target)) {
            throw "Could not capture $($shot.Name)."
        }
        Write-Host "docs\$($shot.Name).png"
    }
    foreach ($crop in $Crops) {
        Save-Crop $crop
        Write-Host "docs\$($crop.Name).png"
    }
} finally {
    Remove-Item -Recurse -Force $session -ErrorAction SilentlyContinue
}
