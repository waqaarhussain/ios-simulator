# Project handover and support runbook

Last updated: 21 December 2026. Repository: https://github.com/waqaarhussain/ios-simulator

This file is the project context for a new ChatGPT conversation or another maintainer. Read it together with [README.md](README.md), [install.sh](install.sh) and [TESTING.md](TESTING.md) before changing code. The GitHub repository, not the old chat, is the source of truth. No private server details are required to understand the implementation.

## Goal and requirements

Waqaar wants a persistent browser-accessible iPhone testing lab for apps developed together with ChatGPT. Avoid repeated installation of development IPAs on the physical iPhone and consuming free provisioning slots; upload eligible development packages directly to the simulator, test, capture screenshots on a PC, iterate. The desired device is iOS 27 or later with an iPhone-shaped screen, normal home/lock/restart controls, taps, swipes, multitouch, rotation, keyboard, screenshots, screen recording, logs and drag-and-drop IPA installation. The current solution uses the real upstream x86Sim hub and its rounded display bezel, not a fake browser phone. It does not implement an original iOS engine or guarantee that every IPA works.

The repository is independent, public, under Waqaar's account and not a fork. Waqaar owns the deployment work; upstream code and attribution remain with their original authors (GPL-3.0-or-later). The pinned upstream source is referenced as a submodule, not claimed as original code. No Apple runtime is distributed here.

## Target VPS

The observed previous VPS and planned identical replacement:
- Ubuntu 24.04.5 LTS Noble, x86_64, QEMU/KVM guest, AMD EPYC 6 vCPU, approximately 15 GiB RAM available to Linux, about 176 GiB initially free of a 197 GiB root filesystem.
- Virtual Cirrus Logic GD 5446 display only; /dev/dri/card0 exists but no hardware-accelerated Vulkan device. Mesa llvmpipe reported PHYSICAL_DEVICE_TYPE_CPU with Vulkan support. Do not assume GPU passthrough or nested KVM.
- Target one running simulator at a time with CPU rendering. The installer checks OS, architecture, booted systemd, at least 8 GiB RAM, at least 55,000 MiB initial disk space and CPU flags; 16 GB RAM is recommended. The old VPS passed the hardware description, not a full iPhone boot test.
- Fresh VPS root SSH, public routable IPv4, outbound HTTPS to upstream release/runtime/ACME endpoints, inbound TCP 80/443. Do not expose backend port 7380. Keep the existing SSH port untouched. No domain name needed.

## Installation

Full fresh VPS command, only if authorised under Apple's licence to run its simulator runtime on the host:

```bash
curl -fsSL https://raw.githubusercontent.com/waqaarhussain/ios-simulator/main/install.sh -o /tmp/ios-simulator-install.sh && bash /tmp/ios-simulator-install.sh --runtime
```

Without runtime, remove the final flag. For an already installed hub, the runtime opt-in is `ios-simulator-install --runtime`. The base installer intentionally does not fetch proprietary Apple files by default; Apple restricts simulator/SDK use to Apple-branded hardware. A paid developer account or passing the flag does not grant permission to run Apple software on a generic VPS. Verify authorisation before downloading or using the runtime.

The command can be rerun after an interrupted setup. It does not reset the OS, wipe disks or restore private app data. If a machine is being replaced, reinstall Ubuntu with the provider first, then run the command. Read the installer before running it as root if auditing deployment security.

## Architecture / pinned versions

| Component | Details |
|---|---|
| x86Sim | v0.18.0, verified official Linux x86_64 AppImage; SHA-256 recorded in installer |
| x86Sim source | Git submodule `upstream/x86sim`, v0.18.0 commit `629d26c87fa292bdafedea2974c3fece9ad1e837`; copied licence and notice in `upstream/` |
| Caddy | v2.11.9, verified official Linux amd64 tarball; SHA-512 recorded in installer |
| iOS runtime | iOS 27.2, build 24B8117; separately fetched via upstream CLI after opt-in |
| Default device | iPhone 17 Pro, name `waqaar`; explicitly selects CPU-based GPU rendering |
| Network | HTTPS on detected public IPv4; reverse proxy to 127.0.0.1:7380 |
| TLS | Let's Encrypt ACME shortlived profile for public IP, automatic renewal; IP refresh timer detects changes |
| Access | Caddy Basic Auth username `waqaar`, random per-VPS password AND separate x86Sim owner token |
| Privilege | Hub and Caddy run under separate unprivileged service accounts `ios-sim` and `ios-caddy`; pinned Darling helper installs supported system mode as root |
| Integrations | Browser control only; direct ChatGPT/MCP integration not configured |

First boot invokes `ios-simctl runtime fetch 24B8117`, creates the default device if missing, sets CPU rendering, then runs `ios-simctl aot --device waqaar sim start --wait 300`. Runtime fetching/pre-translation can be slow. Never promise the first boot has worked before observing it.

## Files and services on VPS

- `/opt/ios-simulator`: verified binaries; upstream Darling system mode has its own paths under `/opt/x86sim`.
- `/etc/ios-simulator`: deployment marker, Caddyfile, public IP / optional override, Basic Auth secrets. Treat as private.
- `/var/lib/ios-simulator`: app data, caches, downloaded runtime and virtual device state.
- `/var/lib/ios-simulator-caddy`: certificate and ACME state.
- `/usr/local/sbin/ios-simulator-install`: installed copy of the script.
- `/usr/local/sbin/ios-simctl`: root-invoked wrapper runs upstream CLI as the service user.
- `/usr/local/sbin/ios-simulator-info`: prints private owner URL and password. Do not post its output.
- `ios-simulator.service`, `ios-simulator-caddy.service`, `ios-simulator-ip-refresh.service`, `ios-simulator-ip-refresh.timer`: systemd units. IP timer runs separately from Caddy's automatic renewal.

## Support / troubleshooting

Ask for the exact command and redacted output showing where installation stopped. Never ask the user to post the owner token, Basic Auth password, private keys, SSH credentials or private IPA contents.

Safe first diagnostics (run as root; review/redact logs before sharing):

```bash
cat /etc/os-release
uname -m
free -h
df -h /var/lib
lscpu
vulkaninfo --summary
systemctl status ios-simulator ios-simulator-caddy --no-pager
systemctl status ios-simulator-ip-refresh.timer --no-pager
ss -ltn
journalctl -u ios-simulator -n 100 --no-pager
journalctl -u ios-simulator-caddy -n 100 --no-pager
ios-simctl aot setup check
```

- Hub inaccessible: verify listening address, services, provider firewall with 80/443 forwarded on the public IPv4, and HTTPS logs. Allow Caddy time to issue the first certificate; check that the browser trusts it. Never disable HTTPS or the two authentication layers just to make access work.
- Wrong public IP: `ios-simulator-install --refresh-ip` re-detects using the public IP or saved override. For a NAT setup set `--ip PUBLIC_IPV4` on the main install command (persisted); inbound forwarding must actually work.
- Login: privately run `ios-simulator-info`, use its private owner URL and separate username/password. An HTTP 401 at the public endpoint before authentication is expected. No public demo or unauthenticated upload route.
- Runtime absent: hub-only install is intentional unless `--runtime` was selected; do not fetch Apple files without authorisation. If authorised and runtime install stopped, rerun `ios-simulator-install --runtime` and collect the failing command's redacted output.
- Device stalled: `ios-simctl aot --device waqaar sim restart`, then inspect hub/device logs. Restarting the hub is `systemctl restart ios-simulator`. Never delete virtual devices or caches without user approval.
- IPA fails: check supported package type and runtime compatibility. Use a development build you own, not encrypted App Store IPAs. App functionality requiring actual device sensors, hardware, or entitlements may behave differently; confirm on a physical device.
- For a script update, download the latest `install.sh` from the same repo before running; the installed local copy does not automatically pull GitHub updates. Keep data and credentials backed up privately before changing deployment or resetting the VPS.

## Tests and unfinished work

See [TESTING.md](TESTING.md) for actual test results and acceptance checklist. The original local environment successfully ran the verified binaries, upstream compatibility check, actual x86Sim hub, and Caddy configuration and local HTTP authentication smoke test. It did not have sufficient disk for the Apple runtime. No Apple binaries were fetched or redistributed; no iPhone boot or real IPA installation, touch gestures, lock/restart, screenshot or public certificate issuance/renewal was demonstrated. The first complete install on the new Ubuntu VPS is outstanding. The project must not be described as a fully tested iOS emulator for this VPS yet.

Next support session: ask whether the user has provisioned the new VPS and which install step completed. Follow the acceptance checklist, then investigate evidence from any failed stage. If all works, add dated, redacted VPS test results to TESTING.md, including actual runtime build, device, boot/IPA/screenshot result and HTTPS status. Update README and this runbook whenever behaviour, commands, versions or architecture change. Keep secrets, Apple binaries and private app files out of commits.
