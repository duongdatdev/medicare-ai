[CmdletBinding()]
param(
    [string]$ApiConfig = 'api.local.json'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $root
try {
    $config = (Resolve-Path -LiteralPath $ApiConfig).Path
    $settings = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    $uri = $null
    if (-not [Uri]::TryCreate([string]$settings.API_BASE, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https') {
        throw 'Release builds require an HTTPS API_BASE in the local configuration.'
    }

    # Do not pass --no-pub here. Flutter must regenerate platform tooling in
    # release mode to omit dev-only native plugins such as integration_test.
    flutter build apk --release "--dart-define-from-file=$config"
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter release build failed (exit $LASTEXITCODE)."
    }

    $registrant = 'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java'
    if (Test-Path -LiteralPath $registrant) {
        if ((Get-Content -LiteralPath $registrant -Raw) -match 'dev\.flutter\.plugins\.integration_test\.IntegrationTestPlugin') {
            throw 'Release plugin registrant unexpectedly contains integration_test.'
        }
    }

    $apk = Get-Item -LiteralPath 'build/app/outputs/flutter-apk/app-release.apk'
    Write-Host "Release APK: $($apk.FullName)"
    Get-FileHash -LiteralPath $apk.FullName -Algorithm SHA256 | Format-List Hash
}
finally {
    Pop-Location
}
