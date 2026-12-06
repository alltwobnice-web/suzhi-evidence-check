#requires -Version 7.0
param([switch]$Release)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$options = @()
if ($Release) {
    $options = @('--release','--strip','--target-dir',(Join-Path $root '_build/package-native'))
}
$output = & moon -C $root build cmd/check --target native --output-json @options
if ($LASTEXITCODE -ne 0) { throw 'MoonBit native build failed' }
$artifacts = @($output | Where-Object { $_.StartsWith('{') } | ConvertFrom-Json |
    Where-Object { $_.'$message_type' -eq 'artifact' -and $_.package -eq 'alltwobnice-web/evidence-check/cmd/check' -and $_.target_backend -eq 'native' })
if ($artifacts.Count -ne 1) { throw 'Expected one native check executable from moon build' }
$artifacts[0].path
