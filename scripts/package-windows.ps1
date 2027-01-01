#requires -Version 7.2
param([string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64') {
    throw 'Run the Windows x64 packager with x64 PowerShell'
}
$root = Split-Path $PSScriptRoot -Parent
if (!$OutputDirectory) { $OutputDirectory = Join-Path $root '_build/dist' }
$out = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$version = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'moon.mod')), '(?m)^version = "([^"]+)"').Groups[1].Value
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid release version in moon.mod' }
$name = "suzhi-check-$version-windows-x64.zip"
$build = [IO.Directory]::CreateDirectory((Join-Path $root '_build')).FullName
$scratch = [IO.Directory]::CreateDirectory((Join-Path $build ('release-' + [guid]::NewGuid().ToString('N')))).FullName
function Digest([byte[]]$Bytes) {
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}
# Sort ZIP paths ordinally and normalize line endings independent of git checkout settings.
$files = [Collections.Generic.SortedDictionary[string,byte[]]]::new([StringComparer]::Ordinal)
function Add-Text([string]$Name, [string]$Source) {
    $content = [IO.File]::ReadAllText($Source).Replace([string][char]13 + [char]10, [string][char]10)
    $files.Add($Name, [Text.Encoding]::UTF8.GetBytes($content))
}
try {
    # MSVC normally places the current time in the PE header.
    $previousLink = $env:_LINK_
    try {
        $env:_LINK_ = ($previousLink + ' /Brepro').Trim()
        $exe = & (Join-Path $PSScriptRoot 'build-native.ps1') -Release
    } finally { $env:_LINK_ = $previousLink }
    $files.Add('suzhi-check.exe', [IO.File]::ReadAllBytes($exe))
    Add-Text 'README.md' (Join-Path $root 'distribution/README.md')
    Add-Text 'LICENSE' (Join-Path $root 'LICENSE')
    $sdk = if ($env:MOON_HOME) { $env:MOON_HOME } else { Split-Path (Split-Path (Get-Command moon -CommandType Application).Source) }
    Add-Text 'licenses/MoonBit-core-NOTICE.txt' (Join-Path $sdk 'lib/core/NOTICE')
    Add-Text 'licenses/MoonBit-core-LICENSE.txt' (Join-Path $sdk 'lib/core/LICENSE')
    Add-Text 'licenses/Unicode-3.0.txt' (Join-Path $root 'distribution/Unicode-3.0.txt')
    $samples = @(
        'basic/graph.json','basic/chain.json','basic/ir/D01.json',
        'basic/graph-wrong-row.json','basic/chain-wrong-row.json',
        'refs/refs.json','refs/issues.json','refs/ir/handbook.json',
        'multistep/graph.json','multistep/chain.json','multistep/ir/report.json','multistep/expected-report.json'
    )
    foreach ($sample in $samples) {
        Add-Text "examples/$sample" (Join-Path $root "examples/$sample")
    }
    $manifest = @(foreach ($entry in $files.GetEnumerator()) { "$(Digest $entry.Value)  $($entry.Key)" }) -join [char]10
    $files.Add('SHA256SUMS', [Text.Encoding]::UTF8.GetBytes($manifest + [char]10))
    $archivePath = Join-Path $scratch $name
    $zip = [IO.Compression.ZipFile]::Open($archivePath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($entry in $files.GetEnumerator()) {
            $item = $zip.CreateEntry($entry.Key, [IO.Compression.CompressionLevel]::Optimal)
            $item.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $item.ExternalAttributes = 0
            $stream = $item.Open()
            try { $stream.Write($entry.Value) } finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }
    $unpacked = Join-Path $scratch 'unpacked'
    [IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $unpacked)
    foreach ($row in [IO.File]::ReadAllLines((Join-Path $unpacked 'SHA256SUMS'))) {
        $hash, $relative = $row -split '  ',2
        if ((Get-FileHash -LiteralPath (Join-Path $unpacked $relative)).Hash -ne $hash) { throw "Checksum mismatch: $relative" }
    }
    Push-Location -LiteralPath $unpacked
    try {
        foreach ($suffix in @('', '-wrong-row')) {
            $output = & ./suzhi-check.exe verify --graph "examples/basic/graph$suffix.json" --ir-dir examples/basic/ir --chain "examples/basic/chain$suffix.json" --format json
            $exitCode = $LASTEXITCODE
            $result = $output | ConvertFrom-Json
            if (!$suffix) {
                if ($exitCode -ne 0 -or $result.status -ne 'pass') { throw 'Unpacked J108 smoke test failed' }
            } else {
                $diff = @($result.steps[0].checks | Where-Object code -eq 'QUOTE_MISMATCH')
                if ($exitCode -ne 1 -or $diff.Count -ne 1 -or $diff[0].cite -cne '里程碑!J109' -or $diff[0].observed -cne '周五复核库存') {
                    throw 'Unpacked J109 smoke test failed'
                }
            }
        }
        $output = & ./suzhi-check.exe verify-refs --refs examples/refs/refs.json --ir-dir examples/refs/ir --format json
        $exitCode = $LASTEXITCODE
        $result = $output | ConvertFrom-Json
        if ($exitCode -ne 0 -or $result.summary.pass -ne 2 -or $result.refs[0].span.raw_quote -cne "集合点`n设在 2 号门") {
            throw 'Unpacked excerpt verification failed'
        }
    } finally { Pop-Location }
    $destination = Join-Path $out $name
    $zipHash = (Get-FileHash -LiteralPath $archivePath).Hash.ToLowerInvariant()
    [IO.File]::Copy($archivePath, $destination, $true)
    [IO.File]::WriteAllText("$destination.sha256", "$zipHash  $name" + [char]10)
    Write-Output "$zipHash  $destination"
} finally {
    if ([IO.Path]::GetDirectoryName($scratch) -eq $build -and [IO.Path]::GetFileName($scratch) -match '^release-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}

# The J109 child deliberately returns 1. Publish the packager's own success
# after extraction, checksum verification and all expected child exits.
exit 0
