<div align="center">

**🇺🇸 English** &nbsp;/&nbsp; [🇮🇷 فارسی](docs/readme/README_fa.md)

</div>
<br>

<p align="center"><img src="docs/images/logo.png" width="128" alt="Minab VPN Plus"></p>

<h1 align="center">Minab VPN Plus</h1>

> **Source attribution:** Based on [armanlife/arman-vpn-client](https://github.com/armanlife/arman-vpn-client) (GPLv3).

<div align="center">

[![Downloads](https://img.shields.io/github/downloads/meiyou313/Minab-VPN-Plus/total?style=flat-square&logo=github&label=Downloads)](https://github.com/meiyou313/Minab-VPN-Plus/releases)
[![Last Version](https://img.shields.io/github/v/release/meiyou313/Minab-VPN-Plus?style=flat-square&label=Version)](https://github.com/meiyou313/Minab-VPN-Plus/releases/latest)
[![License](https://img.shields.io/github/license/meiyou313/Minab-VPN-Plus?style=flat-square&label=License)](LICENSE)

</div>

## Overview

**Minab VPN Plus** is an open-source VPN client for **Android**, **Android TV**, and **Windows** built on a shared Go core and Flutter UI. It routes traffic over secure HTTP/1.1, HTTP/2, and HTTP/3 tunnels with multi-account management, real-delay server testing, smart routing, and automatic background connection recovery.

## Location Monitoring Features (Smart Auto-Failover & Auto-Reconnect)

Both monitoring options live side by side in the **Location** screen and run directly inside the Go core service, so they continue working across page switches and in the background on Android (including when the screen is off):

- **Smart Auto-Failover**
  - Select multiple candidate countries from the server list after running a Real Delay test.
  - Set a check interval between **5 seconds and 2 minutes**.
  - Configure the **confirmation test count per server** (`1` to `5`, default `2`) so a brief hiccup does not cause an unnecessary switch.
  - Periodically runs a real connection test on the active tunnel while concurrently refreshing live Real Delay pings for all selected failover servers.
  - When an outage is confirmed, automatically rotates to the healthy selected server with the **lowest live ping**.
- **Auto-Reconnect**
  - Independent toggle and check interval (**5 seconds to 2 minutes**).
  - Periodically runs real connection tests on the connected tunnel and confirms outages with **2 quick consecutive failed tests**.
  - Quickly resets the active tunnel and reconnects to the **exact same server**.
- **Working Together**
  - When both Smart Auto-Failover and Auto-Reconnect are enabled, a confirmed outage first tries reconnecting to the same server and verifies it; if that still fails, it immediately uses fresh background pings to switch to the lowest-ping healthy failover server.

## Additional Features

- **Platforms:** Android, Android TV (remote-friendly), and Windows (System Proxy, Proxy-only, and TUN mode).
- **Multi-account rotation:** Store multiple Firefox Accounts and switch automatically before hitting quota limits.
- **Smart routing:** Per-app proxy on Android, per-program bypass in Windows TUN mode, and custom domain/IP rules.
- **Network resilience:** TLS fragmentation, upstream SOCKS5 support, encrypted DNS (DoH), and [relay support](docs/relay/README.md).
- **Backup & languages:** Export/import encrypted account and configuration backups; full English and Persian (RTL) support plus 13 additional UI languages.

## 📥 Download

<table>
<thead>
<tr><th>System</th><th>Download</th></tr>
</thead>
<tbody>
<tr><td>Android</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-universal.apk"><img src="https://img.shields.io/badge/APK-Universal-1a7f37?logo=android&logoColor=white" alt="APK Universal"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-arm64-v8a.apk"><img src="https://img.shields.io/badge/APK-ARMv8-2da44e?logo=android&logoColor=white" alt="APK ARMv8"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-armeabi-v7a.apk"><img src="https://img.shields.io/badge/APK-ARMv7-4ac26b?logo=android&logoColor=white" alt="APK ARMv7"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-x86_64.apk"><img src="https://img.shields.io/badge/APK-x64-6fdd8b?logo=android&logoColor=white" alt="APK x64"></a></td></tr>
<tr><td>Android TV</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-universal.apk"><img src="https://img.shields.io/badge/APK-Universal-1a7f37?logo=android&logoColor=white" alt="APK Universal"></a></td></tr>
<tr><td>Windows</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Windows-Setup-x64.exe"><img src="https://img.shields.io/badge/Setup-x64-0550ae?logo=windows&logoColor=white" alt="Setup x64"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Windows-x64.zip"><img src="https://img.shields.io/badge/Portable-x64-0969da" alt="Portable x64"></a></td></tr>
</tbody>
</table>

**Which file should I download?**

- **Android / Android TV:** Choose **Universal** if unsure (works on all devices), or **ARMv8** for smaller APKs on modern phones.
- **Windows:** Choose **Setup** for a normal Windows installer, or **Portable** to run from any folder without installation.

## Cloud Builds (GitHub Actions)

Every push builds and runs Go and Flutter unit/widget tests in GitHub Actions (`.github/workflows/build.yml`). Release packages for Android (`APK`) and Windows (`Setup` + `Portable ZIP`) are built directly in the cloud via **Run workflow** or a `v*` release tag.

## License

Licensed under [GPLv3](LICENSE). Minab VPN Plus is an independent, unofficial client and is not affiliated with or endorsed by Mozilla.
