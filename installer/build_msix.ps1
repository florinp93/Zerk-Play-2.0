$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
$version = ((Get-Content pubspec.yaml | Select-String '^version:\s*(\d+\.\d+\.\d+)').Matches[0].Groups[1].Value) + '.0'
flutter build windows --release --dart-define=MS_STORE=true
if ($LASTEXITCODE) { exit $LASTEXITCODE }
dart run msix:create --version $version
if ($LASTEXITCODE) { exit $LASTEXITCODE }
Get-Item (Join-Path $root 'build\msix\ZerkPlay-Store.msix')
