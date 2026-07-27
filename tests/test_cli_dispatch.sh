#!/usr/bin/env bash

set -euo pipefail
export RALPH_SKIP_UPDATE_CHECK=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RALPH_BIN="$(cd "$SCRIPT_DIR/.." && pwd)/ralph"

if [[ ! -x "$RALPH_BIN" ]]; then
  echo "Expected executable not found: $RALPH_BIN" >&2
  exit 1
fi

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "Assertion failed: $label" >&2
    echo "Expected to find: $needle" >&2
    echo "Actual output:" >&2
    echo "$haystack" >&2
    exit 1
  fi
}

RUN_STATUS=0
RUN_STDOUT=""
RUN_STDERR=""

run_cmd() {
  local stdout_file
  local stderr_file
  stdout_file="$(mktemp)"
  stderr_file="$(mktemp)"
  set +e
  "$@" >"$stdout_file" 2>"$stderr_file"
  RUN_STATUS=$?
  set -e
  RUN_STDOUT="$(cat "$stdout_file")"
  RUN_STDERR="$(cat "$stderr_file")"
  rm -f "$stdout_file" "$stderr_file"
}

run_cmd "$RALPH_BIN" --help
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected ralph --help exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "runtime help usage"
assert_contains "$RUN_STDOUT" "Subcommands:" "runtime help subcommands"
assert_contains "$RUN_STDOUT" "--claude" "runtime help claude flag"
assert_contains "$RUN_STDOUT" "--teammate-mode <mode>" "runtime help teammate mode flag"

run_cmd "$RALPH_BIN" start --help
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected ralph start --help exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Reminder: 'ralph' is the default runtime command" "start alias reminder"
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "start alias runtime help"
assert_contains "$RUN_STDOUT" "--claude" "start alias claude flag"
assert_contains "$RUN_STDOUT" "--teammate-mode <mode>" "start alias teammate mode flag"

run_cmd "$RALPH_BIN" init --help
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected ralph init --help exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Usage: ralph init [OPTIONS]" "init help usage"
assert_contains "$RUN_STDOUT" "--project <path>" "init help project flag"
assert_contains "$RUN_STDOUT" "--stealth" "init help stealth flag"

run_cmd "$RALPH_BIN" upgrade --help
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected ralph upgrade --help exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Usage: ralph upgrade [OPTIONS]" "upgrade help usage"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
run_cmd "$RALPH_BIN" upgrade --project "$TMP_ROOT"
[[ "$RUN_STATUS" == "1" ]] || { echo "Expected ralph upgrade precondition failure exit 1" >&2; exit 1; }
assert_contains "$RUN_STDERR" "no upgradeable Ralph layout found" "upgrade precondition error"

# Unknown flags starting with - are passed through to the CLI agent (not rejected by ralph)
run_cmd "$RALPH_BIN" start --definitely-invalid
[[ "$RUN_STATUS" != "2" ]] || { echo "Expected passthrough flag not to be rejected by ralph (exit 2)" >&2; exit 1; }
assert_contains "$RUN_STDERR" "Reminder: 'ralph' is the default runtime command" "alias reminder on start invocation"

# Positional args that don't start with - are still rejected by ralph
run_cmd "$RALPH_BIN" start notaflag
[[ "$RUN_STATUS" == "2" ]] || { echo "Expected positional arg to exit 2" >&2; exit 1; }
assert_contains "$RUN_STDOUT$RUN_STDERR" "Unknown option: notaflag" "positional arg rejected"

echo "test_cli_dispatch.sh: PASS"
