<#
  Construit le programme d'installation de HA Taskbar :
    1. HATaskbar.exe autonome avec PyInstaller (plus besoin de Python sur le PC cible)
    2. dist\HATaskbar-Portable-<version>.zip : le meme exe, sans installation
    3. dist\HATaskbar-Setup-<version>.exe avec Inno Setup

  Prerequis (une seule fois) :
    - Python 3.8+          (python.org)
    - Inno Setup 6         winget install -e --id JRSoftware.InnoSetup --scope user
  PyInstaller est installe automatiquement dans un environnement virtuel dedie.

  Usage :  powershell -ExecutionPolicy Bypass -File build.ps1
#>
param(
    [string]$Python = "python",
    # Dossier de travail sur disque local (plus rapide qu'un partage reseau)
    [string]$BuildRoot = "$env:LOCALAPPDATA\HATaskbar-build"
)
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot

$version = (Select-String -Path "$here\ha_core.py" -Pattern '^__version__ = "(.+)"').Matches[0].Groups[1].Value
Write-Host "== HA Taskbar $version"

# --- 1. environnement de construction
$venv = "$BuildRoot\venv"
if (-not (Test-Path "$venv\Scripts\python.exe")) {
    Write-Host "== Creation de l'environnement de construction"
    & $Python -m venv $venv
    if ($LASTEXITCODE) { throw "venv a echoue" }
}
& "$venv\Scripts\python.exe" -m pip install -q --disable-pip-version-check --upgrade pyinstaller
if ($LASTEXITCODE) { throw "installation de PyInstaller impossible" }

# --- 2. executable
# Informations d'identite de l'exe (Proprietes > Details) : un exe sans editeur ni
# description parait plus suspect aux antivirus qui jugent "a l'allure".
$nums = @(($version -split '[^0-9]+' | Where-Object { $_ -ne '' } | Select-Object -First 4) | ForEach-Object { [int]$_ })
while ($nums.Count -lt 4) { $nums += 0 }
$vtuple = $nums -join ", "
$vfile = "$BuildRoot\version_info.txt"
$year = (Get-Date).Year
@"
VSVersionInfo(
  ffi=FixedFileInfo(filevers=($vtuple), prodvers=($vtuple), mask=0x3f, flags=0x0, OS=0x40004,
                    fileType=0x1, subtype=0x0, date=(0, 0)),
  kids=[
    StringFileInfo([StringTable('040C04B0', [
      StringStruct('CompanyName', 'bbtoff'),
      StringStruct('FileDescription', 'HA Taskbar - Home Assistant dans la barre des taches'),
      StringStruct('FileVersion', '$version'),
      StringStruct('InternalName', 'HATaskbar'),
      StringStruct('LegalCopyright', 'Copyright (c) $year bbtoff'),
      StringStruct('OriginalFilename', 'HATaskbar.exe'),
      StringStruct('ProductName', 'HA Taskbar'),
      StringStruct('ProductVersion', '$version'),
      StringStruct('Comments', 'https://github.com/bbtoff/home-assistant-taskbar')])]),
    VarFileInfo([VarStruct('Translation', [0x040C, 1200])])
  ]
)
"@ | Set-Content -Path $vfile -Encoding ASCII

Write-Host "== PyInstaller"
& "$venv\Scripts\pyinstaller.exe" --noconfirm --clean --log-level WARN `
    --name HATaskbar --windowed --onedir `
    --icon "$here\assets\ha_taskbar.ico" `
    --version-file "$vfile" `
    --manifest "$here\installer\HATaskbar.exe.manifest" `
    --add-data "$here\assets\ha_taskbar.ico;assets" `
    --add-data "$here\sv_ttk;sv_ttk" `
    --hidden-import settings_ui --hidden-import card_ui --hidden-import update_ui --hidden-import ui_theme --hidden-import tray --hidden-import screens `
    --hidden-import ha_ws --hidden-import palette --hidden-import tooltip_ui --hidden-import widgets_ui --hidden-import history `
    --hidden-import i18n --hidden-import i18n_en --hidden-import imaging --hidden-import taskbar_uia --hidden-import panel_ui --hidden-import pictures --hidden-import doorbell_ui --hidden-import autocomplete --hidden-import camera_live `
    --distpath "$BuildRoot\dist" --workpath "$BuildRoot\work" --specpath "$BuildRoot" `
    "$here\ha_taskbar.py"
if ($LASTEXITCODE) { throw "PyInstaller a echoue" }

# --- 3. version portable : le dossier de l'exe + portable.txt (les reglages restent dans ce dossier)
Write-Host "== Version portable"
New-Item -ItemType Directory -Force "$here\dist" | Out-Null
$stage = "$BuildRoot\portable"
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item -Recurse "$BuildRoot\dist\HATaskbar" "$stage\HA Taskbar"
Copy-Item "$here\installer\portable.txt" "$stage\HA Taskbar\portable.txt"
$portable = "$here\dist\HATaskbar-Portable-$version.zip"
if (Test-Path $portable) { Remove-Item -Force $portable }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $portable, [System.IO.Compression.CompressionLevel]::Optimal, $false)

# --- 4. programme d'installation
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
          "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
          "$env:ProgramFiles\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 introuvable : winget install -e --id JRSoftware.InnoSetup --scope user" }
Write-Host "== Inno Setup"
& $iscc /Q "/DAppVersion=$version" "/DDistDir=$BuildRoot\dist" "$here\installer\ha_taskbar.iss"
if ($LASTEXITCODE) { throw "Inno Setup a echoue" }

$setup = "$here\dist\HATaskbar-Setup-$version.exe"
Write-Host "== OK : $setup ($([math]::Round((Get-Item $setup).Length / 1MB, 1)) Mo)"
Write-Host "== SHA-256 : $((Get-FileHash $setup -Algorithm SHA256).Hash.ToLower())"
Write-Host "== OK : $portable ($([math]::Round((Get-Item $portable).Length / 1MB, 1)) Mo)"
Write-Host "== SHA-256 : $((Get-FileHash $portable -Algorithm SHA256).Hash.ToLower())"
