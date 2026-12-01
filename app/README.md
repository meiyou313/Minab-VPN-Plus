# Minab VPN Plus app

The Flutter UI for **Android**, **Android TV**, and **Windows** (forked from [armanlife/arman-vpn-client](https://github.com/armanlife/arman-vpn-client)). It is a client of the Go core's local dashboard API (`core/doc/DASHBOARD.md`), authorized by the `X-Local-Token` header from `local-api.token` in the data folder.

## Windows

- The app starts the core as a child process, `core\minab-vpn-plus-core.exe -app -data-dir <data>`, and stops it on quit (`POST /api/app/exit`, then closing stdin).
- Supports **System Proxy**, **Proxy-only**, and **TUN** modes (`core\minab-vpn-plus-tun.exe`).
- Settings and accounts stay in `user-data` beside the executable (`%LOCALAPPDATA%\Programs\Minab VPN Plus\user-data` for installed builds, or beside the portable executable).
- App preferences (language, theme, close action) are stored in `<data>/app-settings.json`; VPN and background monitoring (`Smart Auto-Failover` / `Auto-Reconnect`) settings live in Go core `config.json`.

## Android

- The Go core (`core/mobile` compiled via gomobile to `android/app/libs/core.aar`) runs inside Android's `CoreService` foreground `VpnService`.
- Because monitoring lives inside the Go core, Smart Auto-Failover and Auto-Reconnect keep working across UI navigation and while the screen is off.
- Supports **VPN mode** (using `hev-socks5-tunnel`), **Proxy-only mode**, per-app split tunneling, Quick Settings tile, and Android TV remote navigation.

## Languages and verification

- Includes English (`app_en.arb`), Persian (`app_fa.arb`, RTL without hamza/tanween marks — verified by `test/persian_text_test.dart`), and 13 additional locales.
- CI checks `flutter analyze` and `flutter test` on GitHub Actions.
