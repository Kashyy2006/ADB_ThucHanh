param(
    [switch]$InstallDeps
)
$ErrorActionPreference = 'Stop'
$appDir = $PSScriptRoot

if ($InstallDeps) {
    python -m pip install -r (Join-Path $appDir 'requirements.txt')
}

streamlit run (Join-Path $appDir 'main.py') `
    --theme.base light `
    --theme.primaryColor "#2B6CB0" `
    --theme.backgroundColor "#ECF0F5" `
    --theme.secondaryBackgroundColor "#FFFFFF" `
    --theme.textColor "#1F2937"
