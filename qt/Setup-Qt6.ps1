<#
.SYNOPSIS
Stages and installs an offline Qt 6.10.3 MinGW x64 development environment.

.EXAMPLE
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Qt6\Setup-Qt6.ps1 -Mode Prepare

.EXAMPLE
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Qt6\Setup-Qt6.ps1

.NOTES
Use Prepare once while online. Copy this script and the entire folder to the
same path on the offline Windows 10/11 x64 PC, then run Install (the default).
If the Qt SDK and compiler are already present, Prepare reuses them.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Prepare', 'Install', 'Uninstall')]
    [string] $Mode = 'Install'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Run this script from 64-bit PowerShell on x64 Windows.'
}

$root = (Get-Item -LiteralPath $PSScriptRoot).FullName.TrimEnd('\')
$setup = Join-Path $root '.qt6-setup'
$archives = Join-Path $setup 'packages'
$tools = Join-Path $root 'Tools'
$qt = Join-Path $root '6.10.3\mingw_64'
$mingw = Join-Path $tools 'mingw1310_64\bin'
$creator = Join-Path $tools 'QtCreator-Offline'
$creatorExe = Join-Path $creator 'bin\qtcreator.exe'
$cmake = Join-Path $tools 'CMake_64\bin\cmake.exe'
$ninja = Join-Path $tools 'Ninja\ninja.exe'
$sdktool = Join-Path $tools 'sdktool\bin\sdktool.exe'
$settings = Join-Path $setup 'CreatorSettings'
$qmake = Join-Path $qt 'bin\qmake.exe'
$gcc = Join-Path $mingw 'gcc.exe'
$gpp = Join-Path $mingw 'g++.exe'
$gdb = Join-Path $mingw 'gdb.exe'
$qtConfig = Join-Path $qt 'lib\cmake\Qt6\Qt6Config.cmake'
$state = Join-Path $setup 'creator-installed.txt'
$programLabel = 'Qt Creator (Qt 6 Offline)'
$programs = [Environment]::GetFolderPath('Programs')
$shortcut = Join-Path $programs "$programLabel.lnk"
$registry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Qt6OfflineCreator'
$powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'
$curl = Join-Path $env:SystemRoot 'System32\curl.exe'

# These downloads are Qt's standalone Creator binaries and SDK tools.
$server = 'https://download.qt.io'
$mirror = 'https://qt.mirror.constant.com'
$repo = '/online/qtsdkrepository/windows_x86/desktop'
$runtimeDirectory = Join-Path $setup 'runtime'
$runtimeFile = 'vc14.50.35719_VC_redist.x64.exe'
$redist = Join-Path $runtimeDirectory $runtimeFile
$packages = @(
    @{
        Name = 'Qt Creator 21.0.0'; File = 'qtcreator.7z'; Directory = $creator
        Path = '/official_releases/qtcreator/21.0/21.0.0/installer_source/windows_x64/qtcreator.7z'
        Hash = '87C4CC1A92A59EE7CC5FA8D8AB6255EB4996934FB397C8E36C4C6E6DFEFB9AF6'; Probe = 'bin\qtcreator.exe'
    }
    @{
        Name = 'CMake'; File = 'cmake.7z'; Directory = (Join-Path $tools 'CMake_64')
        Path = "$repo/tools_cmake/qt.tools.cmake/3.30.5-202502251255windows64_x64_cmake_tools.7z"
        Hash = '257FF96C0E9FA6765C8C247132CF3A2A02B2A5BA360D32097B3605674196CABF'; Probe = 'bin\cmake.exe'
    }
    @{
        Name = 'Ninja'; File = 'ninja.7z'; Directory = (Join-Path $tools 'Ninja')
        Path = "$repo/tools_ninja/qt.tools.ninja/1.12.1-202502251256ninja_win64.7z"
        Hash = 'F85026ED07850918109F80D82039F1AE3AF8E74D26D806BBEB6501C994102A04'; Probe = 'ninja.exe'
    }
    @{
        Name = 'Qt Creator SDK Tool'; File = 'sdktool.7z'; Directory = (Join-Path $tools 'sdktool\bin')
        Path = "$repo/sdktool/qt.tools.qtcreator/21.0.0-0-202611230248qtcreator_sdktool.7z"
        Hash = '53649AF255B9B043D1C27A360D4111F936C898678A80E619DAB79789F288FF07'; Probe = 'sdktool.exe'
    }
    @{
        Name = 'Microsoft Visual C++ Redistributable'; File = 'vcredist.7z'; Directory = $runtimeDirectory
        Path = "$repo/tools_vcredist/qt.tools.vcredist_msvc2022_x64/2025-11-26vcredist_msvc2022_x64.7z"
        Hash = '32D2FBEB24E10FAC06010EC5D1164DFD766D8B2E568F87F57B0DE888E667067B'; Probe = $runtimeFile
    }
)

function Invoke-Checked([string] $Exe, [string[]] $Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$(Split-Path -Leaf $Exe) exited with code $LASTEXITCODE."
    }
}

function Test-Hash([string] $Path, [string] $Expected) {
    return (Test-Path -LiteralPath $Path -PathType Leaf) -and
           ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Expected)
}

function Get-Package([string[]] $Urls, [string] $File, [string] $Hash) {
    if (Test-Hash $File $Hash) { return }
    $partial = "$File.part"
    foreach ($url in $Urls) {
        & $curl --fail --location --silent --show-error --retry 1 --connect-timeout 12 `
            --speed-time 45 --speed-limit 1024 --output $partial $url
        if ($LASTEXITCODE -ne 0) { continue }
        if (-not (Test-Hash $partial $Hash)) { continue }
        Move-Item -LiteralPath $partial -Destination $File -Force
        return
    }
    throw "Unable to download or verify $File. Check your connection and rerun Prepare."
}

function Remove-OwnedFolder([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    $item = Get-Item -LiteralPath $Path -Force
    if (-not $item.FullName.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove a folder outside the bundle: $($item.FullName)"
    }
    for ($parent = $item; $parent; $parent = $parent.Parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Refusing to remove a folder through a link: $($parent.FullName)"
        }
    }
    $link = Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -Attributes ReparsePoint |
        Select-Object -First 1
    if ($link) { throw "Refusing to remove a folder containing a link: $($link.FullName)" }
    Remove-Item -LiteralPath $item.FullName -Recurse -Force
}

function Expand-Tool($Package) {
    $destination = $Package.Directory
    if (Test-Path -LiteralPath (Join-Path $destination $Package.Probe) -PathType Leaf) { return }
    if (Test-Path -LiteralPath $destination) {
        throw "An incomplete or different tool is already at $destination. Move that folder aside and rerun Install."
    }
    $parent = Split-Path -Parent $destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $temporary = Join-Path $parent ('.qt6-extract-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temporary | Out-Null
    try {
        Write-Host "Installing $($Package.Name)..."
        Invoke-Checked $tar @('-xf', (Join-Path $archives $Package.File), '-C', $temporary)
        if (-not (Test-Path -LiteralPath (Join-Path $temporary $Package.Probe) -PathType Leaf)) {
            throw "Expected executable missing in $($Package.File)."
        }
        if ($destination -eq $creator) {
            Set-Content -LiteralPath (Join-Path $temporary '.qt6-offline-managed') -Value 'Qt Creator 21.0.0' -Encoding Ascii
        }
        Move-Item -LiteralPath $temporary -Destination $destination
    } finally {
        Remove-OwnedFolder $temporary
    }
}

if ($Mode -eq 'Prepare') {
    New-Item -ItemType Directory -Force -Path $archives | Out-Null
    if (-not ((Test-Path -LiteralPath $qmake) -and (Test-Path -LiteralPath $qtConfig) -and
              (Test-Path -LiteralPath $gcc) -and (Test-Path -LiteralPath $gpp) -and (Test-Path -LiteralPath $gdb))) {
        $aqt = Join-Path $archives 'aqt.exe'
        Get-Package @('https://github.com/miurahr/aqtinstall/releases/download/v3.3.0/aqt.exe') `
            $aqt '4F74D4C95C464D238D7E17EC2D9B7F22A7C333F0F5270A62584E2B47FC765150'
        $aqtOptions = @('-O', $root, '--base', $mirror, '--timeout', '45')
        if (-not ((Test-Path -LiteralPath $qmake) -and (Test-Path -LiteralPath $qtConfig))) {
            Write-Host 'Downloading Qt 6.10.3 for MinGW x64...'
            Invoke-Checked $aqt (@('install-qt', 'windows', 'desktop', '6.10.3', 'win64_mingw') + $aqtOptions)
        }
        if (-not ((Test-Path -LiteralPath $gcc) -and (Test-Path -LiteralPath $gpp) -and (Test-Path -LiteralPath $gdb))) {
            Write-Host 'Downloading MinGW 13.1 and GDB...'
            Invoke-Checked $aqt (@('install-tool', 'windows', 'desktop', 'tools_mingw1310', 'qt.tools.win64_mingw1310') + $aqtOptions)
        }
    }
    foreach ($package in $packages) {
        Write-Host "Staging $($package.Name)..."
        Get-Package @("$mirror$($package.Path)", "$server$($package.Path)") `
            (Join-Path $archives $package.File) $package.Hash
    }
    foreach ($file in @($qmake, $qtConfig, $gcc, $gpp, $gdb)) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Staging is incomplete: $file is missing." }
    }
    Write-Host "Ready. Transfer the whole $root folder, including .qt6-setup, to the same path on the offline PC."
    return
}

if ($Mode -eq 'Uninstall') {
    if (-not (Test-Path -LiteralPath $state -PathType Leaf) -or
        (Get-Content -LiteralPath $state -Raw).Trim() -ne $creator -or
        -not (Test-Path -LiteralPath (Join-Path $creator '.qt6-offline-managed'))) {
        throw 'This copy of Qt Creator was not installed by this script.'
    }
    if (Get-Process -Name qtcreator -ErrorAction SilentlyContinue | Where-Object Path -eq $creatorExe) {
        throw 'Close this copy of Qt Creator before uninstalling.'
    }
    Remove-OwnedFolder $creator
    Remove-OwnedFolder $settings
    foreach ($path in @($shortcut, $registry, $state)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    Write-Host 'Removed Qt Creator. The Qt SDK, staged packages, and your preferences are still available.'
    return
}

# Install only reads local files. Fail before making changes if a payload is missing.
foreach ($file in @($qmake, $qtConfig, $gcc, $gpp, $gdb)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Missing $file. Run Prepare on a connected PC and copy the whole folder again."
    }
}
foreach ($package in $packages) {
    if (-not (Test-Hash (Join-Path $archives $package.File) $package.Hash)) {
        throw "The offline $($package.Name) package is missing or damaged. Run Prepare again."
    }
}
if (Test-Path -LiteralPath $registry) {
    $registeredRoot = (Get-ItemProperty -LiteralPath $registry -Name InstallLocation).InstallLocation
    if ($registeredRoot -ne $creator) { throw "A different offline Qt Creator is registered at $registeredRoot." }
}
if (Get-Process -Name qtcreator -ErrorAction SilentlyContinue | Where-Object Path -eq $creatorExe) {
    throw 'Close this copy of Qt Creator before running setup again.'
}

foreach ($package in $packages) { Expand-Tool $package }
if (-not (Test-Path -LiteralPath (Join-Path $creator '.qt6-offline-managed'))) {
    throw "A different Qt Creator already exists at $creator. Move it aside and rerun Install."
}

$runtimeInfo = (Get-Item -LiteralPath $redist).VersionInfo
$runtimeVersion = [version]::new($runtimeInfo.FileMajorPart, $runtimeInfo.FileMinorPart,
    $runtimeInfo.FileBuildPart, $runtimeInfo.FilePrivatePart)
$runtime = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue
if (-not $runtime) {
    $runtime = Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue
}
if (-not $runtime -or $runtime.Installed -ne 1 -or [version]($runtime.Version.TrimStart('v')) -lt $runtimeVersion) {
    Write-Host 'Installing the bundled Microsoft Visual C++ runtime. Approve Windows elevation if prompted.'
    $process = Start-Process -FilePath $redist -ArgumentList '/install', '/quiet', '/norestart' -Verb RunAs -Wait -PassThru
    if ($process.ExitCode -notin @(0, 1638, 3010)) { throw "Visual C++ runtime setup exited with $($process.ExitCode)." }
    if ($process.ExitCode -eq 3010) { Write-Warning 'Windows may need a restart before Qt Creator can start.' }
}

if ((Invoke-Checked $qmake @('-query', 'QT_VERSION') | Out-String).Trim() -ne '6.10.3') {
    throw 'The Qt SDK did not report Qt 6.10.3.'
}
if ((Invoke-Checked $gpp @('-dumpfullversion') | Out-String).Trim() -ne '13.1.0') {
    throw 'The MinGW compiler did not report version 13.1.0.'
}

Write-Host 'Registering the Qt Creator desktop kit...'
$newSettings = Join-Path $setup ('.qt6-settings-' + [Guid]::NewGuid().ToString('N'))
$sdkPath = Join-Path $newSettings 'QtProject\qtcreator'
New-Item -ItemType Directory -Force -Path $sdkPath | Out-Null
try {
    $abi = 'x86-windows-msys-pe-64bit'
    $c = 'ProjectExplorer.ToolChain.Mingw:offline.qt6.gcc'
    $cxx = 'ProjectExplorer.ToolChain.Mingw:offline.qt6.g++'
    $gdbId = 'offline.qt6.gdb'
    $cmakeId = 'offline.qt6.cmake'
    $qtId = 'offline.qt6.mingw'
    $sdk = "--sdkpath=$sdkPath"
    Invoke-Checked $sdktool @($sdk, 'addTC', '--id', $c, '--language', 'C', '--name', 'MinGW 13.1 (C)', '--path', $gcc, '--abi', $abi)
    Invoke-Checked $sdktool @($sdk, 'addTC', '--id', $cxx, '--language', 'Cxx', '--name', 'MinGW 13.1 (C++)', '--path', $gpp, '--abi', $abi)
    Invoke-Checked $sdktool @($sdk, 'addDebugger', '--id', $gdbId, '--name', 'MinGW GDB', '--engine', '1', '--binary', $gdb, '--abis', $abi)
    Invoke-Checked $sdktool @($sdk, 'addCMake', '--id', $cmakeId, '--name', 'Bundled CMake', '--path', $cmake)
    Invoke-Checked $sdktool @($sdk, 'addQt', '--id', $qtId, '--name', 'Qt 6.10.3 MinGW x64', '--qmake', $qmake,
        '--type', 'Qt4ProjectManager.QtVersion.Desktop', '--abis', $abi)

    $kitPath = 'PATH={0};{1};{2};${{PATH}}' -f (Join-Path $qt 'bin'), $mingw, (Split-Path -Parent $ninja)
    Invoke-Checked $sdktool @($sdk, 'addKit', '--id', 'offline.qt6.desktop', '--name', 'Desktop Qt 6.10.3 MinGW x64',
        '--devicetype', 'Desktop', '--qt', $qtId, '--Ctoolchain', $c, '--Cxxtoolchain', $cxx,
        '--debuggerid', $gdbId, '--cmake', $cmakeId, '--cmake-generator', 'Ninja', '--env', $kitPath,
        '--cmake-config', "CMAKE_MAKE_PROGRAM:FILEPATH=$($ninja.Replace('\','/'))",
        '--cmake-config', "CMAKE_PREFIX_PATH:STRING=$($qt.Replace('\','/'))",
        '--cmake-config', "CMAKE_C_COMPILER:FILEPATH=$($gcc.Replace('\','/'))",
        '--cmake-config', "CMAKE_CXX_COMPILER:FILEPATH=$($gpp.Replace('\','/'))")
    Set-Content -LiteralPath (Join-Path $newSettings 'QtProject\QtCreator.ini') -Value '[General]' -Encoding Ascii
    $installKitDirectory = Join-Path $settings 'QtProject'
    New-Item -ItemType Directory -Force -Path $installKitDirectory | Out-Null
    Copy-Item -LiteralPath (Join-Path $newSettings 'QtProject\QtCreator.ini') -Destination $installKitDirectory -Force
    $installXmlDirectory = Join-Path $installKitDirectory 'qtcreator'
    New-Item -ItemType Directory -Force -Path $installXmlDirectory | Out-Null
    Get-ChildItem -LiteralPath $sdkPath -Filter '*.xml' -File | Copy-Item -Destination $installXmlDirectory -Force
} finally {
    Remove-OwnedFolder $newSettings
}

$userSettings = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Qt6Offline\QtCreator'
New-Item -ItemType Directory -Force -Path $programs, $userSettings | Out-Null
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut($shortcut)
$link.TargetPath = $creatorExe
$link.Arguments = '-installsettingspath "{0}" -settingspath "{1}"' -f $settings, $userSettings
$link.WorkingDirectory = Split-Path -Parent $creatorExe
$link.IconLocation = "$creatorExe,0"
$link.Description = 'Qt Creator with the offline Qt 6 MinGW desktop kit'
$link.Save()

$uninstall = '"{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}" -Mode Uninstall' -f $powerShell, $PSCommandPath
New-Item -Path $registry -Force | Out-Null
$app = @{
    DisplayName = $programLabel; DisplayVersion = '21.0.0'; Publisher = 'Qt Project'
    DisplayIcon = "$creatorExe,0"; InstallLocation = $creator; UninstallString = $uninstall
}
foreach ($name in $app.Keys) {
    New-ItemProperty -LiteralPath $registry -Name $name -Value $app[$name] -PropertyType String -Force | Out-Null
}
Set-Content -LiteralPath $state -Value $creator -Encoding UTF8
Write-Host "Setup complete. Open $programLabel from Start and select Desktop Qt 6.10.3 MinGW x64."
