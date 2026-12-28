param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$task = 'autologin-script'
$desktop = [Environment]::GetFolderPath('Desktop')
$link = Join-Path $desktop 'WiFi AutoLogin Settings.lnk'
$oldLink = Join-Path $desktop 'Change College WiFi Password.lnk'

function Stop-Monitor {
    if (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $task }
    $path = Join-Path $PSScriptRoot 'monitor.ps1'
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -and $_.CommandLine.TrimEnd(' ', '"').EndsWith($path, [StringComparison]::OrdinalIgnoreCase) } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

Stop-Monitor
if (Test-Path $oldLink) { Remove-Item $oldLink }

if ($Uninstall) {
    if (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $task -Confirm:$false
    }
    if (Test-Path $link) { Remove-Item $link }
    cmdkey.exe /delete:autologin-script:college-firewall | Out-Null
    foreach ($f in 'common.ps1', 'monitor.ps1', 'change-password.ps1', 'config.json', 'autologin.log', 'autologin.log.old', 'last-login-page.html', 'install.ps1') {
        $p = Join-Path $PSScriptRoot $f
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p }
    }
    'Removed.'
    return
}

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
$s.TargetPath = $ps
$s.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSScriptRoot\change-password.ps1`""
$s.WorkingDirectory = $PSScriptRoot
$s.WindowStyle = 7
$s.IconLocation = "$env:SystemRoot\System32\shell32.dll,44"
$s.Description = 'Change the saved Wi-Fi login'
$s.Save()

$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" `
    -Argument "--headless `"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\monitor.ps1`""
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 5)
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
$reg = @{ TaskName = $task; Action = $action; Settings = $settings; Force = $true
    Description = 'Logs in to the network firewall again after it logs you out.' }
$logon = New-ScheduledTaskTrigger -AtLogOn -User ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
try { Register-ScheduledTask @reg -Trigger $logon, $trigger | Out-Null }
catch { Register-ScheduledTask @reg -Trigger $trigger | Out-Null }
Start-ScheduledTask -TaskName $task
'Installed.'
