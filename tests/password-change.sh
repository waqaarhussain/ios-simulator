#!/usr/bin/env bash
# Run from the repo root; only a temporary directory and mocked Caddy/systemd are used.
set -Eeuo pipefail
umask 077
source <(sed -n '/^render_caddy() {$/,/^CFG$/p' install.sh; printf '}\n')
source <(sed -n '/^apply_password_change() ($/,/^)/p' install.sh)
command -v apply_password_change >/dev/null
die() { printf '%s\n' "$*" >&2; exit 1; }
say() { :; }
is_public_v4() { [[ "$1" == 203.0.113.1 ]]; }
chown() { :; } # no root access or system files needed
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
STATE="$tmp/state"
CADDY="$tmp/caddy"
PROXY_USER=test
HUB_PORT=7380
export TEST_HASH_INPUT="$tmp/hash-input"
export TEST_RESTART_MARKER="$tmp/fail-once"
export TEST_VALIDATE_FAIL=0
mkdir "$STATE"
touch "$STATE/managed"
printf '%s\n' 203.0.113.1 > "$STATE/public-ip"
printf '%s' 'old password' > "$STATE/password"
printf '%s\n' 'old hash' > "$STATE/password.hash"
printf '%s\n' 'old config' > "$STATE/Caddyfile"
cat > "$CADDY" <<'MOCK'
#!/usr/bin/env bash
set -e
case "$1" in
  hash-password)
    cat > "$TEST_HASH_INPUT"
    printf '$2a$10$%053d\n' 0
    ;;
  validate)
    [[ "$TEST_VALIDATE_FAIL" == 0 ]]
    ;;
  *) exit 99 ;;
esac
MOCK
chmod 0700 "$CADDY"
systemctl() {
  case "$*" in
    'is-active --quiet ios-simulator-caddy') return 0 ;;
    'restart ios-simulator-caddy')
      if [[ -e "$TEST_RESTART_MARKER" ]]; then
        rm -f "$TEST_RESTART_MARKER"
        return 1
      fi
      return 0 ;;
    *) return 99 ;;
  esac
}
password="$(cat <<'PASSWORD'
  !@#$%^&*()_+-="';:\|[]{}<>?/~£é  
PASSWORD
)"
apply_password_change "$password"
cmp -s "$STATE/password" "$TEST_HASH_INPUT"
[[ "$(cat "$STATE/password")" == "$password" ]]
[[ "$(stat -c %a "$STATE/password")" == 600 && "$(stat -c %a "$STATE/password.hash")" == 600 ]]
grep -Fq 'waqaar $2a$10$' "$STATE/Caddyfile"
cp -p "$STATE/password" "$tmp/expected-password"
cp -p "$STATE/password.hash" "$tmp/expected-hash"
cp -p "$STATE/Caddyfile" "$tmp/expected-config"
assert_restored() {
  cmp -s "$STATE/password" "$tmp/expected-password"
  cmp -s "$STATE/password.hash" "$tmp/expected-hash"
  cmp -s "$STATE/Caddyfile" "$tmp/expected-config"
}
export TEST_VALIDATE_FAIL=1
if apply_password_change 'different password'; then exit 1; fi
assert_restored
export TEST_VALIDATE_FAIL=0
touch "$TEST_RESTART_MARKER"
if apply_password_change 'different password'; then exit 1; fi
assert_restored
if apply_password_change ''; then exit 1; fi
if apply_password_change "$(printf '%073d' 0)"; then exit 1; fi
if apply_password_change $'invalid\tcontrol'; then exit 1; fi
assert_restored
printf 'Password change tests passed.\n'
