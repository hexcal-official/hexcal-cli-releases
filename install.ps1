# Installs the hexcal command line tool on 64-bit Windows for the current user, without admin rights.
#
#   irm https://raw.githubusercontent.com/hexcal-official/hexcal-cli-releases/main/install.ps1 | iex
#
# Environment: HEXCAL_VERSION=0.1.0 (default: the latest release), HEXCAL_INSTALL_DIR
# (default: %LOCALAPPDATA%\Programs\HexcalCLI), HEXCAL_NO_MODIFY_PATH=1 (print the PATH step
# instead of doing it), HEXCAL_REQUIRE_SIGNATURE=1 (stop unless the signature can be checked).
#
# Every download is checked before anything is installed: the binary's sha256 against the
# release's SHA256SUMS, and SHA256SUMS's minisign signature against the key below when minisign
# is installed.

$BaseUrl = 'https://github.com/hexcal-official/hexcal-cli-releases'
$PubKey = 'RWSeOxPSZmFbgffXMxhDlewcWKR4JavqN0fTjZ7ud4BMBSwzL8kroWnp'
$Curl = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
$Target = 'windows-x86_64'
$VersionPattern = '(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'

function Stop-Install([string]$Why) {
    throw "hexcal install: $Why"
}

function Get-ReleaseFile([string]$Url, [string]$OutFile) {
    # Windows PowerShell 5.1 turns a native tool's stderr into a terminating error under 'Stop'.
    $ErrorActionPreference = 'Continue'
    $out = & $Curl --disable --fail --silent --show-error --location --proto =https --proto-redir =https `
        --tlsv1.2 --connect-timeout 20 --max-time 600 --max-filesize 67108864 --output $OutFile -- $Url 2>&1
    if ($LASTEXITCODE -ne 0) { Stop-Install "could not download ${Url}: $out" }
}

# The trusted comment must name the file, so a signature cannot be moved onto other bytes.
function Test-SignedName([string]$MinisigFile, [string]$Name) {
    $lines = @(Get-Content -LiteralPath $MinisigFile -Encoding UTF8)
    if ($lines.Count -lt 4 -or -not $lines[2].StartsWith('trusted comment: ')) { return $false }
    $fields = $lines[2].Substring('trusted comment: '.Length) -split "`t"
    return $fields -ccontains "file:$Name"
}

# Downloads and checks the release into $Work; returns what was checked. Installs nothing.
function Get-VerifiedHexcal([string]$Work, [bool]$RequireSignature) {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $version = $env:HEXCAL_VERSION
    if ($version) {
        if ($version -cnotmatch "^$VersionPattern\z") { Stop-Install 'HEXCAL_VERSION must look like 0.1.0' }
        $release = "$BaseUrl/releases/download/v$version"
    } else {
        $release = "$BaseUrl/releases/latest/download"
    }
    $sums = Join-Path $Work 'SHA256SUMS'
    $sumsSig = Join-Path $Work 'SHA256SUMS.sig'
    Get-ReleaseFile "$release/SHA256SUMS" $sums
    Get-ReleaseFile "$release/SHA256SUMS.sig" $sumsSig

    $pattern = "^([0-9a-f]{64})  (hexcal-($VersionPattern)-$Target\.exe)$"
    $found = @(Get-Content -LiteralPath $sums | Where-Object { $_ -cmatch $pattern })
    if ($found.Count -ne 1) { Stop-Install "SHA256SUMS does not list exactly one hexcal build for $Target" }
    $null = $found[0] -cmatch $pattern
    $wantSha = $Matches[1]
    $asset = $Matches[2]
    $foundVersion = $Matches[3]
    if ($version -and $foundVersion -ne $version) { Stop-Install "the v$version release lists hexcal $foundVersion" }

    $minisig = Join-Path $Work 'SHA256SUMS.minisig'
    try {
        $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((Get-Content -LiteralPath $sumsSig -Raw).Trim()))
    } catch {
        Stop-Install 'SHA256SUMS.sig is not readable'
    }
    [IO.File]::WriteAllText($minisig, $text)
    $minisign = Get-Command minisign -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($minisign) {
        $ErrorActionPreference = 'Continue'
        $null = & $minisign.Source -Vq -P $PubKey -m $sums -x $minisig 2>&1
        $verified = $LASTEXITCODE -eq 0
        $ErrorActionPreference = 'Stop'
        if (-not $verified -or -not (Test-SignedName $minisig 'SHA256SUMS')) {
            Stop-Install "SHA256SUMS's signature does not verify; nothing was installed"
        }
        $sigNote = 'minisign signature of SHA256SUMS: verified'
    } elseif ($RequireSignature) {
        Stop-Install 'minisign is not installed to check the signature (winget install jedisct1.minisign)'
    } else {
        $sigNote = 'minisign signature of SHA256SUMS: not checked (needs minisign)'
    }

    $exe = Join-Path $Work 'hexcal.exe'
    Get-ReleaseFile "$release/$asset" $exe
    $gotSha = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($gotSha -ne $wantSha) { Stop-Install "$asset does not match its sha256 in SHA256SUMS; nothing was installed" }
    $ErrorActionPreference = 'Continue'
    $said = (& $exe --version 2>$null | Out-String).Trim()
    $ErrorActionPreference = 'Stop'
    if ($said -ne "hexcal $foundVersion") { Stop-Install "$asset does not run here or is not version $foundVersion" }
    return @{ Path = $exe; Version = $foundVersion; SigNote = $sigNote }
}

function Add-UserPath([string]$Dir) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    $old = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { 'ExpandString' }
    $parts = @($old -split ';' | Where-Object { $_ })
    if ($parts | Where-Object { $_.TrimEnd('\') -eq $Dir.TrimEnd('\') }) { return $false }
    $key.SetValue('Path', (@($parts) + $Dir) -join ';', $kind)
    # `hexcal uninstall` removes only a folder recorded here, never one that was on PATH already.
    $record = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Hexcal\CLI')
    $record.SetValue('PathAdded', $Dir, 'String')
    # Setting any user variable makes .NET broadcast WM_SETTINGCHANGE, so new terminals see PATH.
    [Environment]::SetEnvironmentVariable('HEXCAL_PATH_REFRESH', 'x', 'User')
    [Environment]::SetEnvironmentVariable('HEXCAL_PATH_REFRESH', $null, 'User')
    return $true
}

function Get-RequireSignature {
    if (@('', '0', '1') -cnotcontains [string]$env:HEXCAL_REQUIRE_SIGNATURE) { Stop-Install 'HEXCAL_REQUIRE_SIGNATURE must be 0 or 1' }
    return $env:HEXCAL_REQUIRE_SIGNATURE -eq '1'
}

function Get-InstallDir {
    if (-not $env:HEXCAL_INSTALL_DIR) { return Join-Path $env:LOCALAPPDATA 'Programs\HexcalCLI' }
    $dir = $env:HEXCAL_INSTALL_DIR
    if ($dir -match '[;"\r\n]' -or -not [IO.Path]::IsPathRooted($dir)) {
        Stop-Install 'HEXCAL_INSTALL_DIR must be an absolute folder without ; " or line breaks'
    }
    $full = [IO.Path]::GetFullPath($dir)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

function Install-Hexcal {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    if ($env:OS -ne 'Windows_NT') { Stop-Install 'this script installs the Windows build; on a Mac use install.sh' }
    if (-not [Environment]::Is64BitOperatingSystem) { Stop-Install 'hexcal is released for 64-bit Windows only' }
    $requireSig = Get-RequireSignature
    $dir = Get-InstallDir
    $work = Join-Path ([IO.Path]::GetTempPath()) ("hexcal-install-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $got = Get-VerifiedHexcal $work $requireSig
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $dest = Join-Path $dir 'hexcal.exe'
        $staged = Join-Path $dir ('.hexcal-install-' + [Guid]::NewGuid().ToString('N') + '.exe')
        [IO.File]::Copy($got.Path, $staged, $false)
        try {
            Move-Item -LiteralPath $staged -Destination $dest -Force
        } catch {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            Stop-Install "cannot replace $dest (is hexcal running?)"
        }
        Write-Output "Installed hexcal $($got.Version) to $dest."
        Write-Output '  sha256: verified'
        Write-Output "  $($got.SigNote)"
        if ($env:HEXCAL_NO_MODIFY_PATH -eq '1') {
            Write-Output "Add $dir to your user PATH to run hexcal from any terminal."
        } elseif (Add-UserPath $dir) {
            Write-Output "Added $dir to your user PATH; open a new terminal to use hexcal."
        }
        $other = @(Get-Command hexcal -All -ErrorAction SilentlyContinue | Where-Object {
            $_.Source -and ((Split-Path $_.Source -Parent).TrimEnd('\') -ne $dir.TrimEnd('\'))
        })
        foreach ($o in $other) { Write-Output "Note: another hexcal at $($o.Source) comes first on PATH." }
        Write-Output 'Next: run `hexcal doctor` to check the connection to the Hexcal app.'
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Install-Hexcal
