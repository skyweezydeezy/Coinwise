$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Assert-GameClosed {
    if (Get-Process -Name 'Wow', 'WowClassic', 'WowClassicT', 'WowForever', 'WowT' -ErrorAction SilentlyContinue) {
        throw 'Close World of Warcraft and run the updater again.'
    }
}

function Get-AddonVersion([string]$Manifest) {
    $match = [regex]::Match($Manifest, '(?m)^## Version: ([0-9]+\.[0-9]+\.[0-9]+)\s*$')
    if (-not $match.Success) { throw 'Invalid addon version in manifest.' }
    return [version]$match.Groups[1].Value
}

function Get-ZipAddonVersion([string]$ZipPath, [string]$Name) {
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $entry = $archive.GetEntry("$Name/$Name.toc")
        if (-not $entry) { throw "$Name is missing from $([IO.Path]::GetFileName($ZipPath))." }
        $reader = New-Object IO.StreamReader($entry.Open())
        try { return Get-AddonVersion $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $archive.Dispose() }
}

# Copies shipped inside the installer, in the addons folder next to this script.
function Get-BundledPackage([string]$Name) {
    $folder = Join-Path $PSScriptRoot 'addons'
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return $null }
    $best = $null
    foreach ($file in @(Get-ChildItem -LiteralPath $folder -Filter "$Name-*.zip" -File)) {
        try { $version = Get-ZipAddonVersion $file.FullName $Name } catch { continue }
        if (-not $best -or $version -gt $best.Version) { $best = @{ Version = $version; Path = $file.FullName } }
    }
    return $best
}

function Find-AddOnsFolder {
    $settings = Join-Path $PSScriptRoot 'forever-path.txt'
    if (Test-Path -LiteralPath $settings) {
        $forever = ([IO.File]::ReadAllText($settings)).Trim()
    } else {
        $forever = Join-Path ${env:ProgramFiles(x86)} 'World of Warcraft\_forever_'
        if (-not (Test-Path -LiteralPath $forever -PathType Container)) {
            $forever = (Read-Host 'Enter the full path to your _forever_ folder').Trim().Trim('"')
        }
    }
    if (-not (Test-Path -LiteralPath $forever -PathType Container)) {
        throw 'The _forever_ folder does not exist. Correct forever-path.txt or remove it and retry.'
    }
    $forever = (Resolve-Path -LiteralPath $forever).Path
    if ((Split-Path -Leaf $forever) -ne '_forever_') { throw 'Choose the _forever_ folder itself.' }
    $folder = Join-Path $forever 'Interface\AddOns'
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    if (-not (Test-Path -LiteralPath $settings)) {
        [IO.File]::WriteAllText($settings, $forever)
    }
    return $folder
}

function Get-QuestieDBPackage {
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/Questie/QuestieDB/releases/latest'
    if ($release.tag_name -cnotmatch '^v([0-9]+\.[0-9]+\.[0-9]+)$') {
        throw 'QuestieDB published an unexpected release version.'
    }
    $version = [version]($release.tag_name.Substring(1))
    $file = "QuestieDB-$version-Forever.zip"
    $url = "https://github.com/Questie/QuestieDB/releases/download/v$version/$file"
    $asset = @($release.assets | Where-Object { $_.name -ceq $file -and $_.browser_download_url -ceq $url })
    if ($asset.Count -ne 1 -or $asset[0].digest -cnotmatch '^sha256:[a-f0-9]{64}$') {
        throw 'The official QuestieDB Forever ZIP or its SHA-256 digest was not found.'
    }
    return @{ Version = $version; Url = $url; Hash = $asset[0].digest.Substring(7) }
}

function Update-Addon([string]$Name, [string]$AddOns, [string]$ZipPath) {
    $digest = $null
    $source = $null
    if ($Name -eq 'QuestieDB') {
        $package = Get-QuestieDBPackage
        $latest = $package.Version
        $url = $package.Url
        $digest = $package.Hash
        $tocName = 'QuestieDB_Forever.toc'
    } else {
        $base = "https://raw.githubusercontent.com/skyweezydeezy/$Name/refs/heads/main"
        $tocName = "$Name.toc"
        $bundled = Get-BundledPackage $Name
        $latest = $null
        try {
            $latest = Get-AddonVersion (Invoke-WebRequest -UseBasicParsing -Uri "$base/$Name/$tocName").Content
            $download = $ZipPath.Replace('{version}', $latest.ToString())
            $url = "$base/$download"
        } catch {
            if (-not $bundled) { throw }
        }
        # Use whichever is newer: GitHub or the copy included with this installer.
        if ($bundled -and (-not $latest -or $bundled.Version -gt $latest)) {
            $latest = $bundled.Version
            $source = $bundled.Path
        }
    }
    $target = Join-Path $AddOns $Name
    $toc = Join-Path $target $tocName
    if (Test-Path -LiteralPath $target) {
        $existing = Get-Item -LiteralPath $target -Force
        if ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "$Name is linked to another folder. Update that copy directly."
        }
        if (-not (Test-Path -LiteralPath $toc -PathType Leaf)) {
            throw "$Name already exists without an addon manifest. Move that folder aside and retry."
        }
        if ((Get-AddonVersion ([IO.File]::ReadAllText($toc))) -ge $latest) {
            Write-Host "$Name is up to date."
            return
        }
    }
    $stage = Join-Path $AddOns ('.addon-update-' + [guid]::NewGuid())
    $backup = Join-Path $stage 'previous'
    $ready = Join-Path $stage $Name
    [IO.Directory]::CreateDirectory($ready) | Out-Null
    $installed = $false
    try {
        $zip = Join-Path $stage 'addon.zip'
        if ($source) {
            Copy-Item -LiteralPath $source -Destination $zip
        } else {
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
        }
        if ($digest -and (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ine $digest) {
            throw 'The QuestieDB download failed its SHA-256 check.'
        }
        $archive = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $prefix = "$Name/"
            foreach ($entry in $archive.Entries) {
                if ($Name -eq 'RealmPulse' -and $entry.FullName -ceq 'README.md') { continue }
                if (-not $entry.FullName.StartsWith($prefix, [StringComparison]::Ordinal)) {
                    throw 'Unexpected path in addon archive.'
                }
                $relative = $entry.FullName.Substring($prefix.Length)
                $path = $relative.TrimEnd('/')
                if ($relative -eq '') { continue }
                foreach ($part in $path.Split('/')) {
                    if ($part -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$' -or $part.EndsWith('.') -or
                        $part -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\.|$)') {
                        throw 'Unsafe path in addon archive.'
                    }
                }
                $destination = Join-Path $ready ($path.Replace('/', [IO.Path]::DirectorySeparatorChar))
                if ($relative.EndsWith('/')) {
                    [IO.Directory]::CreateDirectory($destination) | Out-Null
                } else {
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destination)
                }
            }
        } finally { $archive.Dispose() }
        $newManifest = Join-Path $ready $tocName
        if ((Get-AddonVersion ([IO.File]::ReadAllText($newManifest))) -ne $latest) {
            throw "$Name changed while downloading. Run the updater again."
        }
        Assert-GameClosed
        if (Test-Path -LiteralPath $target) { [IO.Directory]::Move($target, $backup) }
        try {
            [IO.Directory]::Move($ready, $target)
            $installed = $true
        } catch {
            if (Test-Path -LiteralPath $backup) { [IO.Directory]::Move($backup, $target) }
            throw
        }
        Write-Host "$Name $latest installed."
    } finally {
        if ($installed -or -not (Test-Path -LiteralPath $backup)) {
            Remove-Item -LiteralPath $stage -Recurse -Force
        } else {
            Write-Warning "Previous files are available at $backup"
        }
    }
}

try {
    Assert-GameClosed
    Write-Host 'Wayflare NPC data by the QuestieDB team and contributors.'
    Write-Host 'https://github.com/Questie/QuestieDB'
    $addons = Find-AddOnsFolder
    $failed = $false
    $questieReady = $false
    try {
        Update-Addon 'QuestieDB' $addons
        $questieReady = $true
    } catch {
        Write-Host "QuestieDB update failed. $($_.Exception.Message)" -ForegroundColor Red
        $failed = $true
    }
    foreach ($addon in @(
        @{ Name = 'Wayflare'; Zip = 'downloads/Wayflare-{version}.zip' },
        @{ Name = 'RealmPulse'; Zip = 'RealmPulse.zip' },
        @{ Name = 'Coinwise'; Zip = 'downloads/Coinwise-{version}.zip' }
    )) {
        if ($addon.Name -eq 'Wayflare' -and -not $questieReady) {
            Write-Host 'Wayflare was skipped because its required QuestieDB dependency could not be verified.'
            continue
        }
        try { Update-Addon $addon.Name $addons $addon.Zip }
        catch { Write-Host "$($addon.Name) update failed. $($_.Exception.Message)" -ForegroundColor Red; $failed = $true }
    }
    if ($failed) { exit 1 }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
