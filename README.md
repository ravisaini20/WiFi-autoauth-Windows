# WiFi autoauth-Windows

Some institute networks (like IITs/NITs/IACS/CSIR/ICMR/Universities) log you out often, sometimes every 30 minutes. This small Windows tool logs you back in with your own account, so you don't have to do it by hand.

## Download

**[Download for Windows (ZIP)](https://github.com/ravisaini20/WiFi-autoauth-Windows/releases/latest/download/FortiGate-AutoLogin.zip)** or [the setup file only](https://github.com/ravisaini20/WiFi-autoauth-Windows/releases/latest/download/FortiGate-AutoLogin-Setup.cmd)

Both files are also available under [Releases](https://github.com/ravisaini20/WiFi-autoauth-Windows/releases).

## Before you use it

I made this for my own use and am sharing it in case it helps others.

- **Check your institute's rules first.** Use it only if they allow automatic login. If you are not sure, ask your IT team.
- Use only your own account.
- Your PC stays logged in under your ID, so lock it (Win + L) when you step away.
- It comes with no warranty. You are responsible for how you use it.

This project is not affiliated with Fortinet.

## What it does and does not do

- It fills in the normal login page with your own user ID and password. It does not bypass the login, the firewall or any filter.
- Your login is saved only on your PC, in Windows Credential Manager, and is sent only to the login page you confirmed.
- Nothing is sent to me or to any tracking service.
- It keeps the login page address and a small activity log on your PC. The log does not contain your password.
- To see if you are online, it opens a Microsoft test page about once a minute. While looking for the login page, it may also ping 8.8.8.8 and check nearby routers.

If the login page does not use HTTPS, your password travels unencrypted, just as it does when you log in by hand. The tool warns you before saving.

## Install

Needs Windows 10 or 11.

1. [Download the ZIP](https://github.com/ravisaini20/WiFi-autoauth-Windows/releases/latest/download/FortiGate-AutoLogin.zip), extract it and run `FortiGate-AutoLogin-Setup.cmd`.
2. Check the login page. If it was not found, paste its address.
3. Enter your user ID and password, then click **Save**.

To change your login, use the **WiFi AutoLogin Settings** shortcut on your desktop.

## Uninstall

Run `uninstall.cmd` in `%USERPROFILE%\autologin-script`. This also deletes the saved login.

## Does not work with

- OTP, CAPTCHA, or Google/Microsoft sign-in
- Pages that ask you to accept terms before the login form
- Firewalls other than FortiGate (have not tried)

## Open source

All the code is in [`src`](https://github.com/ravisaini20/WiFi-autoauth-Windows/tree/main/src), so you can read exactly what it does. It is free to use under the [MIT License](LICENSE).

