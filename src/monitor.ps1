. (Join-Path $PSScriptRoot 'common.ps1')

$created = $false
$mutex = New-Object Threading.Mutex($true, 'Local\autologin-script-monitor', [ref]$created)
if (-not $created) { exit }

$CheckEverySeconds = 60
$refusedStamp = 0
$refusals = 0
$askedForPassword = $false
$warnedCert = $false
$fastUntil = (Get-Date).AddMinutes(3)
Write-Log 'Monitor started.'

function Show-PasswordWindow([string]$Message) {
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File',
        "`"$(Join-Path $PSScriptRoot 'change-password.ps1')`"", '-Message', "`"$Message`"")
}

while ($true) {
    try {
        if (Test-Online) { $fastUntil = [datetime]::MinValue }
        else {
            $cred = [AutoLogin.Native]::Load($CredTarget)
            $portal = Get-Portal
            if (-not $cred -or -not $portal) {
                if (-not $askedForPassword -and (Find-PortalLink $ProbeUrl)) {
                    $askedForPassword = $true
                    Show-PasswordWindow 'Enter your login to turn on auto-login.'
                }
            } elseif ($cred.Stamp -ne $refusedStamp) {
                $result = Invoke-Login $cred $portal
                if ($result -ne 'noportal') { $fastUntil = [datetime]::MinValue }
                switch ($result) {
                    'ok'       { $refusals = 0; Write-Log 'Logged out by firewall; logged in again.' }
                    'untrusted' {
                        if (-not $warnedCert) {
                            $warnedCert = $true
                            Show-PasswordWindow 'This login page does not match the saved one. Save again only if you are on your own institute network.'
                        }
                    }
                    'rejected' {
                        $refusals++
                        Write-Log "Firewall refused the login (attempt $refusals of 2)."
                        if ($refusals -ge 2) {
                            $refusedStamp = $cred.Stamp; $refusals = 0
                            Show-PasswordWindow 'The firewall refused this login. Please check your password.'
                        }
                    }
                }
            }
            $cred = $null
        }
    } catch { Write-Log "Monitor error: $($_.Exception.Message)" }
    Start-Sleep -Seconds $(if ((Get-Date) -lt $fastUntil) { 5 } else { $CheckEverySeconds })
}
