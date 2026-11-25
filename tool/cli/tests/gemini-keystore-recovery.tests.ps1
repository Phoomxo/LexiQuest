#Requires -Version 5.1
Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$storePath = Join-Path $repoRoot 'lib/features/gemini/data/secure_gemini_settings_store.dart'
$store = Get-Content -LiteralPath $storePath -Raw -Encoding utf8
$options = [regex]::Match($store, 'const lexiQuestGeminiAndroidOptions = AndroidOptions\((?<options>[^)]*)\);')

foreach ($field in @('resetOnError', 'migrateOnAlgorithmChange')) {
    if ($options.Groups['options'].Value -notmatch "(?m)^\s*${field}:\s*false\s*,") {
        throw "Keystore recovery must explicitly disable $field to prevent recursive recovery."
    }
}
if ($store -notmatch 'aOptions:\s*lexiQuestGeminiAndroidOptions\b') {
    throw 'The default Gemini storage must use the recovery-safe Android options.'
}

Write-Host 'gemini-keystore-recovery contract: PASS' -ForegroundColor Green
exit 0
