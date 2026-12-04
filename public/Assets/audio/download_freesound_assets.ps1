$ErrorActionPreference = 'Stop'

Write-Host 'Freesound API key is required for searching CC0 sounds.' -ForegroundColor Cyan
Write-Host 'Request a key at https://freesound.org/apiv2/apply' -ForegroundColor Cyan
$secureKey = Read-Host 'Paste your Freesound API key' -AsSecureString
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)

try {
    $env:FREESOUND_API_TOKEN = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    py (Join-Path $PSScriptRoot 'download_freesound_assets.py')
    if ($LASTEXITCODE -ne 0) {
        throw "Freesound download failed with exit code $LASTEXITCODE"
    }
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    Remove-Item Env:FREESOUND_API_TOKEN -ErrorAction SilentlyContinue
}