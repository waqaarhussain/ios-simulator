#!/usr/bin/env bash
# Run from the repository root. Mock only the runtime CLI and sleep; no VPS
# setup, system changes, real downloads or Apple runtime are needed.
set -Eeuo pipefail
IOS_BUILD=24B8117
say() { :; }
source <(sed -n '/^fetch_runtime_with_retries() {$/,/^}$/p' install.sh)
command -v fetch_runtime_with_retries >/dev/null

calls=0
sleeps=0
failures=2
status=56
ios-simctl() {
  [[ "$*" == "runtime fetch $IOS_BUILD" ]] || return 99
  calls=$((calls+1))
  if ((calls <= failures)); then return "$status"; fi
  return 0
}
sleep() {
  [[ "$1" == 5 ]] || return 99
  sleeps=$((sleeps+1))
}
fetch_runtime_with_retries
[[ $calls == 3 && $sleeps == 2 ]]

calls=0
sleeps=0
failures=20
rc=0
fetch_runtime_with_retries || rc=$?
[[ $rc == 56 && $calls == 20 && $sleeps == 19 ]]

calls=0
sleeps=0
failures=1
status=130
rc=0
fetch_runtime_with_retries || rc=$?
[[ $rc == 130 && $calls == 1 && $sleeps == 0 ]]

calls=0
sleeps=0
failures=0
fetch_runtime_with_retries
[[ $calls == 1 && $sleeps == 0 ]]
printf 'Runtime retry tests passed.\n'
