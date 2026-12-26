# iOS Simulator

**Personal iOS testing server maintained by Waqaar Hussain.** Standalone deployment repository, not a fork. Runs the upstream [x86Sim](https://github.com/x86sim/x86sim) browser hub on an Ubuntu VPS; the live device is the actual Apple simulator runtime, not a web mockup.

## Install on a new Ubuntu 24.04 x86_64 VPS

Run from the root SSH terminal on a fresh **Ubuntu 24.04 x86_64** VPS. This repository is public; no GitHub token is needed.

### Full installation (including the iOS runtime)

Only use this command if you are authorised under Apple's licence to run the simulator runtime on your host. Apple's simulator/SDK terms restrict the software to Apple-branded hardware. The flag is an opt-in, not a licence or an entitlement.

```bash
curl -fsSL https://raw.githubusercontent.com/waqaarhussain/ios-simulator/main/install.sh -o /tmp/ios-simulator-install.sh && bash /tmp/ios-simulator-install.sh --runtime
```

This is the single fresh-VPS command: it installs the hub and Caddy, fetches the pinned iOS 27.2 (24B8117) runtime, creates an iPhone 18 Pro Max called `waqaar`, selects CPU rendering, configures Fast fidelity for the new device, and requests its first boot. CLI and browser starts use persistent app-retention defaults (300/600 seconds). The runtime fetch automatically attempts up to 20 times, waiting five seconds between failures and keeping the partial archive for upstream download resumption. An already installed build is detected through the local `ios-simctl device runtimes` inventory and is reused without another download. If all attempts fail, rerun the installer; partial data is not deleted. First download, unpacking and pre-translation can take a long time. Retrieve your private owner URL and password with `ios-simulator-info`. Do not share them in screenshots.

### Hub-only installation / existing VPS

If the host is not authorised for Apple runtime use, or you want to check the web services before opting in:

```bash
curl -fsSL https://raw.githubusercontent.com/waqaarhussain/ios-simulator/main/install.sh -o /tmp/ios-simulator-install.sh && bash /tmp/ios-simulator-install.sh
```

If you already installed the hub, and the host is authorised, this is the equivalent runtime opt-in / first boot command:

```bash
ios-simulator-install --runtime
```

The installer verifies the pinned releases, sets up Darling using its official system installer, creates service accounts, starts services on reboot and prints credentials. The backend listens only on 127.0.0.1:7380; only Caddy is public. For a fresh install, make sure your VPS has a public IPv4 and inbound TCP 80/443. No Apple developer slot is used to install your own compatible development IPA on the simulator. Device builds are adapted by x86Sim; App Store encrypted IPAs are not supported.

**Actual VPS results:** iOS 27.2 booted to the home screen on a separately created iPhone 18 Pro Max (`waqaar-max`), and the user opened Settings from the web GUI. Software rendering remains sluggish compared with a physical phone. Fresh automated setup, IPA installation and certificate renewal still need acceptance testing. See [TESTING.md](TESTING.md) for completed tests and the remaining checklist. For future support, including if the original ChatGPT conversation is deleted, start with [HANDOVER.md](HANDOVER.md).

## Browser testing

The upstream device hub already provides the proper interactive testing environment:

- Live iPhone screen with a rounded bezel and model-specific corners (not an imitation home screen).
- Start / stop / restart device from Devices. Open the running device to see its screen.
- Home, Lock, volume, Siri, App Switcher, orientation and shake controls.
- Click to tap; drag/swipe to navigate; real multitouch on a touchscreen. Alt-drag pinches/rotates; Shift-drag pans with two fingers; mouse wheel scrolls.
- Drag a compatible development `.ipa`, `.app`, or `.xcarchive` onto the running device's row to install.
- Capture full-size PNG screenshots, record video, inspect app logs and accessibility.
- Keyboard input and clipboard paste. Actions are performed in the real simulator.
- The app can be opened in its own device window from the device menu.

The exact display derives from Apple's installed runtime and selected iPhone model. The hub has a simple device bezel, not a photorealistic external hardware shell.

## HTTPS and security

Caddy detects the host's routable public IPv4 (falling back to an HTTPS external IP lookup), obtains a publicly trusted IP certificate using Let's Encrypt's `shortlived` profile, and renews automatically. No DNS/domain required. Certificates are roughly 160 hours; ensure the VPS provider firewall allows **TCP 80 and 443** continuously. The service updates the Caddy address if the public IP changes; an explicit `--ip PUBLIC_IPV4` override is persisted for NAT setups. NAT requires upstream forwarding. The existing SSH port is untouched; if UFW is already active the installer allows only the two web ports.

Caddy's generated Basic Auth password is separate from the x86Sim owner token. The root-only command below retrieves both. Do not put them in GitHub, share screenshots containing them, or upload production secrets into a test app.

```bash
ios-simulator-info
```

Bookmark the private owner link. The token is required for IPA uploads and owner controls; Caddy authentication is always required. Access from another browser may prompt for the Caddy username/password. The backend port must not be opened on the public firewall. No SSH credentials or secrets are in this repository. Direct MCP integration is not configured in this deployment (the two-layer web authentication is intentional).


### Change the website password

On a fresh installation or after updating the local installer, run as root:

```bash
ios-simulator-install --change-password
```

On an older deployment, fetch the new installer and run only its password mode (this also updates the installed local script):

```bash
curl -fsSL https://raw.githubusercontent.com/waqaarhussain/ios-simulator/main/install.sh -o /tmp/ios-simulator-install.sh && bash /tmp/ios-simulator-install.sh --change-password
```

The command prompts twice with hidden input, accepts printable characters including spaces, punctuation and Unicode (1–72 bytes: bcrypt's limit), validates the new Caddy configuration, and restores the previous files if the restart fails. It restarts only the Caddy proxy, briefly disconnecting web clients, and leaves the runtime and simulator alone. This does not rotate the x86Sim owner token. Pick a strong unique password. Keep the root-only credential files and both access secrets private.

### Switch an existing iPhone to the Pro Max

The pinned upstream model list includes iPhone 18 Pro Max, and its stated minimum runtime is iOS 27.0; actual runtime compatibility is checked by upstream at device creation. Existing devices are not renamed, converted or deleted by an installer update. To keep existing data and test a new Pro Max, first allow any current boot to settle, stop the original phone, then create a new device on the already installed runtime:

```bash
ios-simctl aot --device waqaar sim stop &&
ios-simctl device create --model "iPhone 18 Pro Max" --ios 24B8117 waqaar-max &&
ios-simctl gpu waqaar-max set cpu &&
ios-simctl --phone waqaar-max fidelity fast &&
ios-simctl aot --device waqaar-max sim start --wait 300
```

The original remains available to start again later. Use only one running device at a time on this VPS. The new device is separate and does not transfer installed apps or data from the original.

## Performance on a CPU-only VPS

The default installation now retains suspended apps longer: `X86SIM_JETSAM_APP=300` (upstream 30 seconds) and `X86SIM_JETSAM_LAST=600` (upstream 90 seconds). This can reduce re-launches when switching between recently used apps. Cold app launches and frame rendering still depend on the ARM64-to-x86 translation and CPU-based Vulkan renderer. Monitor available host memory; keep jetsam enabled. One running device is recommended on a 16 GB VPS.

### Upgrade an existing VPS without reinstalling

Run as root over SSH:

```bash
curl -fsSL https://raw.githubusercontent.com/waqaarhussain/ios-simulator/main/install.sh -o /tmp/ios-simulator-install.sh && bash /tmp/ios-simulator-install.sh --performance
```

This updates the local installer, CLI wrapper and a systemd drop-in at `/etc/systemd/system/ios-simulator.service.d/50-performance.conf`, then reloads systemd. It does not download iOS, update packages, create devices, restart services or stop any running phones. Future SSH starts inherit the new defaults; the running hub needs a service restart before browser starts inherit them. Stop running devices first, as restarting the hub can interrupt them. For the existing Pro Max (substitute your device name if different):

```bash
ios-simctl aot --device waqaar-max sim stop &&
ios-simctl --phone waqaar-max fidelity fast &&
systemctl restart ios-simulator &&
ios-simctl aot --device waqaar-max sim start --wait 300
```

Fast fidelity reduces a 3x device to 2x rendering plus reduced motion and transparency; the resolution change applies at the next boot. The default on newly created CPU-rendered devices is Fast. Existing devices are not automatically changed. For native rendering, set `fidelity high` and restart.

Confirm the running phone's settings after boot:

```bash
ios-simctl --phone waqaar-max fidelity
for pid in $(pgrep -u ios-sim -f '[j]etsam'); do
    echo "Process: $pid"
    tr '\0' '\n' < /proc/$pid/environ | grep '^X86SIM_JETSAM_'
done
```

The longer-retention settings are verified to reach the actual jetsam process when passed as environment variables on a manual start. The new persistent paths are regression-tested with mocks; verify them on the VPS after adopting the upgrade. A CLI start can override the defaults with explicit environment variables; e.g. `X86SIM_JETSAM_APP=30 X86SIM_JETSAM_LAST=90 ios-simctl aot --device waqaar-max sim start --wait 300`. To restore shorter defaults for GUI starts, create a later systemd drop-in with those values, reload systemd and restart the hub when devices are off.

### Further performance checks

```bash
ios-simctl --phone waqaar-max fidelity
ios-simctl aot --device waqaar-max status
ios-simctl --phone waqaar-max fps 15
```

Scroll in Settings during the frame-rate sample; unchanged idle screens do not represent interactive performance. If AOT chunks are stale, stop the device, run `ios-simctl aot --device waqaar-max update`, then start it again. Avoid repeatedly rebuilding an already current image. More RAM alone will not fix slow rendering; a supported hardware Vulkan GPU or a native Apple-silicon development host is a more meaningful hardware improvement. Do not disable security or change unsupported translator knobs simply to chase frame rate.

## Daily operations

```bash
ios-simulator-info                              # private owner URL and login
ios-simctl serve status                          # upstream status
ios-simctl aot setup check                       # compatibility check
ios-simctl device runtimes                       # local installed runtime inventory
ios-simctl aot --device waqaar sim status          # boot progress
ios-simctl aot --device waqaar sim restart         # restart first iPhone
systemctl restart ios-simulator                  # restart the hub
systemctl status ios-simulator ios-simulator-caddy
journalctl -u ios-simulator -n 100 --no-pager
journalctl -u ios-simulator-caddy -n 100 --no-pager
ios-simulator-install --refresh-ip               # redo public-IP detection
```

Rerun the installer to resume/repair setup; it does not erase your installed runtimes or devices. Fresh VPS reset means reinstalling the OS first; the script never wipes disks or restores private app data. Back up `/var/lib/ios-simulator` and `/etc/ios-simulator` if you need to retain app data and credentials. Do not run an in-place Ubuntu upgrade to use this setup.

## Troubleshooting the first install

- curl exit 56 (connection reset): the installer retries, using the upstream resumable archive; do not delete partial files. The cause of the CDN/network resets on the replacement VPS was not established.
- Runtime already installed: check `ios-simctl device runtimes` for build 24B8117. Do not call `runtime fetch` again just to create a device; the pinned upstream fetch removes its successfully processed archive and another fetch downloads it again.
- AEA decrypting or framework extraction can be quiet for minutes. The observed 7-Zip warning about a skipped WebKit link did not prevent the subsequent extraction and device creation; do not bypass the extractor's safety checks. Upstream repairs and checks runtime links after extraction. If it stops, capture redacted logs.
- Host check warnings: CPU rendering is intentional; no hardware Vulkan node is required. Optional clipboard, sound, local browser and OCR helpers are installed on a best-effort basis. Older kernel and Darling build warnings, and missing systemd user manager resource limits, require diagnosis if boot fails; do not disable host security, upgrade the kernel or reboot during a boot solely to suppress a warning. `starting` means the device is not yet confirmed booted. Check the device status and CPU/memory before stopping or restarting.

## Target and verification

- Ubuntu 24.04 x86_64, 6 EPYC vCPUs, 15 GiB RAM, 176 GiB free disk, CPU-based Vulkan. No hardware GPU needed.
- One device recommended at a time. Software rendering is slower than real hardware; final physical-device testing is still required.
- x86Sim v0.18.0 and Caddy v2.11.9 pinned by checksum. No Apple files are stored here.
- The installer is designed for a fresh VPS; it refuses to override existing listeners or an unrelated Darling installation.
- Local checks: Bash syntax, verified release checksums, upstream AppImage compatibility command, extraction of the privileged helper payload, Caddy syntax and ACME profile. See TESTING.md for precise test results and remaining on-VPS checks.

## Upstream and attribution

This is Waqaar's deployment/automation repository. The simulator engine is **x86Sim**, authored by and maintained by its original contributors, distributed under GPL-3.0-or-later. The original notices are copied into `upstream/`. The full original source is pinned as the `upstream/x86sim` Git submodule (commit `629d26c87fa292bdafedea2974c3fece9ad1e837`, v0.18.0). Clone recursively or run `bash upstream/fetch-source.sh` to obtain a local copy; the installer obtains the verified official AppImage instead of recompiling the engine or republishing Apple's proprietary runtimes. See [original source](https://github.com/x86sim/x86sim/tree/v0.18.0) and [original release](https://github.com/x86sim/x86sim/releases/tag/v0.18.0). Caddy is a separate upstream project; see its [source and licence](https://github.com/caddyserver/caddy/tree/v2.11.9). Apple licences and product names remain Apple's.

References: [x86Sim usage](https://github.com/x86sim/x86sim/blob/v0.18.0/docs/USAGE.md), [Caddy TLS configuration](https://caddyserver.com/docs/caddyfile/directives/tls), [Let's Encrypt IP certificates](https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability).
