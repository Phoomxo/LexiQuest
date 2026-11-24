#Requires -Version 5.1
Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path (
    Split-Path -Parent $PSScriptRoot
) 'verify-apk-model-runtime.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
    Write-Error 'verify-apk-model-runtime.ps1 is missing.'
}

$source = Get-Content -LiteralPath $scriptPath -Raw -Encoding utf8
$required = @(
    'A162D1DDBDAD87C002B7EC7EB31A703F2761335E693F292F94091B3569D8AA37',
    'lib/arm64-v8a/libLiteRt.so',
    'lib/armeabi-v7a/libLiteRt.so',
    'lib/x86_64/libLiteRt.so',
    'libtensorflowlite_jni.so',
    'libtensorflowlite_gpu_jni.so',
    'libtflite_custom_ops.so',
    "ValidateSet('Auto', 'Debug', 'Release')",
    'RelWithDebInfo',
    '49C839082F66345330EAFE55A76AAFDFBD83A0CBF43018917C96372948A58D87',
    'D5D52DF4FC9A7B8EC61A044E30FDCA4E48E4E33DB9AA8582432F67A390E2997C',
    '534EBF9C6E5B201BFB11B6F165B8DEAC0C8F8B15DF1F5DAE4A2327437FBCA338',
    '4C375D4001CD0EA17B7793EC1A8E59CBF0A189F2553FB07C88C866DDC3F354A1',
    '427F8C1784139A84EB2EE7C3FDA0964E6A7FA9441C5CFADB96991F46257E7F6A',
    'F0C7A82F88ABA4C1FD84A286D4C0E345E90D150C7EB069AE22CFCD11904B6A8C',
    'Get-FileHash',
    'Unexpected model runtime libraries or ABIs',
    'GPU accelerator libraries must not be packaged'
)
foreach ($needle in $required) {
    if (-not $source.Contains($needle)) {
        Write-Error ("Missing APK runtime integrity contract: {0}" -f $needle)
    }
}
if ($source -match '\bwhile\s*\(' -or $source -match '\bfor\s*\(\s*;\s*;') {
    Write-Error 'APK runtime verification must not contain an unbounded retry loop.'
}

Write-Host 'verify-apk-model-runtime contract: PASS' -ForegroundColor Green
exit 0
