@echo off
setlocal
title WiFi AutoLogin
set "SETUP_FILE=%~f0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SETUP_FILE); & ([scriptblock]::Create(($t -split '(?m)^#==(?:SETUP|FILES)==\r?$')[1]))"
set "RESULT=%ERRORLEVEL%"
if not defined AUTOLOGIN_QUIET pause
exit /b %RESULT%
#==SETUP==
$ErrorActionPreference = 'Stop'
try {
    $dir = Join-Path $env:USERPROFILE 'autologin-script'
    [void](New-Item -ItemType Directory -Force $dir)
    $parts = [regex]::Split($t, '(?m)^#==FILE (\S+)==\r?\n')
    for ($i = 1; $i -lt $parts.Count; $i += 2) {
        [IO.File]::WriteAllText((Join-Path $dir $parts[$i]), $parts[$i + 1], [Text.Encoding]::ASCII)
    }
    . (Join-Path $dir 'common.ps1')
    if (-not (Get-Portal) -or -not [AutoLogin.Native]::Load($CredTarget)) {
        & (Join-Path $dir 'change-password.ps1')
    }
    & (Join-Path $dir 'install.ps1')
    if (-not (Get-Portal) -or -not [AutoLogin.Native]::Load($CredTarget)) { Write-Host 'No login saved. Use the desktop shortcut to add it.' }
} catch {
    Write-Host "Setup failed: $($_.Exception.Message)"
    exit 1
}
#==FILES==
#==FILE common.ps1==
$CredTarget   = 'autologin-script:college-firewall'
$ProbeUrl     = 'http://www.msftconnecttest.com/connecttest.txt'
$ProbeText    = 'Microsoft Connect Test'
$LogFile      = Join-Path $PSScriptRoot 'autologin.log'
$ConfigFile   = Join-Path $PSScriptRoot 'config.json'
$LinkPattern  = 'https?://[^\s"''<>\\]+/(?:fgtauth|login)\?[0-9a-fA-F]{8,}'

if (-not ('AutoLogin.Native' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Net;
using System.Net.Security;
using System.Runtime.InteropServices;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace AutoLogin {
  public class Cred { public string User; public string Password; public long Stamp; }

  public static class Native {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct CREDENTIAL {
      public int Flags; public int Type; public string TargetName; public string Comment;
      public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
      public int BlobSize; public IntPtr Blob; public int Persist;
      public int AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
    }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredWriteW(ref CREDENTIAL c, int flags);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredReadW(string target, int type, int flags, out IntPtr c);
    [DllImport("advapi32.dll")]
    static extern void CredFree(IntPtr c);

    public static void Save(string target, string user, string password) {
      byte[] b = Encoding.Unicode.GetBytes(password);
      IntPtr p = Marshal.AllocHGlobal(b.Length);
      try {
        Marshal.Copy(b, 0, p, b.Length);
        CREDENTIAL c = new CREDENTIAL();
        c.Type = 1; c.TargetName = target; c.UserName = user;
        c.Blob = p; c.BlobSize = b.Length; c.Persist = 2;
        if (!CredWriteW(ref c, 0)) throw new Win32Exception(Marshal.GetLastWin32Error());
      } finally {
        for (int i = 0; i < b.Length; i++) Marshal.WriteByte(p, i, 0);
        Marshal.FreeHGlobal(p);
      }
    }

    public static Cred Load(string target) {
      IntPtr p;
      if (!CredReadW(target, 1, 0, out p)) return null;
      try {
        CREDENTIAL c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
        Cred r = new Cred();
        r.User = c.UserName;
        r.Password = c.BlobSize > 0 ? Marshal.PtrToStringUni(c.Blob, c.BlobSize / 2) : "";
        r.Stamp = ((long)c.LastWritten.dwHighDateTime << 32) | (uint)c.LastWritten.dwLowDateTime;
        return r;
      } finally { CredFree(p); }
    }
  }

  public static class CertCheck {
    public static bool Learn;
    public static string Name, Thumb, SeenName, SeenThumb;
    public static bool SeenTrusted;
    public static void Enable() { ServicePointManager.ServerCertificateValidationCallback = Check; }
    static bool Check(object s, X509Certificate cert, X509Chain chain, SslPolicyErrors e) {
      if (cert == null) return false;
      X509Certificate2 c = new X509Certificate2(cert);
      string n = c.GetNameInfo(X509NameType.DnsName, false);
      bool trusted = (e & ~SslPolicyErrors.RemoteCertificateNameMismatch) == SslPolicyErrors.None;
      if (Learn) { SeenName = n; SeenThumb = c.Thumbprint; SeenTrusted = trusted; return true; }
      if (!String.IsNullOrEmpty(Thumb)) return c.Thumbprint == Thumb;
      return trusted && !String.IsNullOrEmpty(Name) && String.Equals(n, Name, StringComparison.OrdinalIgnoreCase);
    }
  }
}
'@
}
[AutoLogin.CertCheck]::Enable()
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::Expect100Continue = $false
Add-Type -AssemblyName System.Web

function Write-Log([string]$Text) {
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 500KB) {
        Move-Item $LogFile "$LogFile.old" -Force
    }
    Add-Content -Path $LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Text) -Encoding UTF8
}

function Invoke-Portal([string]$Url, [string]$Body, [int]$TimeoutMs = 8000) {
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Proxy = $null
    $req.Timeout = $TimeoutMs
    $req.ReadWriteTimeout = $TimeoutMs
    $req.AllowAutoRedirect = $false
    $req.KeepAlive = $false
    $req.UserAgent = 'Mozilla/5.0'
    if ($Body) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
        $req.Method = 'POST'
        $req.ContentType = 'application/x-www-form-urlencoded'
        $req.ContentLength = $bytes.Length
        $out = $req.GetRequestStream(); $out.Write($bytes, 0, $bytes.Length); $out.Close()
    }
    try { $res = $req.GetResponse() }
    catch [Net.WebException] {
        if (-not $_.Exception.Response) { throw }
        $res = $_.Exception.Response
    }
    try {
        $reader = New-Object IO.StreamReader($res.GetResponseStream())
        [pscustomobject]@{
            Status = [int]$res.StatusCode; Location = $res.Headers['Location']; Content = $reader.ReadToEnd()
        }
    } finally { $res.Close() }
}

function Test-Online {
    try { (Invoke-Portal $ProbeUrl -TimeoutMs 5000).Content.Trim() -eq $ProbeText } catch { $false }
}

function Get-Portal {
    $p = $null
    if (Test-Path -LiteralPath $ConfigFile) { try { $p = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json } catch {} }
    [AutoLogin.CertCheck]::Name = "$($p.CertName)"
    [AutoLogin.CertCheck]::Thumb = "$($p.CertThumb)"
    if ($p.Url) { $p }
}

function Save-Portal($Portal) {
    $Portal | Select-Object Url, CertName, CertThumb | ConvertTo-Json | Set-Content -LiteralPath $ConfigFile -Encoding UTF8
}

function Test-PortalUrl([string]$Url, $Portal) {
    $u = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$u)) { return $false }
    if ($u.Scheme -eq 'https') { return $true }
    $saved = [Uri]$Portal.Url
    $u.Scheme -eq 'http' -and $saved.Scheme -eq 'http' -and $u.Host -eq $saved.Host
}

function Find-PortalLink([string[]]$Sources) {
    foreach ($source in $Sources) {
        try { $r = Invoke-Portal $source -TimeoutMs 4000 } catch { continue }
        $m = [regex]::Match("$($r.Location) $($r.Content)", $LinkPattern)
        if ($m.Success) { return $m.Value }
    }
}

function Find-LoginUrl($Portal) {
    $a = ([Uri]$Portal.Url).Authority
    foreach ($source in $ProbeUrl, "http://$a/", "https://$a/") {
        $link = Find-PortalLink $source
        if ($link -and (Test-PortalUrl $link $Portal)) { return $link }
    }
}

function Get-NearbyRouters {
    $list = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object NextHop)
    $context = [Threading.SynchronizationContext]::Current
    [Threading.SynchronizationContext]::SetSynchronizationContext($null)
    $tasks = 1..5 | ForEach-Object {
        (New-Object Net.NetworkInformation.Ping).SendPingAsync('8.8.8.8', 800, [byte[]](1..8), (New-Object Net.NetworkInformation.PingOptions($_, $true)))
    }
    try { [void][Threading.Tasks.Task]::WaitAll($tasks, 3000) } catch {}
    [Threading.SynchronizationContext]::SetSynchronizationContext($context)
    $list += $tasks | Where-Object { $_.Status -eq 'RanToCompletion' -and $_.Result.Address } | ForEach-Object { "$($_.Result.Address)" }
    $list | Where-Object { $_ -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)' } | Select-Object -Unique
}

function Find-Portal {
    [AutoLogin.CertCheck]::Learn = $true
    try {
        $link = Find-PortalLink $ProbeUrl
        if (-not $link) {
            $open = foreach ($h in Get-NearbyRouters) { foreach ($p in 1000, 1003) {
                $c = New-Object Net.Sockets.TcpClient
                [pscustomobject]@{ Address = "${h}:$p"; Client = $c; Task = $c.ConnectAsync($h, $p) }
            } }
            if ($open) { Start-Sleep -Milliseconds 1200 }
            foreach ($o in $open) {
                $ready = $o.Task.Status -eq 'RanToCompletion'
                $o.Client.Close()
                if ($ready -and -not $link) { $link = Find-PortalLink "http://$($o.Address)/", "https://$($o.Address)/" }
            }
        }
        if ($link) { ([Uri]$link).GetLeftPart([UriPartial]::Authority) }
    } finally { [AutoLogin.CertCheck]::Learn = $false }
}

function Resolve-Portal([string]$Text) {
    $Text = $Text.Trim()
    if ($Text -notmatch '^https?://') { $Text = "http://$Text" }
    $u = $null
    if (-not [Uri]::TryCreate($Text, [UriKind]::Absolute, [ref]$u) -or -not $u.Host) { return }
    $sources = @("$($u.Scheme)://$($u.Host):$($u.Port)/", "$(if ($u.Scheme -eq 'http') { 'https' } else { 'http' })://$($u.Host):$($u.Port)/")
    if ($u.IsDefaultPort) { $sources = @("http://$($u.Host):1000/", "https://$($u.Host):1003/") + $sources }
    [AutoLogin.CertCheck]::Learn = $true
    try {
        $link = Find-PortalLink $sources
        if (-not $link -and $Text -match $LinkPattern) { $link = $Text }
        $origin = $(if ($link) { [Uri]$link } else { $u }).GetLeftPart([UriPartial]::Authority)
        [AutoLogin.CertCheck]::SeenThumb = $null
        $reached = $false
        try { [void](Invoke-Portal "$origin/" -TimeoutMs 5000); $reached = $true } catch {}
        $thumb = [AutoLogin.CertCheck]::SeenThumb
        $trusted = $thumb -and [AutoLogin.CertCheck]::SeenTrusted -and [AutoLogin.CertCheck]::SeenName
        $https = $origin -like 'https:*'
        [pscustomobject]@{
            Url = $origin; Known = [bool]$link; Https = $https
            Reached = $(if ($https) { [bool]$thumb } else { $reached -or [bool]$link })
            CertName = $(if ($https -and $trusted) { [AutoLogin.CertCheck]::SeenName } else { '' })
            CertThumb = $(if ($https -and -not $trusted) { $thumb } else { '' })
        }
    } finally { [AutoLogin.CertCheck]::Learn = $false }
}

function Get-LoginForm([string]$Html, [string]$PageUrl) {
    $form = [regex]::Match($Html, '(?is)<form\b([^>]*)>(.*?)</form>')
    if (-not $form.Success) { return }
    $attr = {
        param($tag, $name)
        $m = [regex]::Match($tag, "(?is)(?<![\w-])$name\s*=\s*(?:""([^""]*)""|'([^']*)'|([^\s>]+))")
        if ($m.Success) { [Web.HttpUtility]::HtmlDecode($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value) }
    }
    $fields = [ordered]@{}; $userField = $null; $passField = $null
    foreach ($i in [regex]::Matches($form.Groups[2].Value, '(?is)<input\b[^>]*>')) {
        $name = & $attr $i.Value 'name'
        if (-not $name) { continue }
        $type = "$(& $attr $i.Value 'type')".ToLower()
        if ($type -eq 'password') { if (-not $passField) { $passField = $name } }
        elseif ($type -in '', 'text', 'email') { if (-not $userField) { $userField = $name } }
        elseif ($type -eq 'hidden') { $fields[$name] = "$(& $attr $i.Value 'value')" }
    }
    if (-not $userField -or -not $passField -or -not $fields.Contains('magic')) { return }
    $action = "$(& $attr $form.Groups[1].Value 'action')"
    $target = if ($action) { (New-Object Uri((New-Object Uri($PageUrl)), $action)).AbsoluteUri } else { $PageUrl }
    [pscustomobject]@{ Action = $target; Fields = $fields; UserField = $userField; PassField = $passField }
}

function Invoke-Login($Cred, $Portal) {
    try {
        $url = Find-LoginUrl $Portal
        if (-not $url) { return 'noportal' }
        $page = Invoke-Portal $url
        $form = Get-LoginForm $page.Content $url
        if (-not $form) {
            Set-Content (Join-Path $PSScriptRoot 'last-login-page.html') $page.Content -Encoding UTF8
            Write-Log "Login form not recognised (HTTP $($page.Status)); page saved to last-login-page.html"
            return 'error'
        }
        if (-not (Test-PortalUrl $form.Action $Portal)) { Write-Log 'Login form points to an unexpected address; stopped.'; return 'error' }
        $form.Fields[$form.UserField] = $Cred.User
        $form.Fields[$form.PassField] = $Cred.Password
        $body = ($form.Fields.GetEnumerator() | ForEach-Object {
            [Uri]::EscapeDataString($_.Key) + '=' + [Uri]::EscapeDataString($_.Value) }) -join '&'
        $reply = Invoke-Portal $form.Action $body
        for ($n = 0; $n -lt 3; $n++) {
            if (Test-Online) { return 'ok' }
            Start-Sleep -Seconds 1
        }
        if (Get-LoginForm $reply.Content $form.Action) { return 'rejected' }
        Write-Log "Login sent (HTTP $($reply.Status)) but the internet is still not reachable."
        return 'error'
    } catch {
        for ($e = $_.Exception; $e; $e = $e.InnerException) {
            if ($e -is [Net.WebException] -and $e.Status -eq 'TrustFailure') { Write-Log 'Login page certificate does not match the saved one.'; return 'untrusted' }
        }
        Write-Log "Login error: $($_.Exception.Message)"
        return 'error'
    }
}
#==FILE monitor.ps1==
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
#==FILE change-password.ps1==
param([string]$Message = 'Enter your Wi-Fi login details.')
. (Join-Path $PSScriptRoot 'common.ps1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$title = 'WiFi AutoLogin'

$form = New-Object Windows.Forms.Form -Property @{
    Text = $title; ClientSize = '430,255'; StartPosition = 'CenterScreen'
    FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false; TopMost = $true
    Font = New-Object Drawing.Font('Segoe UI', 9)
}
$info = New-Object Windows.Forms.Label -Property @{ Text = $Message; Location = '15,10'; Size = '400,34' }
$lblL = New-Object Windows.Forms.Label -Property @{ Text = 'Login page'; Location = '15,55'; Size = '80,20' }
$page = New-Object Windows.Forms.TextBox -Property @{ Location = '100,52'; Size = '230,24' }
$find = New-Object Windows.Forms.Button -Property @{ Text = 'Detect'; Location = '336,50'; Size = '79,27' }
$note = New-Object Windows.Forms.Label -Property @{ Location = '100,80'; Size = '315,32'; ForeColor = 'DimGray' }
$lblU = New-Object Windows.Forms.Label -Property @{ Text = 'User ID'; Location = '15,120'; Size = '80,20' }
$user = New-Object Windows.Forms.TextBox -Property @{ Location = '100,117'; Size = '315,24' }
$lblP = New-Object Windows.Forms.Label -Property @{ Text = 'Password'; Location = '15,154'; Size = '80,20' }
$pass = New-Object Windows.Forms.TextBox -Property @{ Location = '100,151'; Size = '315,24'; UseSystemPasswordChar = $true }
$show = New-Object Windows.Forms.CheckBox -Property @{ Text = 'Show password'; Location = '100,180'; Size = '200,22' }
$save = New-Object Windows.Forms.Button -Property @{ Text = 'Save'; Location = '240,212'; Size = '84,30' }
$quit = New-Object Windows.Forms.Button -Property @{ Text = 'Cancel'; Location = '331,212'; Size = '84,30'; DialogResult = 'Cancel' }

$saved = [AutoLogin.Native]::Load($CredTarget)
if ($saved) { $user.Text = $saved.User }
$portal = Get-Portal
if ($portal) { $page.Text = $portal.Url }

function Show-Message([string]$Text, [string]$Buttons = 'OK') {
    [Windows.Forms.MessageBox]::Show($form, $Text, $title, $Buttons)
}

function Set-Busy([bool]$Busy, [string]$Text) {
    $note.Text = $Text
    $find.Enabled = -not $Busy; $save.Enabled = -not $Busy
    $form.UseWaitCursor = $Busy
    $form.Refresh()
}

function Start-Detect {
    Set-Busy $true 'Looking for the login page...'
    $url = $null
    try { $url = Find-Portal } catch {}
    if ($url) { $page.Text = $url; Set-Busy $false 'Login page found.' }
    else { Set-Busy $false 'Not found. Paste the address of your login page.' }
}

$show.Add_CheckedChanged({ $pass.UseSystemPasswordChar = -not $show.Checked })
$find.Add_Click({ Start-Detect })
$save.Add_Click({
    $name = $user.Text.Trim()
    $secret = $pass.Text
    if (-not $secret -and $saved -and $saved.User -eq $name) { $secret = $saved.Password }
    if (-not $page.Text.Trim() -or -not $name -or -not $secret) {
        [void](Show-Message 'Fill in all three fields.')
        return
    }
    Set-Busy $true 'Checking the login page...'
    $found = Resolve-Portal $page.Text
    Set-Busy $false ''
    if (-not $found -or -not $found.Reached) {
        [void](Show-Message 'That login page could not be reached. Check the address and that you are connected to your institute network.')
        return
    }
    $warn = @()
    if (-not $found.Known) { $warn += 'This does not look like a FortiGate login page.' }
    if (-not $found.Https) { $warn += 'This login page is not encrypted, so others on the network could read your password.' }
    elseif ($found.CertThumb) { $warn += 'This login page uses a private certificate that Windows cannot verify.' }
    if ($warn -and (Show-Message (($warn + "Continue only if you are on your own institute network.`n`n$($found.Url)") -join "`n`n") 'YesNo') -ne 'Yes') { return }
    try {
        Save-Portal $found
        [AutoLogin.Native]::Save($CredTarget, $name, $secret)
        Write-Log 'Saved login was updated.'
        [void](Show-Message 'Saved.')
        $form.Close()
    } catch { [void](Show-Message "Could not save: $($_.Exception.Message)") }
})
$form.AcceptButton = $save
$form.CancelButton = $quit
$form.Controls.AddRange(@($info, $lblL, $page, $find, $note, $lblU, $user, $lblP, $pass, $show, $save, $quit))
$form.Add_Shown({
    $form.Activate()
    if ($saved) { $note.Text = 'Leave the password empty to keep the saved one.' }
    if (-not $page.Text) { Start-Detect }
    if (-not $page.Text) { [void]$page.Focus() } elseif (-not $user.Text) { [void]$user.Focus() } else { [void]$pass.Focus() }
})
[void]$form.ShowDialog()
#==FILE install.ps1==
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
#==FILE uninstall.cmd==
@echo off
title Remove WiFi AutoLogin
cd /d "%TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -Uninstall
if errorlevel 1 (
  echo Something went wrong. See the message above.
  if not defined AUTOLOGIN_QUIET pause
  exit /b 1
)
if not defined AUTOLOGIN_QUIET pause
(goto) 2>nul & del "%~f0" & rd "%~dp0." 2>nul
