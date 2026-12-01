# Minab VPN Plus core

Go VPN core for **Minab VPN Plus** (Android and Windows, forked from [armanlife/arman-vpn-client](https://github.com/armanlife/arman-vpn-client)). It manages accounts, Guardian ProxyPasses, HTTP/1.1 / HTTP/2 / HTTP/3 tunnels, routing/split-tunneling, Windows TUN service, local dashboard HTTP API, and background Smart Auto-Failover / Auto-Reconnect monitoring.

## Project layout

```text
cmd/minab-vpn-plus-core/   Desktop entrypoint and service commands
cmd/minab-vpn-plus-tun/    Windows privileged TUN service
mobile/                    gomobile Android bindings (CoreService)
internal/service/          Daemon, HTTP dashboard API (/api/*), background monitor
internal/proxy/            Account bridge, real-delay measurements, H2/H3 proxy sessions
internal/config/           config.json schema, validation, monitor defaults
internal/accounts/         Account storage, quota threshold, account rotation
internal/fxa/              Firefox Accounts auth
internal/guardian/         Guardian ProxyPass management
internal/serverlist/       Remote server list filters
internal/resolver/         DoH / DoT / plain DNS resolver
internal/routing/          Split tunneling / bypass rules
internal/tunstack/         gVisor TUN TCP/UDP stack
internal/update/           Signed Windows self-update flow
```

## Verification

Tests use local loopback fixtures (`go test ./...`, `go vet ./...`, and `go test -tags with_gvisor ./internal/tunstack/`), executed automatically on GitHub Actions.
