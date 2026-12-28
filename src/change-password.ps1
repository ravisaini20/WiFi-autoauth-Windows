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
