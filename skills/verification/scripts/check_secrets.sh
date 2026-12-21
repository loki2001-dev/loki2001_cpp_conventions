#!/usr/bin/env bash
# SECRET: passwords, tokens and private keys committed to configuration files or source code.
# the finding names the key and never prints the value
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# tests and simulators use made-up credentials
secret_files() {
  verify_list_files "$1" '*.cfg' '*.conf' '*.ini' '*.env' '*.json' '*.yaml' '*.yml' '*.toml' \
    '*.properties' '*.service' '*.pem' '*.key' '*.h' '*.hpp' '*.c' '*.cpp' '*.cc' |
    grep -v -E '(^|/)(tests?|simulation|node_modules)/' || true
}

main() {
  local root
  local files=()
  local output
  local count
  root=$(verify_root "${1:-.}")
  mapfile -t files < <(secret_files "$root")
  if [ "${#files[@]}" -eq 0 ]; then
    verify_skipped secrets "no files"
    return
  fi
  # LC_ALL=C: configuration files may use a legacy encoding
  output=$(cd "$root" && printf '%s\0' "${files[@]}" |
    LC_ALL=C xargs -0 awk -f "$VERIFY_COMMON_AWK" -f "$VERIFY_SCRIPT_DIR/check_secrets.awk")
  count=$(awk '/^@@count / { total += $2 } END { print total + 0 }' <<< "$output")
  grep -v '^@@count ' <<< "$output" || true
  verify_summary secrets "$count" "${#files[@]} files"
}

main "$@"
