param([string]$Out = (Join-Path (Split-Path $PSScriptRoot) 'FortiGate-AutoLogin-Setup.cmd'))
$ErrorActionPreference = 'Stop'
$text = [IO.File]::ReadAllText("$PSScriptRoot\setup-header.cmd").TrimEnd() + "`n"
foreach ($f in 'common.ps1', 'monitor.ps1', 'change-password.ps1', 'install.ps1', 'uninstall.cmd') {
    $text += "#==FILE $f==`n" + [IO.File]::ReadAllText("$PSScriptRoot\$f").TrimEnd() + "`n"
}
$text = $text -replace "`r?`n", "`r`n"
if ($text -match '[^\x00-\x7F]') { throw 'Non-ASCII character found in the sources.' }
[IO.File]::WriteAllText($Out, $text, [Text.Encoding]::ASCII)
"Built $Out ($((Get-Item $Out).Length) bytes)"
