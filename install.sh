#!/usr/bin/env bash
# Personal VPS deployment maintained by Waqaar Hussain.
# Upstream simulator: https://github.com/x86sim/x86sim (GPL-3.0-or-later).
# This installer is independent; no Apple runtime is included.
set -Eeuo pipefail
umask 077

XS_VERSION=0.18.0
XS_SHA256=64bc07a8d1a887876b0814e8fee9350ed1f80aa4d06b5284c179dc64f74247bc
CADDY_VERSION=2.11.9
CADDY_SHA512=0e85544340290a16ce4bfb76fe7d65e9de1bf3a6e67f5ccfff30b30d27ea4c73e078077b7bf3e58ae60b6b12e44327705287059c775bca5782e8ee85ea7edd75
IOS_BUILD=24B8117
MODEL="iPhone 18 Pro Max"
DEVICE=waqaar
APP_USER=ios-sim
PROXY_USER=ios-caddy
BASE=/opt/ios-simulator
STATE=/etc/ios-simulator
DATA=/var/lib/ios-simulator
CADDY_DATA=/var/lib/ios-simulator-caddy
HUB_PORT=7380
CADDY="$BASE/caddy"
APP="$BASE/x86sim-$XS_VERSION-x86_64.AppImage"
INSTALL_RUNTIME=0
IP_OVERRIDE=""
REFRESH=0
PREFLIGHT=0
CHANGE_PASSWORD=0
PERFORMANCE=0
# Verified on the replacement VPS: retain idle apps longer, without disabling jetsam.
JETSAM_APP=300
JETSAM_LAST=600

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
say() { printf '\n==> %s\n' "$*"; }
on_error() { printf '\nInstaller stopped at line %s. Existing simulator data has not been erased. See logs with journalctl -u ios-simulator -u ios-simulator-caddy -n 80.\n' "$1" >&2; }
trap 'on_error "$LINENO"' ERR

usage() {
  cat <<'HELP'
Usage: bash install.sh [--runtime] [--ip PUBLIC_IPV4] [--preflight]
       ios-simulator-install --refresh-ip
       ios-simulator-install --change-password
       ios-simulator-install --performance

Default: install the private, password-protected web hub and Caddy; no Apple
runtime is downloaded.
--runtime   Also fetch iOS 27.2 and boot the first device. Only select this
            if you are authorised under Apple's terms to use the runtime on
            this host. Apple restricts its simulator runtimes to Apple hardware.
--ip        Override automatic public IPv4 detection (for example, NAT).
--preflight Print host checks without installing anything.
--refresh-ip Re-detect IP and update the existing Caddy site if it changed.
--change-password Interactively change the website password; no runtime downloads.
--performance Update persistent app-retention defaults only; no downloads or restarts.
HELP
}

# Use Python's address classification, not a loosely matching dotted string.
is_public_v4() {
  python3 - "$1" <<'PY'
import ipaddress, sys
try:
    a = ipaddress.IPv4Address(sys.argv[1])
    sys.exit(0 if a.is_global and not a.is_multicast and not a.is_reserved else 1)
except ValueError:
    sys.exit(1)
PY
}
detect_public_ip() {
  local candidate
  candidate="$(ip -j -4 route get 1.1.1.1 2>/dev/null | python3 -c 'import json,sys; a=json.load(sys.stdin); print(a[0].get("prefsrc","") if a else "")' 2>/dev/null || true)"
  if is_public_v4 "$candidate"; then printf '%s\n' "$candidate"; return; fi
  for endpoint in https://api.ipify.org https://checkip.amazonaws.com; do
    candidate="$(curl -4fsS --connect-timeout 5 --max-time 12 "$endpoint" 2>/dev/null | tr -d '[:space:]' || true)"
    if is_public_v4 "$candidate"; then printf '%s\n' "$candidate"; return; fi
  done
  return 1
}

# Explicit public IP issuer; Caddy's default for IP addresses is its local CA.
render_caddy() {
  local address="$1" password_hash="$2"
  cat <<CFG
{
    admin off
}

https://$address {
    tls {
        issuer acme {
            dir https://acme-v02.api.letsencrypt.org/directory
            profile shortlived
        }
    }
    basic_auth bcrypt {
        waqaar $password_hash
    }
    header {
        Referrer-Policy "no-referrer"
        X-Content-Type-Options "nosniff"
        X-Frame-Options "DENY"
    }
    @crossSiteWrite {
        method POST PUT PATCH DELETE
        header Sec-Fetch-Site cross-site
    }
    respond @crossSiteWrite 403
    reverse_proxy 127.0.0.1:$HUB_PORT {
        header_up -Authorization
    }
}
CFG
}

# The renderer is available for tests without root or changes to the machine.
if [[ ${1:-} == --render-caddy ]]; then
  [[ $# == 3 ]] || die "usage: --render-caddy IP HASH"
  is_public_v4 "$2" || die "invalid public IPv4"
  [[ "$3" =~ ^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$ ]] || die "invalid bcrypt hash"
  render_caddy "$2" "$3"
  exit
fi

while (($#)); do
  case "$1" in
    --runtime) INSTALL_RUNTIME=1; shift ;;
    --ip) [[ $# -ge 2 ]] || die "--ip needs a value"; IP_OVERRIDE="$2"; shift 2 ;;
    --refresh-ip) REFRESH=1; shift ;;
    --preflight) PREFLIGHT=1; shift ;;
    --change-password) CHANGE_PASSWORD=1; shift ;;
    --performance) PERFORMANCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

preflight() {
  [[ "$(uname -m)" == x86_64 ]] || die "x86_64 host required"
  # shellcheck disable=SC1091
  . /etc/os-release
  [[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 ]] || die "this deployment is tested against Ubuntu 24.04 x86_64"
  command -v systemctl >/dev/null || die "systemd required"
  [[ -d /run/systemd/system ]] || die "booted systemd VPS required"
  local mem disk
  mem="$(awk '/MemTotal:/ {print int($2/1024)}' /proc/meminfo)"
  disk="$(df -Pm /var/lib | awk 'NR==2 {print $4}')"
  [[ "$mem" -ge 8192 ]] || die "at least 8 GiB RAM required"
  if [[ ! -e "$STATE/managed" ]]; then
    [[ "$disk" -ge 55000 ]] || die "at least 55 GB free on /var/lib for initial setup"
  fi
  for flag in sse4_1 popcnt cx16; do grep -qw "$flag" /proc/cpuinfo || die "missing CPU flag $flag"; done
  printf 'OS: %s | Kernel: %s | RAM: %s MiB | Free space: %s MiB | CPUs: %s\n' "$PRETTY_NAME" "$(uname -r)" "$mem" "$disk" "$(nproc)"
  [[ "$mem" -ge 15360 ]] || printf 'Warning: 16 GB recommended.\n'
}

if ((CHANGE_PASSWORD)); then
  (( !INSTALL_RUNTIME && !REFRESH && !PREFLIGHT )) && [[ -z "$IP_OVERRIDE" ]] || die "--change-password must be used alone"
fi
if ((PERFORMANCE)); then
  (( !INSTALL_RUNTIME && !REFRESH && !PREFLIGHT && !CHANGE_PASSWORD )) && [[ -z "$IP_OVERRIDE" ]] || die "--performance must be used alone"
fi
if ((PREFLIGHT)); then preflight; exit; fi
[[ $EUID == 0 ]] || die "run as root on your fresh VPS"
[[ -z "$IP_OVERRIDE" ]] || is_public_v4 "$IP_OVERRIDE" || die "--ip must be a public IPv4 address"
exec 9>/run/lock/ios-simulator-install.lock
flock -n 9 || die "another installer or IP refresh is running"

refresh_caddy() {
  local address old current candidate
  if [[ -n "$IP_OVERRIDE" ]]; then
    address="$IP_OVERRIDE"
  elif [[ -s "$STATE/ip-override" ]]; then
    address="$(cat "$STATE/ip-override")"
  else
    address="$(detect_public_ip)" || die "public IPv4 detection failed; use --ip"
  fi
  is_public_v4 "$address" || die "invalid detected IPv4"
  old="$(cat "$STATE/public-ip" 2>/dev/null || true)"
  current="$STATE/Caddyfile"
  candidate="$(mktemp "$STATE/Caddyfile.XXXXXX")"
  render_caddy "$address" "$(cat "$STATE/password.hash")" > "$candidate"
  if [[ "$old" == "$address" && -f "$current" ]] && cmp -s "$candidate" "$current"; then
    rm -f "$candidate"
    return
  fi
  "$CADDY" validate --config "$candidate" --adapter caddyfile
  chown root:"$PROXY_USER" "$candidate"; chmod 0640 "$candidate"
  if [[ -f "$current" ]]; then cp -p "$current" "$STATE/Caddyfile.previous"; fi
  mv -f "$candidate" "$current"
  if systemctl is-active --quiet ios-simulator-caddy; then
    if ! systemctl restart ios-simulator-caddy; then
      [[ ! -f "$STATE/Caddyfile.previous" ]] || mv -f "$STATE/Caddyfile.previous" "$current"
      systemctl restart ios-simulator-caddy || true
      die "Caddy restart failed"
    fi
  fi
  printf '%s\n' "$address" > "$STATE/public-ip"
  say "Public endpoint: https://$address"
}

# Change only the web proxy credentials. A failed update restores the old files
# and restarts Caddy with its original config. Passwords never appear in argv.
apply_password_change() (
  set +x
  local LC_ALL=C
  local password="$1" work address hash item replacing=0 committed=0
  [[ -n "$password" && ! "$password" =~ [[:cntrl:]] && ${#password} -le 72 ]] || die "Use 1-72 bytes of printable characters (bcrypt limit)"
  [[ -f "$STATE/managed" && -x "$CADDY" && -f "$STATE/password" && -f "$STATE/password.hash" && -f "$STATE/Caddyfile" && -s "$STATE/public-ip" ]] || die "Existing managed installation required"
  systemctl is-active --quiet ios-simulator-caddy || die "Caddy is not running; check its service before changing the password"
  address="$(cat "$STATE/public-ip")" || die "Cannot read public IP"
  is_public_v4 "$address" || die "Invalid saved public IPv4"
  work="$(mktemp -d "$STATE/.password-change.XXXXXX")" || die "Cannot create private staging directory"
  cleanup_password_change() {
    local rc=$?
    trap - EXIT INT TERM
    if ((replacing && !committed)); then
      for item in password password.hash Caddyfile; do
        if ! cp -p "$work/old-$item" "$STATE/$item"; then
          printf 'Password rollback incomplete; private backups retained in %s\n' "$work" >&2
          exit 1
        fi
      done
      if ! systemctl restart ios-simulator-caddy; then
        printf 'Old credentials restored, but Caddy failed to restart. Check its service logs.\n' >&2
      else
        printf 'Old credentials restored after failed password change.\n' >&2
      fi
    fi
    rm -rf -- "$work"
    exit "$rc"
  }
  trap cleanup_password_change EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  # No newline: preserve leading/trailing spaces and literal punctuation.
  printf '%s' "$password" > "$work/password" || die "Cannot stage password"
  unset password
  "$CADDY" hash-password --algorithm bcrypt --bcrypt-cost 10 < "$work/password" > "$work/password.hash" || die "Password hashing failed"
  hash="$(cat "$work/password.hash")" || die "Cannot read hash"
  [[ "$hash" =~ ^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$ ]] || die "Invalid bcrypt hash returned by Caddy"
  chmod 0600 "$work/password" "$work/password.hash" || die "Cannot secure credentials"
  render_caddy "$address" "$hash" > "$work/Caddyfile" || die "Cannot render new configuration"
  "$CADDY" validate --config "$work/Caddyfile" --adapter caddyfile || die "New Caddy configuration failed validation"
  chown root:"$PROXY_USER" "$work/Caddyfile" && chmod 0640 "$work/Caddyfile" || die "Cannot secure Caddy configuration"
  for item in password password.hash Caddyfile; do
    cp -p "$STATE/$item" "$work/old-$item" || die "Cannot back up current configuration"
  done
  replacing=1
  for item in password password.hash Caddyfile; do
    mv -f "$work/$item" "$STATE/$item" || die "Cannot install new configuration"
  done
  if ! systemctl restart ios-simulator-caddy || ! systemctl is-active --quiet ios-simulator-caddy; then
    die "Caddy failed to restart with the new password"
  fi
  committed=1
  say "Website password changed. The simulator was not restarted; reconnect to the browser using the new password."
)

change_password() {
  set +x
  local first second
  [[ -t 0 ]] || die "Run --change-password interactively in your SSH terminal"
  IFS= read -r -s -p 'New website password: ' first || die "Password input cancelled"
  printf '\n' >&2
  IFS= read -r -s -p 'Confirm website password: ' second || die "Password input cancelled"
  printf '\n' >&2
  [[ "$first" == "$second" ]] || die "Passwords did not match"
  apply_password_change "$first"
  unset first second
}

if ((CHANGE_PASSWORD)); then
  change_password
  # Persist the current installer for future password changes without rerunning setup.
  if [[ "$(realpath "$0")" != /usr/local/sbin/ios-simulator-install ]]; then
    install -m 0755 "$0" /usr/local/sbin/ios-simulator-install
  fi
  exit
fi

# Install the same verified app-retention defaults for CLI and browser starts.
# CLI callers may explicitly override the two defaults in their environment.
install_performance_defaults() (
  local wrapper="$1" dropin="$2" work
  work="$(mktemp -d)"
  trap 'rm -rf -- "$work"' EXIT
  cat > "$work/ios-simctl" <<WRAP
#!/usr/bin/env bash
set -euo pipefail
[[ \$EUID == 0 ]] || { echo "run as root"; exit 1; }
exec runuser -u $APP_USER -- env HOME=$DATA XDG_RUNTIME_DIR=/run/ios-simulator X86SIM_DATA=$DATA/data X86SIM_CACHE=$DATA/cache X86SIM_DARLING_MODE=system APPIMAGE_EXTRACT_AND_RUN=1 X86SIM_JETSAM_APP=\${X86SIM_JETSAM_APP:-$JETSAM_APP} X86SIM_JETSAM_LAST=\${X86SIM_JETSAM_LAST:-$JETSAM_LAST} "$APP" "\$@"
WRAP
  cat > "$work/50-performance.conf" <<CONF
[Service]
Environment=X86SIM_JETSAM_APP=$JETSAM_APP
Environment=X86SIM_JETSAM_LAST=$JETSAM_LAST
CONF
  bash -n "$work/ios-simctl"
  install -d -m 0755 "$(dirname "$dropin")"
  install -m 0755 "$work/ios-simctl" "$wrapper"
  install -m 0644 "$work/50-performance.conf" "$dropin"
)

if ((PERFORMANCE)); then
  [[ -f "$STATE/managed" && -x "$APP" && -f /etc/systemd/system/ios-simulator.service ]] || die "Existing managed installation required"
  install_performance_defaults /usr/local/sbin/ios-simctl /etc/systemd/system/ios-simulator.service.d/50-performance.conf
  systemctl daemon-reload
  if [[ "$(realpath "$0")" != /usr/local/sbin/ios-simulator-install ]]; then
    install -m 0755 "$0" /usr/local/sbin/ios-simulator-install
  fi
  say "Persistent app retention configured: $JETSAM_APP/$JETSAM_LAST seconds."
  echo 'CLI starts use the new defaults immediately. Stop running devices before restarting ios-simulator.service to apply them to browser starts.'
  echo 'Already running devices retain their boot-time settings. No runtime or device data changed.'
  exit
fi

if ((REFRESH)); then
  [[ -f "$STATE/managed" && -x "$CADDY" ]] || die "not installed"
  refresh_caddy
  exit
fi

preflight
[[ -f "$0" ]] || die "download install.sh to a file first, then execute it"
# Fresh server only: do not take over existing ports or an existing unrelated x86Sim install.
if [[ ! -f "$STATE/managed" ]]; then
  for port in 80 443 "$HUB_PORT"; do
    if ss -H -ltn "sport = :$port" | grep -q .; then die "TCP port $port already in use; use a fresh VPS"; fi
  done
  [[ ! -e /opt/x86sim && ! -e /opt/x86code ]] || die "existing unmanaged x86Sim/Darling install found"
  for user in "$APP_USER" "$PROXY_USER"; do
    ! id "$user" >/dev/null 2>&1 || die "unmanaged account $user already exists"
  done
fi

say "Installing Ubuntu dependencies"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends curl ca-certificates openssl python3 iproute2 \
  mesa-vulkan-drivers vulkan-tools libfuse2t64 libglib2.0-0t64 libnss3 libx11-6 libxext6 \
  libxrender1 libxcb1 libgl1 libasound2t64 libdbus-1-3 libfontconfig1 \
  libfreetype6 libxkbcommon0 libxi6 libxrandr2 libxfixes3 libxcursor1 \
  rsync unzip ffmpeg librsvg2-bin poppler-utils
# Optional host helpers must not prevent basic simulator setup on minimal cloud images.
for optional in libheif-examples tesseract-ocr wl-clipboard pulseaudio-utils xdg-utils; do
  apt-get install -y --no-install-recommends "$optional" || printf "Optional package %s unavailable.\n" "$optional"
done

install -d -m 0750 "$STATE"
touch "$STATE/managed"
if ! id "$APP_USER" >/dev/null 2>&1; then
  useradd --system --user-group --home-dir "$DATA" --shell /usr/sbin/nologin "$APP_USER"
fi
if ! id "$PROXY_USER" >/dev/null 2>&1; then
  useradd --system --user-group --home-dir "$CADDY_DATA" --shell /usr/sbin/nologin "$PROXY_USER"
fi
chown root:"$PROXY_USER" "$STATE"
install -d -m 0755 "$BASE"
install -d -o "$APP_USER" -g "$APP_USER" -m 0700 "$DATA" "$DATA/data" "$DATA/cache"
install -d -o "$PROXY_USER" -g "$PROXY_USER" -m 0700 "$CADDY_DATA" "$CADDY_DATA/config" "$CADDY_DATA/data"
if [[ "$(realpath "$0")" != /usr/local/sbin/ios-simulator-install ]]; then install -m 0755 "$0" /usr/local/sbin/ios-simulator-install; fi

tmp="$(mktemp -d "$BASE/.install.XXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
download() { curl --proto '=https' --tlsv1.2 -fL --retry 3 --connect-timeout 15 -o "$2" "$1"; }
say "Downloading and verifying pinned x86Sim release"
if [[ ! -f "$APP" ]] || ! printf '%s  %s\n' "$XS_SHA256" "$APP" | sha256sum -c --status -; then
  download "https://github.com/x86sim/x86sim/releases/download/v$XS_VERSION/$(basename "$APP")" "$tmp/x86sim.AppImage"
  printf '%s  %s\n' "$XS_SHA256" "$tmp/x86sim.AppImage" | sha256sum -c -
  install -m 0755 "$tmp/x86sim.AppImage" "$APP"
fi
say "Downloading and verifying Caddy"
if [[ ! -x "$CADDY" ]] || [[ "$("$CADDY" version 2>/dev/null | awk '{print $1}')" != "v$CADDY_VERSION" ]]; then
  download "https://github.com/caddyserver/caddy/releases/download/v$CADDY_VERSION/caddy_${CADDY_VERSION}_linux_amd64.tar.gz" "$tmp/caddy.tgz"
  printf '%s  %s\n' "$CADDY_SHA512" "$tmp/caddy.tgz" | sha512sum -c -
  tar -xzf "$tmp/caddy.tgz" -C "$tmp" caddy
  install -m 0755 "$tmp/caddy" "$CADDY"
fi

# x86Sim's supported privileged Darling install. Extract the verified AppImage
# in a root-owned directory; never execute a service-user-writable helper as root.
# Ubuntu's AppArmor settings are deliberately NOT changed.
say "Preparing Darling system mode"
(
  cd "$tmp"
  "$APP" --appimage-extract 'usr/share/x86sim/darling/*' >/dev/null
  "$APP" --appimage-extract 'usr/share/x86sim/DARLING_ID' >/dev/null
  "$APP" --appimage-extract 'usr/share/x86sim/install-helper.sh' >/dev/null
  stage="$tmp/squashfs-root/usr/share/x86sim"
  did="$(tr -d '\n' < "$stage/DARLING_ID")"
  [[ "$did" =~ ^[0-9a-f]+$ ]] || die "invalid Darling ID"
  if [[ ! -u /opt/x86sim/darling/bin/darling ]] || [[ "$(cat /opt/x86sim/darling/.x86sim-complete 2>/dev/null || true)" != "$did" ]]; then
    env -u X86SIM_OPT sh "$stage/install-helper.sh" install "$stage/darling" "$did"
  fi
)

# Root-only operational wrapper and persistent browser defaults.
install_performance_defaults /usr/local/sbin/ios-simctl /etc/systemd/system/ios-simulator.service.d/50-performance.conf

cat > /etc/systemd/system/ios-simulator.service <<UNIT
[Unit]
Description=Personal x86Sim browser hub
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APP_USER
Group=$APP_USER
WorkingDirectory=$DATA
Environment=HOME=$DATA
Environment=XDG_RUNTIME_DIR=/run/ios-simulator
Environment=X86SIM_DATA=$DATA/data
Environment=X86SIM_CACHE=$DATA/cache
Environment=X86SIM_DARLING_MODE=system
Environment=APPIMAGE_EXTRACT_AND_RUN=1
RuntimeDirectory=ios-simulator
RuntimeDirectoryMode=0700
UMask=0077
ExecStart=$APP serve run --listen 127.0.0.1:$HUB_PORT --require-token
Restart=on-failure
RestartSec=5
TimeoutStopSec=60

[Install]
WantedBy=multi-user.target
UNIT

cat > /etc/systemd/system/ios-simulator-caddy.service <<UNIT
[Unit]
Description=Caddy HTTPS for personal iOS simulator
After=network-online.target ios-simulator.service
Wants=network-online.target ios-simulator.service

[Service]
Type=simple
User=$PROXY_USER
Group=$PROXY_USER
Environment=HOME=$CADDY_DATA
Environment=XDG_DATA_HOME=$CADDY_DATA/data
Environment=XDG_CONFIG_HOME=$CADDY_DATA/config
ExecStart=$CADDY run --config $STATE/Caddyfile --adapter caddyfile
Restart=on-failure
RestartSec=5
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=$CADDY_DATA
LimitNOFILE=1048576
UMask=0077

[Install]
WantedBy=multi-user.target
UNIT

# Strong per-server credentials: generated once, never in the Git repository.
if [[ ! -s "$STATE/password" ]]; then openssl rand -hex 20 > "$STATE/password"; fi
chmod 0600 "$STATE/password"
if [[ ! -s "$STATE/password.hash" ]]; then
  "$CADDY" hash-password --algorithm bcrypt --bcrypt-cost 10 < "$STATE/password" > "$STATE/password.hash"
fi
chmod 0600 "$STATE/password.hash"
if [[ -n "$IP_OVERRIDE" ]]; then printf '%s\n' "$IP_OVERRIDE" > "$STATE/ip-override"; fi
refresh_caddy

# IP refresh is deliberately separate from automatic Caddy certificate renewal.
cat > /etc/systemd/system/ios-simulator-ip-refresh.service <<'UNIT'
[Unit]
Description=Refresh simulator public IPv4 when changed
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ios-simulator-install --refresh-ip
UNIT
cat > /etc/systemd/system/ios-simulator-ip-refresh.timer <<'UNIT'
[Unit]
Description=Check simulator public IPv4 periodically

[Timer]
OnBootSec=10min
OnUnitActiveSec=15min
Persistent=true

[Install]
WantedBy=timers.target
UNIT

# Only allow ports when UFW is already enabled; never alter SSH or turn UFW on.
if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then
  ufw allow 80/tcp
  ufw allow 443/tcp
fi

# Print the owner token only on a root terminal. The reverse proxy requires a
# separate Caddy password; x86Sim still checks its own token.
cat > "$tmp/ios-simulator-info" <<'INFO'
#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 ]] || { echo "run as root"; exit 1; }
ip="$(cat /etc/ios-simulator/public-ip)"
status="$(ios-simctl serve status)"
[[ "$status" == *"listening on 127.0.0.1:7380"* ]] || { echo "Hub is not on port 7380"; exit 1; }
path="$(printf '%s\n' "$status" | awk '/^control \(watch and drive\):/{ok=1;next} /^view only:/{ok=0} ok && $1=="local" {sub(/^http:\/\/127\.0\.0\.1:[0-9]+/,"",$2);print $2;exit}')"
[[ "$path" == '/?t='* ]] || { echo 'Hub not ready; run journalctl -u ios-simulator -n 50'; exit 1; }
printf '\nPrivate owner URL: https://%s%s\nUsername: waqaar\nPassword: %s\n' "$ip" "$path" "$(cat /etc/ios-simulator/password)"
printf 'Keep the owner URL and password private.\n'
INFO
install -m 0755 "$tmp/ios-simulator-info" /usr/local/sbin/ios-simulator-info

say "Starting services"
systemctl daemon-reload
systemctl enable --now ios-simulator.service ios-simulator-caddy.service ios-simulator-ip-refresh.timer
ready=0
for _ in {1..90}; do
  if curl --noproxy '*' -fsS --max-time 2 "http://127.0.0.1:$HUB_PORT/" >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
((ready)) || die "hub did not answer on the configured port; see journalctl -u ios-simulator"
# Preflight runs the actual verified upstream binary, not a simulated check.
ios-simctl aot setup check || true
say "Hub ready; run ios-simulator-info privately for the owner URL and credentials"

# The upstream runtime CLI uses curl's resume option. Retry the whole fetch
# command rather than deleting the partial archive or restarting the installer.
fetch_runtime_with_retries() {
  local attempt rc=1
  for ((attempt=1; attempt<=20; attempt++)); do
    say "Runtime fetch attempt $attempt/20"
    if ios-simctl runtime fetch "$IOS_BUILD"; then
      return 0
    else
      rc=$?
    fi
    # Respect interruption rather than retrying a cancelled fetch.
    if ((rc == 130 || rc == 143)); then return "$rc"; fi
    if ((attempt < 20)); then
      printf 'Runtime fetch failed (exit %s); retrying in 5 seconds without deleting partial data.\n' "$rc" >&2
      sleep 5
    fi
  done
  printf 'Runtime fetch failed after 20 attempts. Existing partial data has been retained; rerun the installer to resume.\n' >&2
  return "$rc"
}

# Check only the local runtime inventory, not Apple's remote catalogue. The
# upstream fetch command is not idempotent: a successful fetch removes its AAR.
runtime_is_installed() {
  local inventory
  inventory="$(ios-simctl device runtimes)" || return 2
  awk -v build="$IOS_BUILD" '$1 == "iOS" && $3 == build { found=1 } END { exit !found }' <<< "$inventory"
}

ensure_runtime() {
  local rc
  if runtime_is_installed; then
    say "iOS runtime $IOS_BUILD is already installed; skipping duplicate download"
  else
    rc=$?
    ((rc == 1)) || die "Cannot inspect local runtimes; check ios-simctl device runtimes"
    fetch_runtime_with_retries
  fi
}

if ((INSTALL_RUNTIME)); then
  say "Preparing authorised Apple iOS 27.2 runtime; a first download may take a long time"
  ensure_runtime
  if [[ ! -d "$DATA/data/var/device-a64-$DEVICE" ]]; then
    ios-simctl device create --model "$MODEL" --ios "$IOS_BUILD" "$DEVICE"
    # New CPU-rendered devices use fewer pixels and reduced motion/transparency.
    # Offline configuration avoids waiting for SpringBoard to answer mid-boot.
    ios-simctl --phone "$DEVICE" fidelity fast || printf 'Warning: could not set fast fidelity; check the device after boot.\n' >&2
  else
    say "Existing device $DEVICE retained; the default model change applies to fresh devices only"
  fi
  ios-simctl gpu "$DEVICE" set cpu
  ios-simctl aot --device "$DEVICE" sim start --wait 300
  say "First device requested; open the hub and wait for it to boot"
else
  say "Hub installed. Apple runtime not downloaded. Review Apple's licence before rerunning with --runtime."
fi

address="$(cat "$STATE/public-ip")"
say "Checking HTTPS (a 401 response means TLS and password gate work)"
code="$(curl --noproxy '*' --connect-to "$address:443:127.0.0.1:443" -sS --max-time 5 -o /dev/null -w '%{http_code}' "https://$address/" 2>/dev/null || true)"
if [[ "$code" == 401 ]]; then
  echo "Publicly trusted HTTPS and password protection verified locally."
else
  echo "Caddy may still be obtaining the certificate. Allow inbound TCP 80/443 in your VPS provider firewall and check:"
  echo "  journalctl -u ios-simulator-caddy -n 80 --no-pager"
fi
ios-simulator-info
