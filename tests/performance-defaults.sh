#!/usr/bin/env bash
# No VPS, root access, service restarts or real simulator required.
set -Eeuo pipefail
umask 077
source <(sed -n '/^JETSAM_APP=/p; /^JETSAM_LAST=/p; /^install_performance_defaults() ($/,/^)/p' install.sh)
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
APP_USER=ios-sim
DATA="$temp/data"
APP="$temp/fake-app"
wrapper="$temp/bin/ios-simctl"
dropin="$temp/units/ios-simulator.service.d/50-performance.conf"
mkdir -p "$temp/bin"
install_performance_defaults "$wrapper" "$dropin"
bash -n "$wrapper"
[[ "$(stat -c %a "$wrapper")" == 755 && "$(stat -c %a "$dropin")" == 644 ]]
printf '[Service]\nEnvironment=X86SIM_JETSAM_APP=300\nEnvironment=X86SIM_JETSAM_LAST=600\n' | cmp -s - "$dropin"
grep -Fq '[[ $EUID == 0 ]]' "$wrapper"
# Test an otherwise identical temporary wrapper without its root check. The
# runuser stub verifies the privilege boundary and then invokes a test program.
sed '/^\[\[ \$EUID == 0 \]\]/d' "$wrapper" > "$temp/test-wrapper"
cat > "$temp/bin/runuser" <<'MOCK'
#!/usr/bin/env bash
set -e
[[ "$1" == -u && "$2" == ios-sim && "$3" == -- ]]
shift 3
exec "$@"
MOCK
cat > "$APP" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$#" == 2 && "$1" == "--phone" && "$2" == "name with spaces" ]]
[[ "$X86SIM_DARLING_MODE" == system && "$APPIMAGE_EXTRACT_AND_RUN" == 1 ]]
printf '%s/%s\n' "$X86SIM_JETSAM_APP" "$X86SIM_JETSAM_LAST"
MOCK
chmod 755 "$temp/bin/runuser" "$APP"
export PATH="$temp/bin:$PATH"
unset X86SIM_JETSAM_APP X86SIM_JETSAM_LAST
[[ "$(bash "$temp/test-wrapper" --phone 'name with spaces')" == 300/600 ]]
[[ "$(X86SIM_JETSAM_APP=45 X86SIM_JETSAM_LAST=0 bash "$temp/test-wrapper" --phone 'name with spaces')" == 45/0 ]]
cp "$wrapper" "$temp/expected-wrapper"
cp "$dropin" "$temp/expected-dropin"
install_performance_defaults "$wrapper" "$dropin"
cmp -s "$wrapper" "$temp/expected-wrapper"
cmp -s "$dropin" "$temp/expected-dropin"
# Verify invalid option combinations are rejected before any privileged work.
for option in --runtime --refresh-ip --preflight --change-password; do
  if bash install.sh --performance "$option" >"$temp/invalid" 2>&1; then exit 1; fi
  grep -Fq -- '--performance must be used alone' "$temp/invalid"
done
printf 'Performance defaults tests passed.\n'
