$ErrorActionPreference = 'Stop'

$checks = @(
    @{ Name = 'rustc'; Args = @('--version') },
    @{ Name = 'cargo'; Args = @('--version') },
    @{ Name = 'wasm-pack'; Args = @('--version') },
    @{ Name = 'node'; Args = @('--version') },
    @{ Name = 'npm'; Args = @('--version') }
)

foreach ($check in $checks) {
    if (-not (Get-Command $check.Name -ErrorAction SilentlyContinue)) {
        Write-Error "$($check.Name) is not installed or not available on PATH."
    }
    & $check.Name @($check.Args)
}

rustup target list --installed | Select-String '^wasm32-unknown-unknown$' | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Installing wasm32-unknown-unknown target...'
    rustup target add wasm32-unknown-unknown
}