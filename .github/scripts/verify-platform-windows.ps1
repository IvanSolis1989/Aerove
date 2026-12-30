[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Manifest,
    [Parameter(Mandatory)] [string] $BuildDirectory,
    [Parameter(Mandatory)] [ValidateSet('amd64', 'arm64')] [string] $Architecture,
    [Parameter(Mandatory)] [ValidateSet('exe', 'zip')] [string] $Format,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $ExpectedCommit,
    [Parameter(Mandatory)] [ValidateSet('pre', 'stable')] [string] $ExpectedChannel,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.]+)?$')]
    [string] $ExpectedVersion,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.]+)?\+[0-9]+$')]
    [string] $ExpectedBuildVersion
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256([string] $Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Read-PeMachine([string] $Path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        if ($reader.BaseStream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) {
            throw "Missing MZ header in $Path"
        }
        $reader.BaseStream.Position = 60
        $header = $reader.ReadUInt32()
        if ($header -lt 64 -or $header -gt ($reader.BaseStream.Length - 6)) {
            throw "Invalid PE header offset in $Path"
        }
        $reader.BaseStream.Position = $header
        if ($reader.ReadUInt32() -ne 0x4550) {
            throw "Missing PE signature in $Path"
        }
        return $reader.ReadUInt16()
    } finally {
        $reader.Dispose()
    }
}

function Find-VisualStudioDumpbin {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
        throw 'Visual Studio Installer is required to find dumpbin for Windows import verification'
    }
    $tools = @(& $vswhere -latest -products '*' -find 'VC\Tools\MSVC\**\bin\Host*\*\dumpbin.exe')
    if ($LASTEXITCODE -ne 0 -or $tools.Count -eq 0) {
        throw 'Visual Studio dumpbin is required to verify Windows CRT imports'
    }
    return $tools[0]
}

function Get-MsvcCrtImports([string] $Dumpbin, [string] $Path) {
    $report = & $Dumpbin /NOLOGO /IMPORTS $Path
    if ($LASTEXITCODE -ne 0) {
        throw "dumpbin could not inspect imports for $Path"
    }
    foreach ($line in $report) {
        if ($line -imatch '^\s+((?:msvcp|msvcr|msvcm|vcruntime|vccorlib|vcomp|concrt|mfc|mfcm|atl)[0-9][0-9a-z_]*\.dll|ucrtbased\.dll)\s*$') {
            $Matches[1].ToLowerInvariant()
        }
    }
}

function Read-WindowsAotMachine([string] $Path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        $header = $reader.ReadBytes(20)
        if ($header.Length -ne 20 -or [BitConverter]::ToUInt32($header, 0) -ne 0x464C457F -or
            $header[4] -ne 2 -or $header[5] -ne 1) {
            throw "Expected a little-endian ELF64 Flutter AOT snapshot in $Path"
        }
        return [BitConverter]::ToUInt16($header, 18)
    } finally {
        $reader.Dispose()
    }
}

function Confirm-FileHashes($Expected, $Actual, [string] $Label) {
    if ($Expected.Count -ne $Actual.Count) {
        throw "$Label has a different file count from the Windows build"
    }
    foreach ($name in $Expected.Keys) {
        if (-not $Actual.ContainsKey($name) -or $Actual[$name] -cne $Expected[$name]) {
            throw "$Label differs from the Windows build at $name"
        }
    }
}

function Get-PortableHashes([string] $Path) {
    $hashes = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $launcher = @($archive.Entries | Where-Object { $_.FullName -cmatch '^(Release/)?FlClash\.exe$' })
        if ($launcher.Count -ne 1) {
            throw 'Portable ZIP must contain one Windows launcher'
        }
        $prefix = $launcher[0].FullName.Substring(0, $launcher[0].FullName.Length - 'FlClash.exe'.Length)
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName
            if (-not $name.StartsWith($prefix, [StringComparison]::Ordinal) -or
                $name -match '(^|/)\.\.?(/|$)|^/|[:\\]|//') {
                throw "Unexpected portable ZIP path: $name"
            }
            if ($name.EndsWith('/')) { continue }
            $stream = $entry.Open()
            try {
                $hashes.Add($name.Substring($prefix.Length), (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant())
            } finally {
                $stream.Dispose()
            }
        }
    } finally {
        $archive.Dispose()
    }
    return ,$hashes
}

$isPreview = $ExpectedChannel -eq 'pre'
$versionParts = $ExpectedBuildVersion -split '\+'
if (-not $isPreview -and ($ExpectedVersion.Contains('-') -or $versionParts[0] -cne $ExpectedVersion)) {
    throw 'A stable Windows build must match its release version'
}

$identity = if ($isPreview) {
    @{
        Launcher = 'concord-preview'
        Setup = 'AEROVE Preview'
        AppId = '6A662713-E59A-5029-8CB2-FB07F2F158B2'
        InstallDirectory = '{autopf64}\AEROVE Concord Preview'
        AutostartId = 'AEROVE Concord Preview'
        Helper = 'AEROVEConcordPreviewHelperService'
        OtherHelper = 'AEROVEConcordHelperService'
        ProtocolSchemes = "'aerove-concord-preview'"
    }
} else {
    @{
        Launcher = 'concord'
        Setup = 'AEROVE'
        AppId = '7E9F0B3A-4D5C-4C1E-9B2A-6F8D1E3C5A71'
        InstallDirectory = '{autopf64}\AEROVE Concord'
        AutostartId = 'AEROVE Concord'
        Helper = 'AEROVEConcordHelperService'
        OtherHelper = 'AEROVEConcordPreviewHelperService'
        ProtocolSchemes = "'clash', 'clashmeta', 'flclash'"
    }
}

$manifestFile = Get-Item -LiteralPath $Manifest
$manifestData = Get-Content -LiteralPath $manifestFile.FullName -Raw | ConvertFrom-Json -AsHashtable
$form = if ($Format -eq 'exe') { 'setup' } else { 'portable' }
$name = "AEROVE-Concord-$ExpectedVersion-windows-$Architecture-$form.$Format"
$assetEntries = @($manifestData.artifacts | Where-Object {
    $_.os -ceq 'windows' -and $_.arch -ceq $Architecture -and $_.form -ceq $form
})
if ($assetEntries.Count -ne 1) {
    throw "Expected one $Architecture $form manifest entry"
}
$entry = $assetEntries[0]
if ($entry.name -cne $name -or $entry.version -cne $ExpectedVersion -or
    $entry.channel -cne $ExpectedChannel -or $entry.commit -cne $ExpectedCommit) {
    throw "Manifest identity does not match $name"
}
$package = Get-Item -LiteralPath (Join-Path $manifestFile.DirectoryName $name)
if ($package.Length -ne $entry.size -or (Get-Sha256 $package.FullName) -cne $entry.sha256) {
    throw "Size or SHA-256 mismatch for $name"
}

$bundle = (Get-Item -LiteralPath $BuildDirectory).FullName
$helperName = $identity.Helper
$bundleHashes = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
$peFiles = [Collections.Generic.List[IO.FileInfo]]::new()
$expectedMachine = if ($Architecture -eq 'arm64') { 0xAA64 } else { 0x8664 }
$expectedAotMachine = if ($Architecture -eq 'arm64') { 0xB7 } else { 0x3E }
foreach ($file in Get-ChildItem -LiteralPath $bundle -File -Recurse) {
    $relative = [IO.Path]::GetRelativePath($bundle, $file.FullName).Replace('\', '/')
    $digest = Get-Sha256 $file.FullName
    $bundleHashes.Add($relative, $digest)
    if ($relative -ceq 'data/app.so') {
        if ((Read-WindowsAotMachine $file.FullName) -ne $expectedAotMachine) {
            throw "Flutter AOT snapshot has the wrong architecture for $Architecture"
        }
        continue
    }
    if ($file.Extension -notin '.exe', '.dll') { continue }
    $machine = Read-PeMachine $file.FullName
    if ($relative -ceq 'EnableLoopback.exe') {
        if ($machine -ne 0x014C -or $digest -cne '0ccf6f4b2f6e89ddb50b3075fd6b604ef7c0d6b13ce377781d898dcd8f9c91d7') {
            throw 'The inherited x86 EnableLoopback utility does not match its pinned bytes'
        }
    } elseif ($machine -ne $expectedMachine) {
        throw ('Wrong PE architecture in {0}: 0x{1:X4}, expected 0x{2:X4}' -f $relative, $machine, $expectedMachine)
    } else {
        $peFiles.Add($file)
    }
}
foreach ($required in @('FlClash.exe', 'FlClashCore.exe', "$helperName.exe", 'flutter_windows.dll',
        'concord_tsnet.dll', 'EnableLoopback.exe', 'manifest.json', 'data/app.so', 'data/icudtl.dat',
        'data/flutter_assets/AssetManifest.bin', 'msvcp140.dll', 'vcruntime140.dll')) {
    if (-not $bundleHashes.ContainsKey($required)) { throw "Windows build is missing $required" }
}
if ($bundleHashes.ContainsKey("$($identity.OtherHelper).exe")) {
    throw "The $ExpectedChannel build contains the other channel's Windows Helper"
}
$dumpbin = Find-VisualStudioDumpbin
$crtImports = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($file in $peFiles) {
    foreach ($import in Get-MsvcCrtImports $dumpbin $file.FullName) {
        if (-not $bundleHashes.ContainsKey($import)) {
            throw "$($file.Name) imports $import, but the $Architecture bundle lacks that app-local CRT"
        }
        [void]$crtImports.Add($import)
    }
}
$helperImage = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $bundle "$helperName.exe")))
if (-not $helperImage.Contains($helperName, [StringComparison]::Ordinal)) {
    throw "Windows Helper does not carry the compiled $ExpectedChannel service name"
}
$core = Get-Content -LiteralPath (Join-Path $bundle 'manifest.json') -Raw | ConvertFrom-Json -AsHashtable
if ($core.coreSha256 -cne $bundleHashes['FlClashCore.exe'] -or "$helperName.exe" -cnotin $core.files -or
    "$($identity.OtherHelper).exe" -iin $core.files) {
    throw "Core manifest does not bind the bundled Core and $ExpectedChannel Helper"
}
$launcherVersion = (Get-Item -LiteralPath (Join-Path $bundle 'FlClash.exe')).VersionInfo
if ($launcherVersion.CompanyName -cne 'dev.aerove' -or $launcherVersion.ProductName -cne $identity.Launcher -or
    $launcherVersion.ProductVersion -cne $ExpectedBuildVersion) {
    throw "Windows launcher VERSIONINFO does not match the $ExpectedChannel identity and build version"
}
$buildNumber = [long]$versionParts[1]
$fileBuildNumber = if ($buildNumber -gt 65535) { 0 } else { $buildNumber }
if ($launcherVersion.FilePrivatePart -ne $fileBuildNumber) {
    throw 'Windows launcher binary build number does not match its 16-bit VERSIONINFO field'
}
if ((Get-AuthenticodeSignature -LiteralPath (Join-Path $bundle 'FlClash.exe')).Status -ne 'NotSigned') {
    throw "The $ExpectedChannel launcher produced by this packager must be unsigned"
}

if ($Format -eq 'zip') {
    Confirm-FileHashes $bundleHashes (Get-PortableHashes $package.FullName) 'Portable ZIP'
} else {
    # Inno Setup 6 uses an x86 loader even for the native arm64 payload.
    $setupVersion = $package.VersionInfo
    if ((Read-PeMachine $package.FullName) -ne 0x014C -or
        $setupVersion.ProductName.TrimEnd() -cne $identity.Setup -or
        $setupVersion.ProductVersion.TrimEnd() -cne $ExpectedBuildVersion) {
        throw "Setup loader or embedded version does not match the $ExpectedChannel installer"
    }
    if ((Get-AuthenticodeSignature -LiteralPath $package.FullName).Status -ne 'NotSigned') {
        throw "The $ExpectedChannel installer produced by this packager must be unsigned"
    }
    $evidencePath = Join-Path $manifestFile.DirectoryName ($package.BaseName + '.windows-setup.json')
    $evidence = Get-Content -LiteralPath $evidencePath -Raw | ConvertFrom-Json -AsHashtable
    $installArchitecture = if ($Architecture -eq 'arm64') { 'arm64' } else { 'x64' }
    if ($evidence.commit -cne $ExpectedCommit -or $evidence.installerSha256 -cne $entry.sha256 -or
        $evidence.appId -cne $identity.AppId -or
        $evidence.appVersion -cne $ExpectedBuildVersion -or $evidence.architecture -cne $installArchitecture -or
        $evidence.installDirectory -cne $identity.InstallDirectory -or
        $evidence.appDataDirectory -cne $identity.Launcher -or $evidence.helperName -cne $helperName -or
        $evidence.autostartId -cne $identity.AutostartId -or
        $evidence.protocolSchemes -cne $identity.ProtocolSchemes) {
        throw "Setup evidence does not match the artifact, payload architecture and $ExpectedChannel installation identity"
    }
    Confirm-FileHashes $bundleHashes $evidence.payloadSha256 'Setup staging'
}

[ordered]@{
    name = $entry.name
    sha256 = $entry.sha256
    commit = $entry.commit
    architecture = $Architecture
    form = $form
    product = $launcherVersion.ProductName
    buildVersion = $launcherVersion.ProductVersion
    msvcRuntimeImports = @($crtImports | Sort-Object)
} | ConvertTo-Json -Compress
