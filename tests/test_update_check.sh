#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RALPH_BIN="$(cd "$SCRIPT_DIR/.." && pwd)/ralph"
TMP_ROOT="$(mktemp -d)"
MOCK_BIN="$TMP_ROOT/bin"
FAKE_GIT_DIR="$TMP_ROOT/git-dir"
mkdir -p "$MOCK_BIN" "$FAKE_GIT_DIR"
cp "$SCRIPT_DIR/fixtures/update-check-git" "$MOCK_BIN/git"
chmod +x "$MOCK_BIN/git"
trap 'rm -rf "$TMP_ROOT"' EXIT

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

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "Assertion failed: $label" >&2
    echo "Did not expect to find: $needle" >&2
    echo "Actual output:" >&2
    echo "$haystack" >&2
    exit 1
  fi
}

reset_fake_git() {
  rm -f "$FAKE_GIT_DIR/calls" "$FAKE_GIT_DIR/pulled" "$FAKE_GIT_DIR/ralph-update-check.timestamp"
}

RUN_STATUS=0
RUN_STDOUT=""
RUN_STDERR=""

run_noninteractive() {
  local scenario="$1"
  local interval="${2:-0}"
  local stdout_file="$TMP_ROOT/stdout"
  local stderr_file="$TMP_ROOT/stderr"
  set +e
  PATH="$MOCK_BIN:$PATH" \
    FAKE_GIT_DIR="$FAKE_GIT_DIR" \
    RALPH_UPDATE_TEST_SCENARIO="$scenario" \
    RALPH_UPDATE_CHECK_INTERVAL_SECONDS="$interval" \
    RALPH_UPDATE_FETCH_TIMEOUT_SECONDS=2 \
    "$RALPH_BIN" --help > "$stdout_file" 2> "$stderr_file"
  RUN_STATUS=$?
  set -e
  RUN_STDOUT="$(<"$stdout_file")"
  RUN_STDERR="$(<"$stderr_file")"
}

run_interactive() {
  local scenario="$1"
  local response="$2"
  local transcript="$TMP_ROOT/transcript"
  set +e
  if script --version 2>&1 | grep -qi 'util-linux'; then
    printf '%s\n' "$response" | \
      PATH="$MOCK_BIN:$PATH" \
      FAKE_GIT_DIR="$FAKE_GIT_DIR" \
      RALPH_UPDATE_TEST_SCENARIO="$scenario" \
      RALPH_UPDATE_CHECK_INTERVAL_SECONDS=0 \
      RALPH_UPDATE_FETCH_TIMEOUT_SECONDS=2 \
      script -qefc "'$RALPH_BIN' --help" /dev/null > "$transcript" 2>&1
  else
    printf '%s\n' "$response" | \
      PATH="$MOCK_BIN:$PATH" \
      FAKE_GIT_DIR="$FAKE_GIT_DIR" \
      RALPH_UPDATE_TEST_SCENARIO="$scenario" \
      RALPH_UPDATE_CHECK_INTERVAL_SECONDS=0 \
      RALPH_UPDATE_FETCH_TIMEOUT_SECONDS=2 \
      script -q /dev/null "$RALPH_BIN" --help > "$transcript" 2>&1
  fi
  RUN_STATUS=$?
  set -e
  RUN_STDOUT="$(<"$transcript")"
  RUN_STDERR=""
}

reset_fake_git
run_noninteractive current
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected current checkout to exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "current checkout continues to command"
assert_not_contains "$RUN_STDERR" "Warning:" "current checkout is quiet"

reset_fake_git
run_noninteractive behind
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected behind non-TTY checkout to exit 0" >&2; exit 1; }
assert_contains "$RUN_STDERR" "behind origin/main by 3 commit(s)" "non-TTY behind warning"
assert_contains "$RUN_STDERR" "pull --ff-only" "non-TTY update guidance"
[[ ! -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Non-TTY check must not pull" >&2; exit 1; }

reset_fake_git
run_noninteractive dirty
assert_contains "$RUN_STDERR" "checkout is dirty" "dirty checkout refusal"
[[ ! -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Dirty checkout must not pull" >&2; exit 1; }

reset_fake_git
run_noninteractive diverged
assert_contains "$RUN_STDERR" "checkout has diverged" "diverged checkout refusal"
[[ ! -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Diverged checkout must not pull" >&2; exit 1; }

reset_fake_git
run_noninteractive fetch-failure
[[ "$RUN_STATUS" == "0" ]] || { echo "Fetch failure must not block Ralph" >&2; exit 1; }
assert_contains "$RUN_STDERR" "unable to check origin/main" "fetch failure warning"
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "fetch failure continues to command"

reset_fake_git
run_noninteractive fetch-timeout
[[ "$RUN_STATUS" == "0" ]] || { echo "Fetch timeout must not block Ralph" >&2; exit 1; }
assert_contains "$RUN_STDERR" "unable to check origin/main" "fetch timeout warning"
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "fetch timeout continues to command"

reset_fake_git
PATH="$MOCK_BIN:$PATH" \
  FAKE_GIT_DIR="$FAKE_GIT_DIR" \
  RALPH_UPDATE_TEST_SCENARIO=behind \
  RALPH_SKIP_UPDATE_CHECK=1 \
  "$RALPH_BIN" --help >/dev/null
[[ ! -f "$FAKE_GIT_DIR/calls" ]] || { echo "Skipped update check must not invoke git fetch" >&2; exit 1; }

reset_fake_git
run_noninteractive current 3600
run_noninteractive current 3600
fetch_count="$(grep -c '^fetch$' "$FAKE_GIT_DIR/calls")"
[[ "$fetch_count" == "1" ]] || { echo "Expected cached update check to fetch once, got $fetch_count" >&2; exit 1; }

reset_fake_git
run_interactive behind n
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected declined update to exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Pull the latest changes now?" "interactive update prompt"
assert_contains "$RUN_STDOUT" "Continuing with the installed Ralph version." "declined update behavior"
[[ ! -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Declined update must not pull" >&2; exit 1; }

reset_fake_git
run_interactive behind y
[[ "$RUN_STATUS" == "0" ]] || { echo "Expected accepted update to exit 0" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Ralph updated successfully" "accepted update confirmation"
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "updated launcher re-executes requested command"
[[ -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Accepted update must pull" >&2; exit 1; }

reset_fake_git
run_interactive pull-failure y
[[ "$RUN_STATUS" == "0" ]] || { echo "Pull failure must not block Ralph" >&2; exit 1; }
assert_contains "$RUN_STDOUT" "Ralph update failed" "pull failure warning"
assert_contains "$RUN_STDOUT" "Usage: ralph [OPTIONS]" "pull failure continues to command"
[[ ! -f "$FAKE_GIT_DIR/pulled" ]] || { echo "Failed pull must not mark checkout updated" >&2; exit 1; }

echo "test_update_check.sh: PASS"
