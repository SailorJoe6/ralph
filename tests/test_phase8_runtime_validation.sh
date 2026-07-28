#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RALPH_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
START_BIN="$RALPH_DIR/start"

if [[ ! -x "$START_BIN" ]]; then
  echo "Expected executable not found: $START_BIN" >&2
  exit 1
fi

assert_eq() {
  local actual="$1"
  local expected="$2"
  local label="$3"
  if [[ "$actual" != "$expected" ]]; then
    echo "Assertion failed: $label" >&2
    echo "  expected: $expected" >&2
    echo "  actual:   $actual" >&2
    exit 1
  fi
}

assert_exists() {
  local path="$1"
  local label="$2"
  if [[ ! -e "$path" ]]; then
    echo "Assertion failed: $label" >&2
    echo "Missing path: $path" >&2
    exit 1
  fi
}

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

RUN_STATUS=0
RUN_STDOUT=""
RUN_STDERR=""

run_start() {
  local cwd="$1"
  local home_dir="$2"
  local path_prefix="$3"
  shift 3

  local stdout_file
  local stderr_file
  local path_value

  stdout_file="$(mktemp)"
  stderr_file="$(mktemp)"
  path_value="$PATH"
  if [[ -n "$path_prefix" ]]; then
    path_value="$path_prefix:$PATH"
  fi

  set +e
  (
    cd "$cwd"
    HOME="$home_dir" PATH="$path_value" "$@"
  ) >"$stdout_file" 2>"$stderr_file"
  RUN_STATUS=$?
  set -e
  RUN_STDOUT="$(cat "$stdout_file")"
  RUN_STDERR="$(cat "$stderr_file")"
  rm -f "$stdout_file" "$stderr_file"
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# Case 1: default no-docs flow uses prepare prompt.
HOME1="$TMP_ROOT/home-default-prepare"
PROJECT1="$TMP_ROOT/project-default-prepare"
FAKE_BIN1="$TMP_ROOT/fake-bin-default-prepare"
TOOL_LOG1="$TMP_ROOT/default-prepare.log"
mkdir -p "$HOME1/.ralph" "$PROJECT1/.ralph/prompts" "$FAKE_BIN1"
cat > "$FAKE_BIN1/claude" <<'EOF_FAKE_CLAUDE_DEFAULT_PREPARE'
#!/usr/bin/env bash
set -euo pipefail
: "${TOOL_LOG:?}"
printf 'claude:' >> "$TOOL_LOG"
for arg in "$@"; do
  printf '[%s]' "$arg" >> "$TOOL_LOG"
done
printf '\n' >> "$TOOL_LOG"
exit 7
EOF_FAKE_CLAUDE_DEFAULT_PREPARE
cat > "$FAKE_BIN1/codex" <<'EOF_FAKE_CODEX_DEFAULT_PREPARE'
#!/usr/bin/env bash
set -euo pipefail
: "${TOOL_LOG:?}"
printf 'codex:' >> "$TOOL_LOG"
for arg in "$@"; do
  printf '[%s]' "$arg" >> "$TOOL_LOG"
done
printf '\n' >> "$TOOL_LOG"
exit 7
EOF_FAKE_CODEX_DEFAULT_PREPARE
chmod +x "$FAKE_BIN1/claude" "$FAKE_BIN1/codex"
cat > "$PROJECT1/.ralph/prompts/prepare.md" <<'EOF_PREPARE_WITH_FRONTMATTER'
---
name: prepare
description: test frontmatter
---
PREPARE_PROMPT_TEXT
EOF_PREPARE_WITH_FRONTMATTER

rm -f "$TOOL_LOG1"
run_start "$PROJECT1" "$HOME1" "$FAKE_BIN1" env TOOL_LOG="$TOOL_LOG1" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "default prepare Claude exit status"
DEFAULT_PREPARE_CLAUDE="$(cat "$TOOL_LOG1")"
assert_contains "$DEFAULT_PREPARE_CLAUDE" "claude:" "default flow uses Claude by default"
assert_contains "$DEFAULT_PREPARE_CLAUDE" "[PREPARE_PROMPT_TEXT]" "default flow uses prepare prompt for Claude"
assert_not_contains "$DEFAULT_PREPARE_CLAUDE" "[name: prepare]" "default flow strips prepare frontmatter for Claude"

cat > "$HOME1/.ralph/.env" <<'EOF_HOME_DEFAULT_PREPARE'
USECODEX=1
EOF_HOME_DEFAULT_PREPARE

rm -f "$TOOL_LOG1"
run_start "$PROJECT1" "$HOME1" "$FAKE_BIN1" env TOOL_LOG="$TOOL_LOG1" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "default prepare Codex exit status"
DEFAULT_PREPARE_CODEX="$(cat "$TOOL_LOG1")"
assert_contains "$DEFAULT_PREPARE_CODEX" "codex:" "default flow uses Codex when configured"
assert_contains "$DEFAULT_PREPARE_CODEX" "[PREPARE_PROMPT_TEXT]" "default flow uses prepare prompt for Codex"
assert_not_contains "$DEFAULT_PREPARE_CODEX" "[name: prepare]" "default flow strips prepare frontmatter for Codex"

# Case 1b: blocked docs nested under blocked/ still trigger blocked prompt.
HOME1B="$TMP_ROOT/home-blocked-nested"
PROJECT1B="$TMP_ROOT/project-blocked-nested"
FAKE_BIN1B="$TMP_ROOT/fake-bin-blocked-nested"
TOOL_LOG1B="$TMP_ROOT/blocked-nested.log"
mkdir -p "$HOME1B/.ralph" "$PROJECT1B/.ralph/prompts" "$PROJECT1B/.ralph/plans/blocked/nested" "$FAKE_BIN1B"
cat > "$FAKE_BIN1B/claude" <<'EOF_FAKE_CLAUDE_BLOCKED_NESTED'
#!/usr/bin/env bash
set -euo pipefail
: "${TOOL_LOG:?}"
printf 'claude:' >> "$TOOL_LOG"
for arg in "$@"; do
  printf '[%s]' "$arg" >> "$TOOL_LOG"
done
printf '\n' >> "$TOOL_LOG"
exit 7
EOF_FAKE_CLAUDE_BLOCKED_NESTED
chmod +x "$FAKE_BIN1B/claude"
cat > "$PROJECT1B/.ralph/prompts/blocked.md" <<'EOF_BLOCKED_WITH_FRONTMATTER'
---
name: blocked
description: test frontmatter
---
BLOCKED_PROMPT_TEXT
EOF_BLOCKED_WITH_FRONTMATTER
printf 'blocked spec\n' > "$PROJECT1B/.ralph/plans/blocked/nested/SPECIFICATION.md"

rm -f "$TOOL_LOG1B"
run_start "$PROJECT1B" "$HOME1B" "$FAKE_BIN1B" env TOOL_LOG="$TOOL_LOG1B" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "blocked nested Claude exit status"
BLOCKED_NESTED_CLAUDE="$(cat "$TOOL_LOG1B")"
assert_contains "$BLOCKED_NESTED_CLAUDE" "claude:" "blocked nested uses Claude by default"
assert_contains "$BLOCKED_NESTED_CLAUDE" "[BLOCKED_PROMPT_TEXT]" "blocked nested uses blocked prompt"
assert_not_contains "$BLOCKED_NESTED_CLAUDE" "[name: blocked]" "blocked flow strips frontmatter"

# Case 2: missing active instruction shows skill template-copy guidance.
HOME1="$TMP_ROOT/home-missing-prompt"
PROJECT1="$TMP_ROOT/project-missing-prompt"
mkdir -p "$HOME1" "$PROJECT1/.ralph/prompts"

run_start "$PROJECT1" "$HOME1" "" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "missing prompt exit status"
assert_contains "$RUN_STDOUT$RUN_STDERR" "Instruction file not found: $PROJECT1/.ralph/skills/prepare/SKILL.md" "missing instruction path"
assert_contains "$RUN_STDOUT$RUN_STDERR" "/skills/default/prepare/SKILL.md" "missing prepare skill template guidance"
assert_contains "$RUN_STDOUT$RUN_STDERR" "$PROJECT1/.ralph/skills/prepare/SKILL.md" "missing skill destination guidance"

# Case 3: unattended execute mode writes logs to .ralph/logs.
HOME2="$TMP_ROOT/home-unattended"
PROJECT2="$TMP_ROOT/project-unattended"
FAKE_BIN2="$TMP_ROOT/fake-bin-unattended"
mkdir -p "$HOME2" "$PROJECT2/.ralph/prompts" "$PROJECT2/.ralph/plans" "$FAKE_BIN2"
cat > "$FAKE_BIN2/claude" <<'EOF_FAKE_CLAUDE_UNATTENDED'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-claude 0.0.0"
  exit 0
fi
echo "fake-claude-stdout"
echo "fake-claude-stderr" >&2
exit 7
EOF_FAKE_CLAUDE_UNATTENDED
chmod +x "$FAKE_BIN2/claude"
printf 'execute prompt\n' > "$PROJECT2/.ralph/prompts/execute.md"
printf 'handoff prompt\n' > "$PROJECT2/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2/.ralph/plans/EXECUTION_PLAN.md"

# Add no-op sleep to speed up retry loop in tests
cat > "$FAKE_BIN2/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2/sleep"

run_start "$PROJECT2" "$HOME2" "$FAKE_BIN2" "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "1" "unattended execute failure exit status"
assert_exists "$PROJECT2/.ralph/logs/EXECUTION_LOG.md" "unattended output log path"
assert_exists "$PROJECT2/.ralph/logs/ERROR_LOG.md" "unattended error log path"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "Pass 1 (attempt 1):" "unattended output log pass header"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "fake-claude-stdout" "unattended output capture"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "DIAGNOSTIC" "unattended diagnostic captured"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "FINAL: All 4 attempts failed" "unattended final failure message"
assert_contains "$(cat "$PROJECT2/.ralph/logs/ERROR_LOG.md")" "fake-claude-stderr" "unattended error capture"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "!!! RALPH FAILURE: unattended pass 1 after 4 attempts" "unattended failure marker in execution log"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "Ralph: last error lines before ERROR_LOG is overwritten:" "unattended error tail label in execution log"
assert_contains "$(cat "$PROJECT2/.ralph/logs/EXECUTION_LOG.md")" "fake-claude-stderr" "unattended error tail copied to execution log"
assert_contains "$RUN_STDERR" "Ralph: unattended pass 1 after 4 attempts failed with exit code 7." "unattended failure summary on stderr"
assert_contains "$RUN_STDERR" "Ralph: execution log:" "unattended failure points to execution log"
assert_contains "$RUN_STDERR" "Ralph: error log:" "unattended failure points to error log"

# Case 3a: unattended SIGINT exits visibly with 130 instead of silent success.
HOME2I="$TMP_ROOT/home-unattended-interrupt"
PROJECT2I="$TMP_ROOT/project-unattended-interrupt"
FAKE_BIN2I="$TMP_ROOT/fake-bin-unattended-interrupt"
mkdir -p "$HOME2I" "$PROJECT2I/.ralph/prompts" "$PROJECT2I/.ralph/plans" "$FAKE_BIN2I"
cat > "$FAKE_BIN2I/codex" <<'EOF_FAKE_CODEX_INTERRUPT'
#!/usr/bin/env bash
echo "task interrupted" >&2
exit 130
EOF_FAKE_CODEX_INTERRUPT
chmod +x "$FAKE_BIN2I/codex"
printf 'execute prompt\n' > "$PROJECT2I/.ralph/prompts/execute.md"
printf 'handoff prompt\n' > "$PROJECT2I/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2I/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2I/.ralph/plans/EXECUTION_PLAN.md"

run_start "$PROJECT2I" "$HOME2I" "$FAKE_BIN2I" "$START_BIN" --codex --unattended
assert_eq "$RUN_STATUS" "130" "unattended interrupt exit status"
assert_contains "$RUN_STDERR" "Ralph interrupted by child process exit status 130 (SIGINT). Exiting with status 130." "unattended interrupt message names authoritative source"
assert_contains "$(cat "$PROJECT2I/.ralph/logs/EXECUTION_LOG.md")" "Exiting with status 130" "unattended interrupt logged"

# Case 3a-1: child status 130 is attempted exactly once (never retried).
INTERRUPT_COUNT2I="$TMP_ROOT/unattended-interrupt-count.txt"
cat > "$FAKE_BIN2I/codex" <<'EOF_FAKE_CODEX_INTERRUPT_COUNT'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-codex 0.0.0"
  exit 0
fi
: "${COUNT_FILE:?}"
printf 'attempt\n' >> "$COUNT_FILE"
echo "task interrupted" >&2
exit 130
EOF_FAKE_CODEX_INTERRUPT_COUNT
chmod +x "$FAKE_BIN2I/codex"
cat > "$FAKE_BIN2I/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2I/sleep"
printf '' > "$INTERRUPT_COUNT2I"
run_start "$PROJECT2I" "$HOME2I" "$FAKE_BIN2I" env COUNT_FILE="$INTERRUPT_COUNT2I" "$START_BIN" --codex --unattended
assert_eq "$RUN_STATUS" "130" "status-130 Codex exit status"
assert_eq "$(wc -l < "$INTERRUPT_COUNT2I" | tr -d '[:space:]')" "1" "status-130 Codex is not retried"

# Case 3a-2: successful Codex pass whose stderr transcript quotes interrupt
# vocabulary (including a Git diff of ERROR_LOG.md) still reaches handoff and
# the next loop step.
HOME2S="$TMP_ROOT/home-codex-false-positive"
PROJECT2S="$TMP_ROOT/project-codex-false-positive"
FAKE_BIN2S="$TMP_ROOT/fake-bin-codex-false-positive"
ARGS_LOG2S="$TMP_ROOT/codex-false-positive-args.log"
COUNT_FILE2S="$TMP_ROOT/codex-false-positive-count.txt"
mkdir -p "$HOME2S" "$PROJECT2S/.ralph/prompts" "$PROJECT2S/.ralph/plans" "$FAKE_BIN2S"
cat > "$FAKE_BIN2S/codex" <<'EOF_FAKE_CODEX_FALSE_POSITIVE'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-codex 0.0.0"
  exit 0
fi
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
# Ordinary Codex transcript noise: prose, quoted strings, and a self
# referential diff of the error log. None of this is process control.
cat >&2 <<'EOF_TRANSCRIPT'
thinking: the turn was previously interrupted, so I re-read the plan
tested the matcher against "SIGINT", "signal 2", and "task interrupted"
diff --git a/.ralph/logs/ERROR_LOG.md b/.ralph/logs/ERROR_LOG.md
--- a/.ralph/logs/ERROR_LOG.md
+++ b/.ralph/logs/ERROR_LOG.md
+task interrupted
+sigint
+signal 2
task_complete
EOF_TRANSCRIPT
if [[ "$count" -ge 3 ]]; then
  echo "codex false-positive loop stop" >&2
  exit 7
fi
exit 0
EOF_FAKE_CODEX_FALSE_POSITIVE
chmod +x "$FAKE_BIN2S/codex"
cat > "$FAKE_BIN2S/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2S/sleep"
printf 'CODEX_FP_EXECUTE_TEXT\n' > "$PROJECT2S/.ralph/prompts/execute.md"
printf 'CODEX_FP_HANDOFF_TEXT\n' > "$PROJECT2S/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2S/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2S/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$ARGS_LOG2S" "$COUNT_FILE2S"
run_start "$PROJECT2S" "$HOME2S" "$FAKE_BIN2S" env ARGS_LOG="$ARGS_LOG2S" COUNT_FILE="$COUNT_FILE2S" "$START_BIN" --codex --unattended
assert_eq "$RUN_STATUS" "1" "successful Codex transcript continues until the later failure"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "interrupt vocabulary in successful Codex stderr is harmless"
CODEX_FP_EXECUTE="$(sed -n '1p' "$ARGS_LOG2S")"
CODEX_FP_HANDOFF="$(sed -n '2p' "$ARGS_LOG2S")"
CODEX_FP_NEXT_PASS="$(sed -n '3p' "$ARGS_LOG2S")"
assert_contains "$CODEX_FP_EXECUTE" "[exec][CODEX_FP_EXECUTE_TEXT]" "successful Codex pass runs execute prompt"
assert_contains "$CODEX_FP_HANDOFF" "[exec][resume]" "successful Codex pass reaches handoff"
assert_contains "$CODEX_FP_HANDOFF" "[CODEX_FP_HANDOFF_TEXT]" "handoff receives the handoff prompt"
assert_contains "$CODEX_FP_NEXT_PASS" "[exec][CODEX_FP_EXECUTE_TEXT]" "successful Codex pass continues into the next loop step"

# Case 3a-3: backend-aware Claude classification.
#   - status 0 with incidental interrupt vocabulary stays successful
#   - nonzero with the exact whole-line marker exits 130 after one attempt
#   - nonzero with the same words as prose still retries four times
HOME2C1="$TMP_ROOT/home-claude-classification"
PROJECT2C1="$TMP_ROOT/project-claude-classification"
FAKE_BIN2C1="$TMP_ROOT/fake-bin-claude-classification"
COUNT_FILE2C1="$TMP_ROOT/claude-classification-count.txt"
mkdir -p "$HOME2C1" "$PROJECT2C1/.ralph/prompts" "$PROJECT2C1/.ralph/plans" "$FAKE_BIN2C1"
cat > "$FAKE_BIN2C1/claude" <<'EOF_FAKE_CLAUDE_CLASSIFICATION'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-claude 0.0.0"
  exit 0
fi
: "${COUNT_FILE:?}"
printf 'attempt\n' >> "$COUNT_FILE"
case "${CLAUDE_CASE:-}" in
  success-with-vocabulary)
    printf 'the turn was previously interrupted; SIGINT and signal 2 were quoted\n' >&2
    # Second and later calls (handoff, next pass) end the loop.
    if [[ "$(wc -l < "$COUNT_FILE" | tr -d '[:space:]')" -ge 2 ]]; then
      exit 7
    fi
    exit 0
    ;;
  exact-marker)
    # Claude emits its interrupt message at column 0. Trailing whitespace and
    # mixed case are tolerated; leading whitespace is not (see diff-context).
    printf 'starting work\nTask Interrupted  \n' >&2
    exit 1
    ;;
  prose-only)
    printf 'the model said task interrupted in a sentence about interrupts\n' >&2
    exit 1
    ;;
  diff-context)
    # ralph-by0: Claude quotes a Git diff of the error log. A diff *context*
    # line carries a single leading space and an added line carries '+', so
    # neither may be accepted as a verified interrupt message.
    printf 'diff --git a/.ralph/logs/ERROR_LOG.md b/.ralph/logs/ERROR_LOG.md\n' >&2
    printf '@@ -1,3 +1,4 @@\n' >&2
    printf ' task interrupted\n' >&2
    printf '+task interrupted\n' >&2
    printf '\n```\n    task interrupted\n```\n' >&2
    exit 1
    ;;
esac
exit 1
EOF_FAKE_CLAUDE_CLASSIFICATION
chmod +x "$FAKE_BIN2C1/claude"
cat > "$FAKE_BIN2C1/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2C1/sleep"
printf 'CLAUDE_CLASS_EXECUTE_TEXT\n' > "$PROJECT2C1/.ralph/prompts/execute.md"
printf 'CLAUDE_CLASS_HANDOFF_TEXT\n' > "$PROJECT2C1/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2C1/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2C1/.ralph/plans/EXECUTION_PLAN.md"

printf '' > "$COUNT_FILE2C1"
run_start "$PROJECT2C1" "$HOME2C1" "$FAKE_BIN2C1" env COUNT_FILE="$COUNT_FILE2C1" CLAUDE_CASE=success-with-vocabulary "$START_BIN" --unattended
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "incidental Claude interrupt vocabulary is harmless"
assert_contains "$RUN_STDERR" "!!! RALPH FAILURE:" "successful Claude pass proceeds past classification to later failure"

printf '' > "$COUNT_FILE2C1"
run_start "$PROJECT2C1" "$HOME2C1" "$FAKE_BIN2C1" env COUNT_FILE="$COUNT_FILE2C1" CLAUDE_CASE=exact-marker "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "130" "exact Claude marker exits 130"
assert_contains "$RUN_STDERR" "Ralph interrupted by verified Claude interrupt message. Exiting with status 130." "exact Claude marker names its source"
assert_eq "$(wc -l < "$COUNT_FILE2C1" | tr -d '[:space:]')" "1" "exact Claude marker is not retried"

printf '' > "$COUNT_FILE2C1"
run_start "$PROJECT2C1" "$HOME2C1" "$FAKE_BIN2C1" env COUNT_FILE="$COUNT_FILE2C1" CLAUDE_CASE=prose-only "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "1" "Claude prose containing interrupt words is an ordinary failure"
assert_eq "$(wc -l < "$COUNT_FILE2C1" | tr -d '[:space:]')" "4" "Claude prose failure uses the full four-attempt schedule"

# ralph-by0: an indented marker inside a quoted Git diff of the error log must
# stay an ordinary retriable failure. Leading-whitespace tolerance previously
# made a diff context line ("␣task interrupted") a verified interrupt, which
# deleted the four-attempt schedule and stopped the loop with exit 130.
printf '' > "$COUNT_FILE2C1"
run_start "$PROJECT2C1" "$HOME2C1" "$FAKE_BIN2C1" env COUNT_FILE="$COUNT_FILE2C1" CLAUDE_CASE=diff-context "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "1" "an indented marker in a quoted diff is not a Claude interrupt"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "a diff of ERROR_LOG.md cannot interrupt a Claude pass"
assert_eq "$(wc -l < "$COUNT_FILE2C1" | tr -d '[:space:]')" "4" "a diff-context marker keeps the four-attempt schedule"
assert_contains "$(cat "$PROJECT2C1/.ralph/logs/ERROR_LOG.md")" " task interrupted" "the diff-context fixture really emitted an indented marker"

# Case 3a-4: Codex never uses a text fallback. An ordinary nonzero Codex
# failure whose stderr contains the exact marker still retries four times.
HOME2C2="$TMP_ROOT/home-codex-no-fallback"
PROJECT2C2="$TMP_ROOT/project-codex-no-fallback"
FAKE_BIN2C2="$TMP_ROOT/fake-bin-codex-no-fallback"
COUNT_FILE2C2="$TMP_ROOT/codex-no-fallback-count.txt"
mkdir -p "$HOME2C2" "$PROJECT2C2/.ralph/prompts" "$PROJECT2C2/.ralph/plans" "$FAKE_BIN2C2"
cat > "$FAKE_BIN2C2/codex" <<'EOF_FAKE_CODEX_NO_FALLBACK'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-codex 0.0.0"
  exit 0
fi
: "${COUNT_FILE:?}"
printf 'attempt\n' >> "$COUNT_FILE"
printf 'task interrupted\n' >&2
exit 7
EOF_FAKE_CODEX_NO_FALLBACK
chmod +x "$FAKE_BIN2C2/codex"
cat > "$FAKE_BIN2C2/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2C2/sleep"
printf 'CODEX_NO_FALLBACK_EXECUTE_TEXT\n' > "$PROJECT2C2/.ralph/prompts/execute.md"
printf 'spec\n' > "$PROJECT2C2/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2C2/.ralph/plans/EXECUTION_PLAN.md"

printf '' > "$COUNT_FILE2C2"
run_start "$PROJECT2C2" "$HOME2C2" "$FAKE_BIN2C2" env COUNT_FILE="$COUNT_FILE2C2" "$START_BIN" --codex --unattended
assert_eq "$RUN_STATUS" "1" "Codex has no textual interrupt fallback"
assert_eq "$(wc -l < "$COUNT_FILE2C2" | tr -d '[:space:]')" "4" "nonzero Codex failure keeps the four-attempt schedule"
assert_contains "$(cat "$PROJECT2C2/.ralph/logs/EXECUTION_LOG.md")" "FINAL: All 4 attempts failed" "nonzero Codex failure reaches the final summary"

# Case 3a-5: current-attempt log isolation. A large pre-existing ERROR_LOG must
# neither classify the current attempt nor hide its stderr from diagnostics.
HOME2W="$TMP_ROOT/home-log-window"
PROJECT2W="$TMP_ROOT/project-log-window"
FAKE_BIN2W="$TMP_ROOT/fake-bin-log-window"
COUNT_FILE2W="$TMP_ROOT/log-window-count.txt"
mkdir -p "$HOME2W" "$PROJECT2W/.ralph/prompts" "$PROJECT2W/.ralph/plans" "$PROJECT2W/.ralph/logs" "$FAKE_BIN2W"
cat > "$FAKE_BIN2W/claude" <<'EOF_FAKE_CLAUDE_LOG_WINDOW'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-claude 0.0.0"
  exit 0
fi
: "${COUNT_FILE:?}"
printf 'attempt\n' >> "$COUNT_FILE"
printf 'current-attempt-stderr-marker\n' >&2
exit 7
EOF_FAKE_CLAUDE_LOG_WINDOW
chmod +x "$FAKE_BIN2W/claude"
cat > "$FAKE_BIN2W/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2W/sleep"
printf 'LOG_WINDOW_EXECUTE_TEXT\n' > "$PROJECT2W/.ralph/prompts/execute.md"
printf 'spec\n' > "$PROJECT2W/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2W/.ralph/plans/EXECUTION_PLAN.md"
# Stale error log: larger than the current attempt's stderr and containing the
# exact Claude compatibility marker on its own line.
{
  printf 'task interrupted\n'
  for _ in $(seq 1 200); do
    printf 'stale prior pass content that is much longer than this attempt\n'
  done
} > "$PROJECT2W/.ralph/logs/ERROR_LOG.md"

printf '' > "$COUNT_FILE2W"
run_start "$PROJECT2W" "$HOME2W" "$FAKE_BIN2W" env COUNT_FILE="$COUNT_FILE2W" "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "1" "stale error log content does not classify the current attempt"
assert_eq "$(wc -l < "$COUNT_FILE2W" | tr -d '[:space:]')" "4" "stale marker does not shorten the retry schedule"
LOG_WINDOW_ERROR_LOG="$(cat "$PROJECT2W/.ralph/logs/ERROR_LOG.md")"
assert_contains "$LOG_WINDOW_ERROR_LOG" "current-attempt-stderr-marker" "current attempt stderr is captured"
assert_not_contains "$LOG_WINDOW_ERROR_LOG" "stale prior pass content" "truncating redirection clears prior pass stderr"
# The diagnostic block itself (not the final failure summary) must show the
# current attempt's stderr even though the prior log was larger.
LOG_WINDOW_DIAGNOSTIC="$(
  awk '/--- DIAGNOSTIC \(pass 1, attempt 1\) ---/{capture=1} capture{print} /--- END DIAGNOSTIC ---/{if (capture) exit}' \
    "$PROJECT2W/.ralph/logs/EXECUTION_LOG.md"
)"
assert_contains "$LOG_WINDOW_DIAGNOSTIC" "current-attempt-stderr-marker" "diagnostics show current attempt stderr despite a larger prior log"
assert_not_contains "$LOG_WINDOW_DIAGNOSTIC" "stale prior pass content" "diagnostics exclude prior pass stderr"

# ---------------------------------------------------------------------------
# Slice 2: the outcome contract holds at the handoff and callback boundaries.
#
# These cases share one project scaffold and one fake Codex/Claude whose
# behavior is selected per-invocation-number through HANDOFF_CASE. A callback
# and the handoff prompt both drop sentinel files so the tests can prove which
# boundaries were crossed and which were skipped.
# ---------------------------------------------------------------------------
HOME2H="$TMP_ROOT/home-handoff-boundary"
PROJECT2H="$TMP_ROOT/project-handoff-boundary"
FAKE_BIN2H="$TMP_ROOT/fake-bin-handoff-boundary"
ARGS_LOG2H="$TMP_ROOT/handoff-boundary-args.log"
COUNT_FILE2H="$TMP_ROOT/handoff-boundary-count.txt"
CALLBACK2H="$TMP_ROOT/handoff-boundary-callback.sh"
CALLBACK_SENTINEL2H="$TMP_ROOT/handoff-boundary-callback.sentinel"
mkdir -p "$HOME2H" "$PROJECT2H/.ralph/prompts" "$PROJECT2H/.ralph/plans" "$FAKE_BIN2H"

# One fake agent used as both codex and claude. Call 1 is the execute pass,
# call 2 is the handoff, call 3 (when reached) ends the loop.
cat > "$FAKE_BIN2H/agent" <<'EOF_FAKE_AGENT_HANDOFF'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-agent 0.0.0"
  exit 0
fi
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"

if [[ "$count" == "1" ]]; then
  # Execute pass. A successful Codex transcript legitimately contains a
  # self-referential diff of the error log plus a session id line.
  case "${HANDOFF_CASE:-}" in
    execute-interrupt-status)
      printf 'task interrupted\n' >&2
      exit 130
      ;;
  esac
  # The real header comes first, at column 0. Everything after it is transcript
  # data that must never become the resume target (ralph-4i0): a diffed session
  # id, an indented one, and a prose mention all appear below the real one.
  # Record that the hijack candidates really were emitted. Later passes truncate
  # ERROR_LOG, so a post-run assertion on that file would prove nothing.
  if [[ -n "${SESSION_HIJACK_SENTINEL:-}" ]]; then
    printf 'diffed-hijack-session emitted\n' >> "$SESSION_HIJACK_SENTINEL"
  fi
  cat >&2 <<'EOF_EXECUTE_TRANSCRIPT'
session id: handoff-boundary-session
thinking: the turn was previously interrupted, so I re-read the plan
diff --git a/.ralph/logs/ERROR_LOG.md b/.ralph/logs/ERROR_LOG.md
+session id: diffed-hijack-session
 session id: context-line-hijack-session
+task interrupted
+sigint
+signal 2
  session id: indented-hijack-session
the log said session id: prose-hijack-session in passing
task_complete
EOF_EXECUTE_TRANSCRIPT
  exit 0
fi

if [[ "$count" == "2" ]]; then
  # Handoff invocation.
  case "${HANDOFF_CASE:-}" in
    handoff-success-vocabulary)
      cat >&2 <<'EOF_HANDOFF_TRANSCRIPT'
the turn was previously interrupted
quoted markers: "SIGINT", "signal 2", "task interrupted"
diff --git a/.ralph/logs/ERROR_LOG.md b/.ralph/logs/ERROR_LOG.md
+task interrupted
task_complete
EOF_HANDOFF_TRANSCRIPT
      exit 0
      ;;
    handoff-interrupt-status)
      printf 'handoff aborted\n' >&2
      exit 130
      ;;
    handoff-exact-marker)
      # Column 0, as real Claude emits it. Trailing whitespace and case vary.
      printf 'starting handoff\nTask Interrupted  \n' >&2
      exit 1
      ;;
    handoff-diff-context)
      # ralph-by0 at the handoff boundary: an indented marker inside a quoted
      # diff of the error log must remain an ordinary non-fatal failure.
      printf 'diff --git a/.ralph/logs/ERROR_LOG.md b/.ralph/logs/ERROR_LOG.md\n' >&2
      printf ' task interrupted\n' >&2
      printf '+task interrupted\n' >&2
      exit 7
      ;;
    handoff-prose-failure)
      printf 'the model wrote task interrupted inside a sentence\n' >&2
      exit 7
      ;;
  esac
  exit 0
fi

# Call 3+: end the loop deterministically.
printf 'handoff boundary loop stop\n' >&2
exit 7
EOF_FAKE_AGENT_HANDOFF
chmod +x "$FAKE_BIN2H/agent"
cp "$FAKE_BIN2H/agent" "$FAKE_BIN2H/codex"
cp "$FAKE_BIN2H/agent" "$FAKE_BIN2H/claude"
cat > "$FAKE_BIN2H/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN2H/sleep"
cat > "$CALLBACK2H" <<EOF_CALLBACK_HANDOFF
#!/usr/bin/env bash
printf 'callback ran\n' >> "$CALLBACK_SENTINEL2H"
exit 0
EOF_CALLBACK_HANDOFF
chmod +x "$CALLBACK2H"
printf 'HANDOFF_BOUNDARY_EXECUTE_TEXT\n' > "$PROJECT2H/.ralph/prompts/execute.md"
printf 'HANDOFF_BOUNDARY_HANDOFF_TEXT\n' > "$PROJECT2H/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2H/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2H/.ralph/plans/EXECUTION_PLAN.md"

SESSION_HIJACK_SENTINEL2H="$TMP_ROOT/handoff-boundary-session-hijack.sentinel"
reset_handoff_boundary() {
  rm -f "$ARGS_LOG2H" "$COUNT_FILE2H" "$CALLBACK_SENTINEL2H" "$SESSION_HIJACK_SENTINEL2H"
  rm -f "$PROJECT2H/.ralph/logs/EXECUTION_LOG.md" "$PROJECT2H/.ralph/logs/ERROR_LOG.md"
}

# Case 3a-6: status-0 Codex handoff stderr full of interrupt vocabulary does not
# terminate Ralph. The loop reaches the next execute pass and runs the callback.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-success-vocabulary \
  SESSION_HIJACK_SENTINEL="$SESSION_HIJACK_SENTINEL2H" \
  "$START_BIN" --codex --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "1" "successful Codex handoff continues to the later failure"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "interrupt vocabulary in successful Codex handoff stderr is harmless"
# Call 1 is the execute pass, call 2 the handoff, calls 3-6 are the next pass's
# four failing attempts that end the loop.
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "6" "successful handoff reaches the next execute pass"
assert_contains "$(sed -n '3p' "$ARGS_LOG2H")" "[HANDOFF_BOUNDARY_EXECUTE_TEXT]" "the loop step after a successful handoff is an execute pass"
HANDOFF_OK_CALL="$(sed -n '2p' "$ARGS_LOG2H")"
assert_contains "$HANDOFF_OK_CALL" "[exec][resume]" "handoff invocation is a Codex resume"
assert_contains "$HANDOFF_OK_CALL" "[HANDOFF_BOUNDARY_HANDOFF_TEXT]" "handoff invocation receives the handoff prompt"
assert_contains "$HANDOFF_OK_CALL" "[handoff-boundary-session]" "unattended Codex handoff resumes the recorded session id"
# ralph-4i0: the transcript below the real header quotes four other session ids
# (diffed, diff-context, indented, and in prose). None may become the resume
# target, or handoff writes against a foreign rollout.
for hijack in diffed-hijack-session context-line-hijack-session \
  indented-hijack-session prose-hijack-session; do
  assert_not_contains "$HANDOFF_OK_CALL" "[$hijack]" "quoted session id '$hijack' cannot hijack the handoff resume"
done
# Guard the fixture: the hijack candidates really were emitted. Later passes
# truncate ERROR_LOG, so only a sentinel can prove this.
assert_exists "$SESSION_HIJACK_SENTINEL2H" "the execute transcript really quoted rival session ids"
assert_exists "$CALLBACK_SENTINEL2H" "callback runs after a successful handoff"

# Case 3a-7: child status 130 in the main pass runs neither handoff nor callback.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=execute-interrupt-status \
  "$START_BIN" --codex --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "130" "main-pass status 130 exits 130"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "1" "main-pass status 130 is attempted exactly once"
assert_contains "$RUN_STDERR" "Ralph interrupted by child process exit status 130 (SIGINT). Exiting with status 130." "main-pass interrupt names its source"
if [[ -e "$CALLBACK_SENTINEL2H" ]]; then
  echo "Assertion failed: main-pass interrupt must not run the callback" >&2
  exit 1
fi

# Case 3a-8: status 130 during unattended handoff exits 130 before the callback
# and the next pass, and the conclusion is visible on the console even though
# the handoff block redirects stderr into ERROR_LOG.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-interrupt-status \
  "$START_BIN" --codex --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "130" "handoff status 130 exits 130"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "2" "handoff status 130 stops before the next pass"
assert_contains "$RUN_STDERR" "Ralph interrupted by handoff child process exit status 130 (SIGINT). Exiting with status 130." "handoff interrupt names its source on the console"
assert_contains "$(cat "$PROJECT2H/.ralph/logs/EXECUTION_LOG.md")" "Ralph interrupted by handoff child process exit status 130 (SIGINT)" "handoff interrupt is appended to the execution log"
if [[ -e "$CALLBACK_SENTINEL2H" ]]; then
  echo "Assertion failed: handoff interrupt must not run the callback" >&2
  exit 1
fi

# Case 3a-9: Claude's exact marker still applies at the handoff boundary, and
# Codex still has no text fallback there.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-exact-marker \
  "$START_BIN" --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "130" "exact Claude marker during handoff exits 130"
assert_contains "$RUN_STDERR" "Ralph interrupted by verified Claude interrupt message during handoff. Exiting with status 130." "handoff Claude marker names its source"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "2" "handoff Claude marker stops before the next pass"
if [[ -e "$CALLBACK_SENTINEL2H" ]]; then
  echo "Assertion failed: handoff Claude marker must not run the callback" >&2
  exit 1
fi

reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-exact-marker \
  "$START_BIN" --codex --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "1" "the exact marker is not a Codex handoff interrupt"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "Codex handoff has no textual interrupt fallback"
assert_contains "$RUN_STDERR" "Warning: Handoff failed with status 1; continuing Ralph loop." "Codex handoff marker text is an ordinary handoff failure"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "6" "failed Codex handoff still continues the loop"
assert_contains "$(sed -n '3p' "$ARGS_LOG2H")" "[HANDOFF_BOUNDARY_EXECUTE_TEXT]" "the loop step after a failed Codex handoff is an execute pass"

# ralph-by0 at the handoff boundary: an indented marker inside a quoted diff of
# the error log is an ordinary non-fatal handoff failure for Claude too, so the
# loop continues and the callback still runs.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-diff-context \
  "$START_BIN" --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "1" "an indented marker in a handoff diff is not a Claude interrupt"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "a handoff diff of ERROR_LOG.md cannot interrupt Ralph"
assert_contains "$RUN_STDERR" "Warning: Handoff failed with status 7; continuing Ralph loop." "handoff diff-context text stays a non-fatal failure"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "6" "handoff diff-context failure continues the loop"
assert_exists "$CALLBACK_SENTINEL2H" "callback still runs after a handoff diff-context failure"

# Case 3a-10: an ordinary non-interrupt handoff failure keeps its warning, its
# failure summary, its non-fatal continuation, and the callback.
reset_handoff_boundary
run_start "$PROJECT2H" "$HOME2H" "$FAKE_BIN2H" \
  env ARGS_LOG="$ARGS_LOG2H" COUNT_FILE="$COUNT_FILE2H" HANDOFF_CASE=handoff-prose-failure \
  "$START_BIN" --codex --unattended --callback "$CALLBACK2H"
assert_eq "$RUN_STATUS" "1" "ordinary handoff failure continues to the later failure"
assert_not_contains "$RUN_STDERR" "Exiting with status 130" "ordinary handoff failure is not an interrupt"
assert_contains "$RUN_STDERR" "Warning: Handoff failed with status 7; continuing Ralph loop." "ordinary handoff failure warning is visible on the console"
assert_contains "$RUN_STDERR" "!!! RALPH FAILURE: handoff" "ordinary handoff failure prints its summary"
assert_eq "$(wc -l < "$ARGS_LOG2H" | tr -d '[:space:]')" "6" "ordinary handoff failure is non-fatal"
assert_contains "$(sed -n '3p' "$ARGS_LOG2H")" "[HANDOFF_BOUNDARY_EXECUTE_TEXT]" "the loop step after an ordinary handoff failure is an execute pass"
assert_exists "$CALLBACK_SENTINEL2H" "callback still runs after a non-fatal handoff failure"

# Case 3a-11: a real SIGINT delivered to a running Ralph process is forwarded to
# the agent, exits Ralph with 130, names the authoritative source, and runs
# neither handoff nor callback.
HOME2X="$TMP_ROOT/home-real-sigint"
PROJECT2X="$TMP_ROOT/project-real-sigint"
FAKE_BIN2X="$TMP_ROOT/fake-bin-real-sigint"
FORWARD_SENTINEL2X="$TMP_ROOT/real-sigint-forwarded.sentinel"
HANDOFF_SENTINEL2X="$TMP_ROOT/real-sigint-handoff.sentinel"
CALLBACK_SENTINEL2X="$TMP_ROOT/real-sigint-callback.sentinel"
CALLBACK2X="$TMP_ROOT/real-sigint-callback.sh"
AGENT_PID_FILE2X="$TMP_ROOT/real-sigint-agent.pid"
mkdir -p "$HOME2X" "$PROJECT2X/.ralph/prompts" "$PROJECT2X/.ralph/plans" "$FAKE_BIN2X"
cat > "$FAKE_BIN2X/codex" <<'EOF_FAKE_CODEX_REAL_SIGINT'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-codex 0.0.0"
  exit 0
fi
: "${FORWARD_SENTINEL:?}"
: "${AGENT_PID_FILE:?}"
if [[ "${1:-}" == "exec" && "${2:-}" == "resume" ]]; then
  : "${HANDOFF_SENTINEL:?}"
  printf 'handoff ran\n' >> "$HANDOFF_SENTINEL"
  exit 0
fi
# Record that Ralph's trap forwarded SIGINT into this process group, then exit
# the way an interrupted agent does. Ralph launches the agent under job control,
# so SIGINT is *not* inherited as ignored here and this trap is installable.
trap 'printf "sigint forwarded\n" >> "$FORWARD_SENTINEL"; exit 130' INT
printf '%s\n' "$$" > "$AGENT_PID_FILE"
# Bounded wait so a missed signal fails the assertions instead of hanging.
# `sleep &` + `wait` keeps the shell responsive to the trap between ticks.
for _ in $(seq 1 100); do
  sleep 0.1 &
  wait $! 2>/dev/null
done
exit 0
EOF_FAKE_CODEX_REAL_SIGINT
chmod +x "$FAKE_BIN2X/codex"
cat > "$CALLBACK2X" <<EOF_CALLBACK_REAL_SIGINT
#!/usr/bin/env bash
printf 'callback ran\n' >> "$CALLBACK_SENTINEL2X"
exit 0
EOF_CALLBACK_REAL_SIGINT
chmod +x "$CALLBACK2X"
printf 'REAL_SIGINT_EXECUTE_TEXT\n' > "$PROJECT2X/.ralph/prompts/execute.md"
printf 'REAL_SIGINT_HANDOFF_TEXT\n' > "$PROJECT2X/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2X/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2X/.ralph/plans/EXECUTION_PLAN.md"

REAL_SIGINT_TIMEOUT_FLAG="$TMP_ROOT/real-sigint-timeout.flag"
rm -f "$FORWARD_SENTINEL2X" "$HANDOFF_SENTINEL2X" "$CALLBACK_SENTINEL2X" "$AGENT_PID_FILE2X" \
  "$REAL_SIGINT_TIMEOUT_FLAG"
REAL_SIGINT_STDERR="$TMP_ROOT/real-sigint-stderr.txt"
set +e
# Job control is REQUIRED here, for two independent reasons:
#   1. A background child of a non-interactive shell inherits SIGINT as
#      *ignored*, and `trap ... INT` cannot override an inherited SIG_IGN. With
#      job control the child gets a default INT disposition, so Ralph's own trap
#      is installable and `kill -INT` below is actually deliverable.
#   2. It puts Ralph in its own process group, so this test's signal cannot
#      leak into the test runner's group.
# `exec` makes the subshell *become* start, so RALPH_PID is Ralph's own pid and
# `kill -INT` reaches Ralph's trap rather than an intermediate wrapper shell.
set -m
(
  cd "$PROJECT2X"
  exec env HOME="$HOME2X" PATH="$FAKE_BIN2X:$PATH" \
    FORWARD_SENTINEL="$FORWARD_SENTINEL2X" HANDOFF_SENTINEL="$HANDOFF_SENTINEL2X" \
    AGENT_PID_FILE="$AGENT_PID_FILE2X" \
    "$START_BIN" --codex --unattended --callback "$CALLBACK2X"
) >/dev/null 2>"$REAL_SIGINT_STDERR" &
RALPH_PID=$!
set +m
# Wait until the agent is actually running before delivering the signal.
for _ in $(seq 1 100); do
  if [[ -s "$AGENT_PID_FILE2X" ]]; then
    break
  fi
  sleep 0.1
done
sleep 0.3
kill -INT "$RALPH_PID" 2>/dev/null
# Hard bound: if the signal is ignored or the trap never completes, fail with a
# diagnosis instead of hanging the suite forever.
REAL_SIGINT_TIMED_OUT=0
(
  for _ in $(seq 1 200); do
    if ! kill -0 "$RALPH_PID" 2>/dev/null; then
      exit 0
    fi
    sleep 0.1
  done
  printf 'timeout\n' > "$REAL_SIGINT_TIMEOUT_FLAG"
  kill -KILL "$RALPH_PID" 2>/dev/null
) &
REAL_SIGINT_WATCHDOG=$!
wait "$RALPH_PID"
REAL_SIGINT_STATUS=$?
kill "$REAL_SIGINT_WATCHDOG" 2>/dev/null
wait "$REAL_SIGINT_WATCHDOG" 2>/dev/null
if [[ -e "$REAL_SIGINT_TIMEOUT_FLAG" ]]; then
  REAL_SIGINT_TIMED_OUT=1
fi
set -e
if [[ $REAL_SIGINT_TIMED_OUT -eq 1 ]]; then
  echo "Assertion failed: Ralph ignored a real SIGINT and had to be killed after 20s" >&2
  exit 1
fi
REAL_SIGINT_OUTPUT="$(cat "$REAL_SIGINT_STDERR")"
assert_eq "$REAL_SIGINT_STATUS" "130" "a real SIGINT exits Ralph with 130"
assert_exists "$FORWARD_SENTINEL2X" "a real SIGINT is forwarded to the agent process group"
assert_contains "$REAL_SIGINT_OUTPUT" "Ralph interrupted by Ralph SIGINT handling" "a real SIGINT names Ralph's own handler as the source"
assert_contains "$(cat "$PROJECT2X/.ralph/logs/EXECUTION_LOG.md")" "Ralph interrupted by Ralph SIGINT handling" "a real SIGINT is appended to the execution log"
if [[ -e "$HANDOFF_SENTINEL2X" ]]; then
  echo "Assertion failed: a real SIGINT must not run handoff" >&2
  exit 1
fi
if [[ -e "$CALLBACK_SENTINEL2X" ]]; then
  echo "Assertion failed: a real SIGINT must not run the callback" >&2
  exit 1
fi

# Case 3a-12: the interactive handoff windows isolate the current invocation.
#
# EXECUTION_LOG is append-only and survives across runs, so a `task interrupted`
# line left there by an earlier unattended run must not classify a later
# interactive handoff failure. ERROR_LOG likewise: the successful execute pass
# below writes the exact marker to stderr (a legitimate transcript), and the
# handoff window must start after it. Both interactive branches (Claude and
# Codex) are exercised; the expected outcome is an ordinary non-fatal handoff
# failure, never exit 130.
HOME2I="$TMP_ROOT/home-interactive-handoff-window"
PROJECT2I="$TMP_ROOT/project-interactive-handoff-window"
FAKE_BIN2I="$TMP_ROOT/fake-bin-interactive-handoff-window"
COUNT_FILE2I="$TMP_ROOT/interactive-handoff-window-count.txt"
MARKER_SENTINEL2I="$TMP_ROOT/interactive-handoff-window-marker.sentinel"
mkdir -p "$HOME2I" "$PROJECT2I/.ralph/prompts" "$PROJECT2I/.ralph/plans" \
  "$PROJECT2I/.ralph/logs" "$FAKE_BIN2I"
cat > "$FAKE_BIN2I/agent" <<'EOF_FAKE_AGENT_INTERACTIVE_WINDOW'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-agent 0.0.0"
  exit 0
fi
: "${COUNT_FILE:?}"
printf 'call\n' >> "$COUNT_FILE"
call_count="$(wc -l < "$COUNT_FILE" | tr -d '[:space:]')"

if [[ "$call_count" == "1" ]]; then
  # Successful execute pass whose transcript legitimately contains the exact
  # Claude compatibility marker on its own line. Interactive main passes
  # truncate ERROR_LOG, so this becomes the whole file. The sentinel records
  # that the marker really was emitted, because a later pass overwrites
  # ERROR_LOG before the assertions run.
  : "${MARKER_SENTINEL:?}"
  printf 'work done\ntask interrupted\n' >&2
  printf 'marker emitted to stderr\n' >> "$MARKER_SENTINEL"
  exit 0
fi

if [[ "$call_count" == "2" ]]; then
  # Handoff invocation. Default is an ordinary failure with no marker of its
  # own; HANDOFF_EXIT=130 turns it into a genuine interrupt.
  printf 'handoff hit an unrelated error\n' >&2
  exit "${HANDOFF_EXIT:-7}"
fi

# Call 3: fail the next interactive main pass so the loop ends deterministically.
printf 'next pass failure\n' >&2
exit 7
EOF_FAKE_AGENT_INTERACTIVE_WINDOW
chmod +x "$FAKE_BIN2I/agent"
cp "$FAKE_BIN2I/agent" "$FAKE_BIN2I/claude"
cp "$FAKE_BIN2I/agent" "$FAKE_BIN2I/codex"
printf 'INTERACTIVE_WINDOW_EXECUTE_TEXT\n' > "$PROJECT2I/.ralph/prompts/execute.md"
printf 'INTERACTIVE_WINDOW_HANDOFF_TEXT\n' > "$PROJECT2I/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2I/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2I/.ralph/plans/EXECUTION_PLAN.md"

INTERACTIVE_WINDOW_SEED_SIZE=0
seed_interactive_handoff_logs() {
  printf '' > "$COUNT_FILE2I"
  rm -f "$PROJECT2I/.ralph/logs/ERROR_LOG.md" "$MARKER_SENTINEL2I"
  # Stale execution log from an earlier unattended run, including a real
  # interrupt conclusion and the bare marker line on its own.
  {
    printf '\n---\n\nPass 1 (attempt 1):\n'
    printf 'task interrupted\n'
    printf '\n--- Ralph interrupted by verified Claude interrupt message. Exiting with status 130. ---\n'
  } > "$PROJECT2I/.ralph/logs/EXECUTION_LOG.md"
  INTERACTIVE_WINDOW_SEED_SIZE=$(wc -c < "$PROJECT2I/.ralph/logs/EXECUTION_LOG.md" | tr -d '[:space:]')
}

# Assert against the seeded prefix only. Ralph appends a failure summary that
# itself quotes ERROR_LOG (which contains the marker), so asserting on the whole
# file would pass even if the seed lost its marker line.
assert_interactive_window_seed_intact() {
  local seeded
  seeded="$(head -c "$INTERACTIVE_WINDOW_SEED_SIZE" "$PROJECT2I/.ralph/logs/EXECUTION_LOG.md")"
  assert_contains "$seeded" "task interrupted" "$1"
  assert_contains "$seeded" "Pass 1 (attempt 1)" "$1 (stale pass header)"
}

seed_interactive_handoff_logs
run_start "$PROJECT2I" "$HOME2I" "$FAKE_BIN2I" \
  env COUNT_FILE="$COUNT_FILE2I" MARKER_SENTINEL="$MARKER_SENTINEL2I" "$START_BIN" --claude
INTERACTIVE_WINDOW_OUTPUT="$RUN_STDOUT$RUN_STDERR"
assert_eq "$RUN_STATUS" "1" "stale execution log does not turn an interactive Claude handoff failure into an interrupt"
assert_not_contains "$INTERACTIVE_WINDOW_OUTPUT" "Exiting with status 130" "interactive Claude handoff ignores stale interrupt text"
assert_contains "$INTERACTIVE_WINDOW_OUTPUT" "Warning: Handoff failed with status 7; continuing Ralph loop." "interactive Claude handoff failure stays non-fatal"
assert_eq "$(wc -l < "$COUNT_FILE2I" | tr -d '[:space:]')" "3" "interactive Claude handoff failure continues to the next pass"
# Guard the fixture itself: the marker and the stale log must really have been
# present, or the assertions above would pass for the wrong reason.
assert_exists "$MARKER_SENTINEL2I" "the execute pass really did emit the exact marker on stderr"
assert_interactive_window_seed_intact "the stale marker line really was in EXECUTION_LOG during the Claude run"

seed_interactive_handoff_logs
run_start "$PROJECT2I" "$HOME2I" "$FAKE_BIN2I" \
  env COUNT_FILE="$COUNT_FILE2I" MARKER_SENTINEL="$MARKER_SENTINEL2I" "$START_BIN" --codex
INTERACTIVE_WINDOW_OUTPUT="$RUN_STDOUT$RUN_STDERR"
assert_eq "$RUN_STATUS" "1" "stale execution log does not turn an interactive Codex handoff failure into an interrupt"
assert_not_contains "$INTERACTIVE_WINDOW_OUTPUT" "Exiting with status 130" "interactive Codex handoff ignores stale interrupt text"
assert_contains "$INTERACTIVE_WINDOW_OUTPUT" "Warning: Handoff failed with status 7; continuing Ralph loop." "interactive Codex handoff failure stays non-fatal"
assert_eq "$(wc -l < "$COUNT_FILE2I" | tr -d '[:space:]')" "3" "interactive Codex handoff failure continues to the next pass"
assert_exists "$MARKER_SENTINEL2I" "the Codex execute pass really did emit the exact marker on stderr"
assert_interactive_window_seed_intact "the stale marker line was present for the Codex run too"

# Positive control: narrowing the windows must not disable genuine interrupt
# classification at the interactive handoff boundary. A real status 130 there
# still exits 130 before the next pass.
seed_interactive_handoff_logs
run_start "$PROJECT2I" "$HOME2I" "$FAKE_BIN2I" \
  env COUNT_FILE="$COUNT_FILE2I" MARKER_SENTINEL="$MARKER_SENTINEL2I" HANDOFF_EXIT=130 \
  "$START_BIN" --claude
INTERACTIVE_WINDOW_OUTPUT="$RUN_STDOUT$RUN_STDERR"
assert_eq "$RUN_STATUS" "130" "a genuine status 130 at the interactive handoff still exits 130"
assert_contains "$INTERACTIVE_WINDOW_OUTPUT" "Ralph interrupted by handoff child process exit status 130 (SIGINT). Exiting with status 130." "interactive handoff interrupt names its source"
assert_eq "$(wc -l < "$COUNT_FILE2I" | tr -d '[:space:]')" "2" "interactive handoff interrupt stops before the next pass"

# Case 3a-13: a real SIGINT delivered while the UNATTENDED HANDOFF agent runs is
# forwarded to that agent and exits Ralph promptly with the authoritative source.
#
# Case 3a-11 proves this for a main pass only. The handoff boundary was a
# separate branch: it invoked the agent directly instead of through
# run_noninteractive_cmd, and bash defers a trap handler until the running
# foreground child returns. So the signal was never forwarded, the agent ran to
# completion, and Ralph's exit waited out its full remaining runtime while
# printing the generic Ctrl+C message instead of naming the source (ralph-5w6).
#
# The agent below would run for 10s. The assertions are therefore about *promptness*
# as much as exit status: a deferred trap still exits 130 eventually, so a status
# assertion alone cannot distinguish the fixed runtime from the broken one.
HOME2S="$TMP_ROOT/home-handoff-sigint"
PROJECT2S="$TMP_ROOT/project-handoff-sigint"
FAKE_BIN2S="$TMP_ROOT/fake-bin-handoff-sigint"
CALLBACK2S="$TMP_ROOT/handoff-sigint-callback.sh"
mkdir -p "$HOME2S" "$PROJECT2S/.ralph/prompts" "$PROJECT2S/.ralph/plans" "$FAKE_BIN2S"
cat > "$FAKE_BIN2S/agent" <<'EOF_FAKE_AGENT_HANDOFF_SIGINT'
#!/usr/bin/env bash
set -uo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-agent 0.0.0"
  exit 0
fi
: "${AGENT_PID_FILE:?}"
: "${FORWARD_SENTINEL:?}"
: "${TICK_FILE:?}"
# The handoff invocation is a Codex `exec resume` or a Claude `--continue`.
handoff_call=0
for arg in "$@"; do
  case "$arg" in
    resume|--continue) handoff_call=1 ;;
  esac
done

if [[ $handoff_call -eq 0 ]]; then
  # Main pass: succeed at once so the run reaches handoff immediately.
  printf 'session id: handoff-sigint-session\ntask_complete\n' >&2
  exit 0
fi

# Handoff: record the forwarded signal, then exit the way an interrupted agent
# does. Ralph must launch this under job control, or SIGINT arrives inherited as
# ignored and this trap cannot be installed at all.
trap 'printf "handoff sigint forwarded\n" >> "$FORWARD_SENTINEL"; exit 130' INT
printf '%s\n' "$$" > "$AGENT_PID_FILE"
# 10s of visible work. Each tick is observable, so the tick count measures how
# much of the handoff kept running after the signal. `sleep &` + `wait` keeps the
# shell responsive to the trap between ticks.
for _ in $(seq 1 100); do
  printf 'tick\n' >> "$TICK_FILE"
  sleep 0.1 &
  wait $! 2>/dev/null
done
exit 0
EOF_FAKE_AGENT_HANDOFF_SIGINT
chmod +x "$FAKE_BIN2S/agent"
cp "$FAKE_BIN2S/agent" "$FAKE_BIN2S/codex"
cp "$FAKE_BIN2S/agent" "$FAKE_BIN2S/claude"
CALLBACK_SENTINEL2S="$TMP_ROOT/handoff-sigint-callback.sentinel"
cat > "$CALLBACK2S" <<EOF_CALLBACK_HANDOFF_SIGINT
#!/usr/bin/env bash
printf 'callback ran\n' >> "$CALLBACK_SENTINEL2S"
exit 0
EOF_CALLBACK_HANDOFF_SIGINT
chmod +x "$CALLBACK2S"
printf 'HANDOFF_SIGINT_EXECUTE_TEXT\n' > "$PROJECT2S/.ralph/prompts/execute.md"
printf 'HANDOFF_SIGINT_HANDOFF_TEXT\n' > "$PROJECT2S/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT2S/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT2S/.ralph/plans/EXECUTION_PLAN.md"

# Deliver a real SIGINT to Ralph's own pid while the handoff agent is running,
# and assert on how much of the handoff survived it.
assert_handoff_sigint_forwarded() {
  local backend_flag="$1"
  local label="$2"
  local forward_sentinel="$TMP_ROOT/handoff-sigint-forward.sentinel"
  local agent_pid_file="$TMP_ROOT/handoff-sigint-agent.pid"
  local tick_file="$TMP_ROOT/handoff-sigint-ticks.txt"
  local timeout_flag="$TMP_ROOT/handoff-sigint-timeout.flag"
  local stderr_file="$TMP_ROOT/handoff-sigint-stderr.txt"

  rm -f "$forward_sentinel" "$agent_pid_file" "$tick_file" "$timeout_flag" \
    "$CALLBACK_SENTINEL2S" "$PROJECT2S/.ralph/logs/EXECUTION_LOG.md" \
    "$PROJECT2S/.ralph/logs/ERROR_LOG.md"

  set +e
  # Job control for the same two reasons as case 3a-11: a background child of a
  # non-interactive shell inherits SIGINT as ignored (so Ralph's trap would be
  # uninstallable), and it keeps this test's signal out of the runner's group.
  set -m
  (
    cd "$PROJECT2S"
    exec env HOME="$HOME2S" PATH="$FAKE_BIN2S:$PATH" \
      AGENT_PID_FILE="$agent_pid_file" FORWARD_SENTINEL="$forward_sentinel" \
      TICK_FILE="$tick_file" \
      "$START_BIN" "$backend_flag" --unattended --callback "$CALLBACK2S"
  ) >/dev/null 2>"$stderr_file" &
  local ralph_pid=$!
  set +m

  # Wait until the handoff agent is genuinely running before signalling.
  local waited
  for waited in $(seq 1 200); do
    if [[ -s "$agent_pid_file" ]]; then
      break
    fi
    sleep 0.1
  done
  local agent_pid
  agent_pid="$(cat "$agent_pid_file" 2>/dev/null)"
  sleep 0.3
  local ticks_at_signal
  ticks_at_signal="$(wc -l < "$tick_file" 2>/dev/null | tr -d '[:space:]')"
  kill -INT "$ralph_pid" 2>/dev/null

  # Hard bound so a swallowed signal fails with a diagnosis instead of hanging.
  (
    for waited in $(seq 1 200); do
      if ! kill -0 "$ralph_pid" 2>/dev/null; then
        exit 0
      fi
      sleep 0.1
    done
    printf 'timeout\n' > "$timeout_flag"
    kill -KILL "$ralph_pid" 2>/dev/null
  ) &
  local watchdog=$!
  wait "$ralph_pid"
  local status=$?
  kill "$watchdog" 2>/dev/null
  wait "$watchdog" 2>/dev/null
  set -e

  if [[ -e "$timeout_flag" ]]; then
    echo "Assertion failed: $label -- Ralph ignored a real SIGINT during handoff and had to be killed after 20s" >&2
    exit 1
  fi
  # Reap the agent if it somehow outlived Ralph. It has usually already exited,
  # so this must not be allowed to trip `set -e`.
  if [[ -n "$agent_pid" ]]; then
    kill -KILL "$agent_pid" 2>/dev/null || true
  fi

  local output
  output="$(cat "$stderr_file")"
  assert_eq "$status" "130" "$label: a real SIGINT during handoff exits Ralph with 130"
  assert_exists "$forward_sentinel" "$label: a real SIGINT during handoff is forwarded to the handoff agent"
  assert_contains "$output" "Ralph interrupted by Ralph SIGINT handling" "$label: a handoff SIGINT names Ralph's own handler as the source"
  assert_contains "$(cat "$PROJECT2S/.ralph/logs/EXECUTION_LOG.md")" "Ralph interrupted by Ralph SIGINT handling" "$label: a handoff SIGINT is appended to the execution log"
  if [[ -e "$CALLBACK_SENTINEL2S" ]]; then
    echo "Assertion failed: $label -- a handoff SIGINT must not run the callback" >&2
    exit 1
  fi
  # Promptness is the load-bearing assertion. The agent would tick 100 times over
  # 10s; a deferred trap lets it finish all of them and only then exits 130. The
  # bound is generous (the fixed runtime stops within a handful of ticks) but far
  # below the ~100 an unforwarded signal produces.
  local ticks_at_exit
  ticks_at_exit="$(wc -l < "$tick_file" 2>/dev/null | tr -d '[:space:]')"
  : "${ticks_at_signal:=0}"
  : "${ticks_at_exit:=0}"
  if [[ "$ticks_at_exit" -ge 40 ]]; then
    echo "Assertion failed: $label -- the handoff agent kept working after the interrupt" >&2
    echo "  ticks when signalled: $ticks_at_signal" >&2
    echo "  ticks when Ralph exited: $ticks_at_exit (of 100; expected the agent to stop promptly)" >&2
    exit 1
  fi
  # Guard the fixture: the agent must really have been mid-run when signalled, or
  # "it stopped promptly" would be true for the wrong reason.
  if [[ "$ticks_at_signal" -lt 1 ]]; then
    echo "Assertion failed: $label -- the handoff agent was not yet running when the signal was sent" >&2
    exit 1
  fi
}

assert_handoff_sigint_forwarded --codex "unattended Codex handoff"
assert_handoff_sigint_forwarded --claude "unattended Claude handoff"

# Case 3b: --unattended outside execute phase stays interactive and suppresses the unattended banner.
HOME2B="$TMP_ROOT/home-unattended-plan"
PROJECT2B="$TMP_ROOT/project-unattended-plan"
FAKE_BIN2B="$TMP_ROOT/fake-bin-unattended-plan"
ARGS_LOG2B="$TMP_ROOT/unattended-plan-args.log"
mkdir -p "$HOME2B" "$PROJECT2B/.ralph/prompts" "$PROJECT2B/.ralph/plans" "$FAKE_BIN2B"
cat > "$FAKE_BIN2B/claude" <<'EOF_FAKE_CLAUDE_UNATTENDED_PLAN'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
exit 7
EOF_FAKE_CLAUDE_UNATTENDED_PLAN
chmod +x "$FAKE_BIN2B/claude"
cat > "$PROJECT2B/.ralph/prompts/plan.md" <<'EOF_PLAN_WITH_FRONTMATTER'
---
name: plan
description: test frontmatter
---
plan prompt
EOF_PLAN_WITH_FRONTMATTER
printf 'spec\n' > "$PROJECT2B/.ralph/plans/SPECIFICATION.md"

run_start "$PROJECT2B" "$HOME2B" "$FAKE_BIN2B" env ARGS_LOG="$ARGS_LOG2B" "$START_BIN" --unattended
assert_eq "$RUN_STATUS" "1" "unattended plan failure exit status"
assert_not_contains "$RUN_STDOUT$RUN_STDERR" "Entering unattended execution loop" "unattended banner is execute-only"
UNATTENDED_PLAN_ARGS="$(cat "$ARGS_LOG2B")"
assert_contains "$UNATTENDED_PLAN_ARGS" "[--dangerously-skip-permissions]" "unattended plan still enables yolo permission flag"
assert_not_contains "$UNATTENDED_PLAN_ARGS" "[-p]" "unattended plan stays interactive"
assert_contains "$UNATTENDED_PLAN_ARGS" "[plan prompt]" "unattended plan uses plan prompt"
assert_not_contains "$UNATTENDED_PLAN_ARGS" "[name: plan]" "unattended plan strips frontmatter"

# Case 3c: plain prompts without frontmatter still pass through unchanged.
HOME2C="$TMP_ROOT/home-plan-plain"
PROJECT2C="$TMP_ROOT/project-plan-plain"
FAKE_BIN2C="$TMP_ROOT/fake-bin-plan-plain"
ARGS_LOG2C="$TMP_ROOT/plain-plan-args.log"
mkdir -p "$HOME2C" "$PROJECT2C/.ralph/prompts" "$PROJECT2C/.ralph/plans" "$FAKE_BIN2C"
cat > "$FAKE_BIN2C/claude" <<'EOF_FAKE_CLAUDE_PLAN_PLAIN'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
exit 7
EOF_FAKE_CLAUDE_PLAN_PLAIN
chmod +x "$FAKE_BIN2C/claude"
printf 'plain plan prompt\n' > "$PROJECT2C/.ralph/prompts/plan.md"
printf 'spec\n' > "$PROJECT2C/.ralph/plans/SPECIFICATION.md"

run_start "$PROJECT2C" "$HOME2C" "$FAKE_BIN2C" env ARGS_LOG="$ARGS_LOG2C" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "plain plan prompt exit status"
PLAIN_PLAN_ARGS="$(cat "$ARGS_LOG2C")"
assert_contains "$PLAIN_PLAN_ARGS" "[plain plan prompt]" "plain prompt remains unchanged"

# Case 4: --freestyle --unattended normalizes to interactive yolo mode.
HOME3="$TMP_ROOT/home-freestyle"
PROJECT3="$TMP_ROOT/project-freestyle"
FAKE_BIN3="$TMP_ROOT/fake-bin-freestyle"
ARGS_LOG3="$TMP_ROOT/freestyle-args.log"
mkdir -p "$HOME3" "$PROJECT3/.ralph/prompts" "$FAKE_BIN3"
cat > "$FAKE_BIN3/claude" <<'EOF_FAKE_CLAUDE_FREESTYLE'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
exit 7
EOF_FAKE_CLAUDE_FREESTYLE
chmod +x "$FAKE_BIN3/claude"
printf 'PREPARE_PROMPT_TEXT\n' > "$PROJECT3/.ralph/prompts/prepare.md"

run_start "$PROJECT3" "$HOME3" "$FAKE_BIN3" env ARGS_LOG="$ARGS_LOG3" "$START_BIN" --freestyle --unattended
assert_eq "$RUN_STATUS" "1" "freestyle normalization exit status"
assert_not_contains "$RUN_STDOUT$RUN_STDERR" "Entering unattended execution loop" "freestyle disables unattended loop messaging"
FREESTYLE_ARGS="$(cat "$ARGS_LOG3")"
assert_contains "$FREESTYLE_ARGS" "[--dangerously-skip-permissions]" "freestyle enables yolo permission flag"
assert_not_contains "$FREESTYLE_ARGS" "[-p]" "freestyle stays interactive (no -p)"
assert_contains "$FREESTYLE_ARGS" "[PREPARE_PROMPT_TEXT]" "freestyle uses prepare prompt"

# Case 4b: freestyle mode does not run automatic handoff between passes.
HOME3B="$TMP_ROOT/home-freestyle-no-handoff"
PROJECT3B="$TMP_ROOT/project-freestyle-no-handoff"
FAKE_BIN3B="$TMP_ROOT/fake-bin-freestyle-no-handoff"
ARGS_LOG3B="$TMP_ROOT/freestyle-no-handoff-args.log"
COUNT_FILE3B="$TMP_ROOT/freestyle-no-handoff-count.txt"
mkdir -p "$HOME3B" "$PROJECT3B/.ralph/prompts" "$FAKE_BIN3B"
cat > "$FAKE_BIN3B/claude" <<'EOF_FAKE_CLAUDE_FREESTYLE_NO_HANDOFF'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "freestyle no-handoff stop" >&2
exit 7
EOF_FAKE_CLAUDE_FREESTYLE_NO_HANDOFF
chmod +x "$FAKE_BIN3B/claude"
printf 'PREPARE_NO_HANDOFF_TEXT\n' > "$PROJECT3B/.ralph/prompts/prepare.md"
printf 'HANDOFF_SHOULD_NOT_RUN_TEXT\n' > "$PROJECT3B/.ralph/prompts/handoff.md"

rm -f "$ARGS_LOG3B" "$COUNT_FILE3B"
run_start "$PROJECT3B" "$HOME3B" "$FAKE_BIN3B" env ARGS_LOG="$ARGS_LOG3B" COUNT_FILE="$COUNT_FILE3B" "$START_BIN" --freestyle
assert_eq "$RUN_STATUS" "1" "freestyle no-handoff two-pass exit status"
assert_eq "$(wc -l < "$ARGS_LOG3B" | tr -d '[:space:]')" "2" "freestyle no-handoff produced two main-loop calls"
FREESTYLE_NO_HANDOFF_FIRST="$(sed -n '1p' "$ARGS_LOG3B")"
FREESTYLE_NO_HANDOFF_SECOND="$(sed -n '2p' "$ARGS_LOG3B")"
assert_contains "$FREESTYLE_NO_HANDOFF_FIRST" "[PREPARE_NO_HANDOFF_TEXT]" "freestyle no-handoff first pass uses prepare prompt"
assert_contains "$FREESTYLE_NO_HANDOFF_SECOND" "[PREPARE_NO_HANDOFF_TEXT]" "freestyle no-handoff second pass uses prepare prompt"
assert_not_contains "$FREESTYLE_NO_HANDOFF_FIRST" "[HANDOFF_SHOULD_NOT_RUN_TEXT]" "freestyle no-handoff first pass does not use handoff prompt"
assert_not_contains "$FREESTYLE_NO_HANDOFF_SECOND" "[HANDOFF_SHOULD_NOT_RUN_TEXT]" "freestyle no-handoff second pass does not use handoff prompt"
assert_not_contains "$FREESTYLE_NO_HANDOFF_SECOND" "[--continue]" "freestyle no-handoff second pass is not handoff resume call"

# Case 5: resume flags apply only on first pass for --resume and --resume <id>.
HOME4="$TMP_ROOT/home-resume"
PROJECT4="$TMP_ROOT/project-resume"
FAKE_BIN4="$TMP_ROOT/fake-bin-resume"
ARGS_LOG4="$TMP_ROOT/resume-args.log"
COUNT_FILE4="$TMP_ROOT/resume-count.txt"
mkdir -p "$HOME4" "$PROJECT4/.ralph/prompts" "$FAKE_BIN4"
cat > "$FAKE_BIN4/claude" <<'EOF_FAKE_CLAUDE_RESUME'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "resume test stop" >&2
exit 7
EOF_FAKE_CLAUDE_RESUME
chmod +x "$FAKE_BIN4/claude"
printf 'PREPARE_RESUME_PROMPT_TEXT\n' > "$PROJECT4/.ralph/prompts/prepare.md"

rm -f "$ARGS_LOG4" "$COUNT_FILE4"
run_start "$PROJECT4" "$HOME4" "$FAKE_BIN4" env ARGS_LOG="$ARGS_LOG4" COUNT_FILE="$COUNT_FILE4" "$START_BIN" --resume
assert_eq "$RUN_STATUS" "1" "--resume two-pass exit status"
assert_eq "$(wc -l < "$ARGS_LOG4" | tr -d '[:space:]')" "2" "--resume produced two calls"
RESUME_FIRST="$(sed -n '1p' "$ARGS_LOG4")"
RESUME_SECOND="$(sed -n '2p' "$ARGS_LOG4")"
assert_contains "$RESUME_FIRST" "[--continue]" "--resume uses --continue on first pass"
assert_not_contains "$RESUME_FIRST" "[PREPARE_RESUME_PROMPT_TEXT]" "--resume first pass does not send phase prompt in interactive mode"
assert_not_contains "$RESUME_SECOND" "[--continue]" "--resume cleared after first pass"
assert_contains "$RESUME_SECOND" "[PREPARE_RESUME_PROMPT_TEXT]" "--resume second pass uses phase prompt after resume clears"

rm -f "$ARGS_LOG4" "$COUNT_FILE4"
run_start "$PROJECT4" "$HOME4" "$FAKE_BIN4" env ARGS_LOG="$ARGS_LOG4" COUNT_FILE="$COUNT_FILE4" "$START_BIN" --resume session-123
assert_eq "$RUN_STATUS" "1" "--resume <id> two-pass exit status"
assert_eq "$(wc -l < "$ARGS_LOG4" | tr -d '[:space:]')" "2" "--resume <id> produced two calls"
RESUME_ID_FIRST="$(sed -n '1p' "$ARGS_LOG4")"
RESUME_ID_SECOND="$(sed -n '2p' "$ARGS_LOG4")"
assert_contains "$RESUME_ID_FIRST" "[--resume][session-123]" "--resume <id> uses provided id on first pass"
assert_not_contains "$RESUME_ID_FIRST" "[PREPARE_RESUME_PROMPT_TEXT]" "--resume <id> first pass does not send phase prompt in interactive mode"
assert_not_contains "$RESUME_ID_SECOND" "[--resume]" "--resume <id> cleared after first pass"
assert_not_contains "$RESUME_ID_SECOND" "[session-123]" "--resume <id> value not reused after first pass"
assert_contains "$RESUME_ID_SECOND" "[PREPARE_RESUME_PROMPT_TEXT]" "--resume <id> second pass uses phase prompt after resume clears"

# Case 4b: unattended Claude resume sends only "continue" on first pass.
HOME4B="$TMP_ROOT/home-resume-unattended-claude"
PROJECT4B="$TMP_ROOT/project-resume-unattended-claude"
FAKE_BIN4B="$TMP_ROOT/fake-bin-resume-unattended-claude"
ARGS_LOG4B="$TMP_ROOT/resume-unattended-claude-args.log"
COUNT_FILE4B="$TMP_ROOT/resume-unattended-claude-count.txt"
mkdir -p "$HOME4B" "$PROJECT4B/.ralph/prompts" "$PROJECT4B/.ralph/plans" "$FAKE_BIN4B"
cat > "$FAKE_BIN4B/claude" <<'EOF_FAKE_CLAUDE_RESUME_UNATTENDED'
#!/usr/bin/env bash
set -euo pipefail
# Skip --version calls (used by capture_diagnostic)
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-claude 0.0.0"
  exit 0
fi
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "resume unattended claude stop" >&2
exit 7
EOF_FAKE_CLAUDE_RESUME_UNATTENDED
chmod +x "$FAKE_BIN4B/claude"
cat > "$FAKE_BIN4B/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN4B/sleep"
printf 'EXECUTE_PROMPT_TEXT\n' > "$PROJECT4B/.ralph/prompts/execute.md"
printf 'spec\n' > "$PROJECT4B/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT4B/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$ARGS_LOG4B" "$COUNT_FILE4B"
run_start "$PROJECT4B" "$HOME4B" "$FAKE_BIN4B" env ARGS_LOG="$ARGS_LOG4B" COUNT_FILE="$COUNT_FILE4B" "$START_BIN" --resume --unattended
assert_eq "$RUN_STATUS" "1" "--resume --unattended Claude two-pass exit status"
# Call sequence: 1=resume(pass1, succeeds), 2-5=pass2 retries (4 attempts, all fail)
assert_eq "$(wc -l < "$ARGS_LOG4B" | tr -d '[:space:]')" "5" "--resume --unattended Claude produced five calls"
RESUME_UNATTENDED_CLAUDE_FIRST="$(sed -n '1p' "$ARGS_LOG4B")"
RESUME_UNATTENDED_CLAUDE_PASS2="$(sed -n '2p' "$ARGS_LOG4B")"
assert_contains "$RESUME_UNATTENDED_CLAUDE_FIRST" "[--continue][-p][continue]" "Claude unattended resume first pass uses only continue prompt"
assert_not_contains "$RESUME_UNATTENDED_CLAUDE_FIRST" "[EXECUTE_PROMPT_TEXT]" "Claude unattended resume first pass does not send phase prompt"
assert_not_contains "$RESUME_UNATTENDED_CLAUDE_PASS2" "[--continue]" "Claude unattended resume cleared after first pass"
assert_contains "$RESUME_UNATTENDED_CLAUDE_PASS2" "[-p][EXECUTE_PROMPT_TEXT]" "Claude unattended second pass uses phase prompt"

# Case 4c: interactive Codex resume does not send prompt on first pass.
HOME4C="$TMP_ROOT/home-resume-codex"
PROJECT4C="$TMP_ROOT/project-resume-codex"
FAKE_BIN4C="$TMP_ROOT/fake-bin-resume-codex"
ARGS_LOG4C="$TMP_ROOT/resume-codex-args.log"
COUNT_FILE4C="$TMP_ROOT/resume-codex-count.txt"
mkdir -p "$HOME4C" "$PROJECT4C/.ralph/prompts" "$FAKE_BIN4C"
cat > "$FAKE_BIN4C/codex" <<'EOF_FAKE_CODEX_RESUME'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "resume codex stop" >&2
exit 7
EOF_FAKE_CODEX_RESUME
chmod +x "$FAKE_BIN4C/codex"
printf 'CODEX_PREPARE_PROMPT_TEXT\n' > "$PROJECT4C/.ralph/prompts/prepare.md"

rm -f "$ARGS_LOG4C" "$COUNT_FILE4C"
run_start "$PROJECT4C" "$HOME4C" "$FAKE_BIN4C" env ARGS_LOG="$ARGS_LOG4C" COUNT_FILE="$COUNT_FILE4C" "$START_BIN" --codex --resume
assert_eq "$RUN_STATUS" "1" "--codex --resume interactive two-pass exit status"
assert_eq "$(wc -l < "$ARGS_LOG4C" | tr -d '[:space:]')" "2" "--codex --resume interactive produced two calls"
RESUME_CODEX_FIRST="$(sed -n '1p' "$ARGS_LOG4C")"
RESUME_CODEX_SECOND="$(sed -n '2p' "$ARGS_LOG4C")"
assert_contains "$RESUME_CODEX_FIRST" "[resume][--last]" "Codex interactive resume first pass uses resume --last"
assert_not_contains "$RESUME_CODEX_FIRST" "[CODEX_PREPARE_PROMPT_TEXT]" "Codex interactive resume first pass does not send phase prompt"
assert_not_contains "$RESUME_CODEX_FIRST" "[continue]" "Codex interactive resume does not send continue token"
assert_not_contains "$RESUME_CODEX_SECOND" "[resume]" "Codex interactive resume cleared after first pass"
assert_contains "$RESUME_CODEX_SECOND" "[CODEX_PREPARE_PROMPT_TEXT]" "Codex interactive second pass uses phase prompt"

# Case 4d: unattended Codex resume sends only "continue" on first pass.
HOME4D="$TMP_ROOT/home-resume-unattended-codex"
PROJECT4D="$TMP_ROOT/project-resume-unattended-codex"
FAKE_BIN4D="$TMP_ROOT/fake-bin-resume-unattended-codex"
ARGS_LOG4D="$TMP_ROOT/resume-unattended-codex-args.log"
COUNT_FILE4D="$TMP_ROOT/resume-unattended-codex-count.txt"
mkdir -p "$HOME4D" "$PROJECT4D/.ralph/prompts" "$PROJECT4D/.ralph/plans" "$FAKE_BIN4D"
cat > "$FAKE_BIN4D/codex" <<'EOF_FAKE_CODEX_RESUME_UNATTENDED'
#!/usr/bin/env bash
set -euo pipefail
# Skip --version calls (used by capture_diagnostic)
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-codex 0.0.0"
  exit 0
fi
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "resume unattended codex stop" >&2
exit 7
EOF_FAKE_CODEX_RESUME_UNATTENDED
chmod +x "$FAKE_BIN4D/codex"
cat > "$FAKE_BIN4D/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN4D/sleep"
printf 'CODEX_EXECUTE_PROMPT_TEXT\n' > "$PROJECT4D/.ralph/prompts/execute.md"
printf 'spec\n' > "$PROJECT4D/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT4D/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$ARGS_LOG4D" "$COUNT_FILE4D"
run_start "$PROJECT4D" "$HOME4D" "$FAKE_BIN4D" env ARGS_LOG="$ARGS_LOG4D" COUNT_FILE="$COUNT_FILE4D" "$START_BIN" --codex --resume --unattended
assert_eq "$RUN_STATUS" "1" "--codex --resume --unattended two-pass exit status"
# Call sequence: 1=resume(pass1, succeeds), 2-5=pass2 retries (4 attempts, all fail)
assert_eq "$(wc -l < "$ARGS_LOG4D" | tr -d '[:space:]')" "5" "--codex --resume --unattended produced five calls"
RESUME_UNATTENDED_CODEX_FIRST="$(sed -n '1p' "$ARGS_LOG4D")"
RESUME_UNATTENDED_CODEX_PASS2="$(sed -n '2p' "$ARGS_LOG4D")"
assert_contains "$RESUME_UNATTENDED_CODEX_FIRST" "[exec][resume][--last][continue]" "Codex unattended resume first pass uses only continue token"
assert_not_contains "$RESUME_UNATTENDED_CODEX_FIRST" "[CODEX_EXECUTE_PROMPT_TEXT]" "Codex unattended resume first pass does not send phase prompt"
assert_not_contains "$RESUME_UNATTENDED_CODEX_PASS2" "[resume]" "Codex unattended resume cleared after first pass"
assert_contains "$RESUME_UNATTENDED_CODEX_PASS2" "[exec][CODEX_EXECUTE_PROMPT_TEXT]" "Codex unattended second pass uses phase prompt"

# Case 6: tool selection honors USECODEX compatibility alias and explicit --claude override.
HOME5="$TMP_ROOT/home-tool-selection"
PROJECT5="$TMP_ROOT/project-tool-selection"
FAKE_BIN5="$TMP_ROOT/fake-bin-tool-selection"
TOOL_LOG5="$TMP_ROOT/tool-selection.log"
mkdir -p "$HOME5/.ralph" "$PROJECT5/.ralph/prompts" "$PROJECT5/.ralph" "$FAKE_BIN5"
cat > "$FAKE_BIN5/claude" <<'EOF_FAKE_CLAUDE_TOOL_SELECTION'
#!/usr/bin/env bash
set -euo pipefail
: "${TOOL_LOG:?}"
printf 'claude\n' >> "$TOOL_LOG"
exit 7
EOF_FAKE_CLAUDE_TOOL_SELECTION
cat > "$FAKE_BIN5/codex" <<'EOF_FAKE_CODEX_TOOL_SELECTION'
#!/usr/bin/env bash
set -euo pipefail
: "${TOOL_LOG:?}"
printf 'codex\n' >> "$TOOL_LOG"
exit 7
EOF_FAKE_CODEX_TOOL_SELECTION
chmod +x "$FAKE_BIN5/claude" "$FAKE_BIN5/codex"
printf 'PREPARE_TOOL_SELECTION_TEXT\n' > "$PROJECT5/.ralph/prompts/prepare.md"

cat > "$HOME5/.ralph/.env" <<'EOF_HOME_TOOL_SELECTION'
USECODEX=1
EOF_HOME_TOOL_SELECTION
cat > "$PROJECT5/.ralph/.env" <<'EOF_PROJECT_TOOL_SELECTION'
USECODEX=0
EOF_PROJECT_TOOL_SELECTION

rm -f "$TOOL_LOG5"
run_start "$PROJECT5" "$HOME5" "$FAKE_BIN5" env TOOL_LOG="$TOOL_LOG5" "$START_BIN"
assert_eq "$RUN_STATUS" "1" "project USECODEX override exit status"
assert_eq "$(cat "$TOOL_LOG5")" "claude" "project USECODEX override selects Claude"

cat > "$PROJECT5/.ralph/.env" <<'EOF_PROJECT_TOOL_SELECTION_CANONICAL'
USE_CODEX=1
EOF_PROJECT_TOOL_SELECTION_CANONICAL

rm -f "$TOOL_LOG5"
run_start "$PROJECT5" "$HOME5" "$FAKE_BIN5" env TOOL_LOG="$TOOL_LOG5" "$START_BIN" --claude
assert_eq "$RUN_STATUS" "1" "--claude override exit status"
assert_eq "$(cat "$TOOL_LOG5")" "claude" "--claude forces Claude over config"

# Case 6b: Claude teammate mode is validated and passed through interactive, unattended, and handoff calls.
HOME5A="$TMP_ROOT/home-teammate-mode"
PROJECT5A="$TMP_ROOT/project-teammate-mode"
FAKE_BIN5A="$TMP_ROOT/fake-bin-teammate-mode"
ARGS_LOG5A="$TMP_ROOT/teammate-mode-args.log"
COUNT_FILE5A="$TMP_ROOT/teammate-mode-count.txt"
mkdir -p "$HOME5A" "$PROJECT5A/.ralph/prompts" "$PROJECT5A/.ralph/plans" "$FAKE_BIN5A"
cat > "$FAKE_BIN5A/claude" <<'EOF_FAKE_CLAUDE_TEAMMATE_MODE'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "fake-claude 0.0.0"
  exit 0
fi
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "1" ]]; then
  exit 0
fi
echo "teammate mode stop" >&2
exit 7
EOF_FAKE_CLAUDE_TEAMMATE_MODE
chmod +x "$FAKE_BIN5A/claude"
cat > "$FAKE_BIN5A/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN5A/sleep"
cat > "$PROJECT5A/.ralph/prompts/execute.md" <<'EOF_EXECUTE_WITH_FRONTMATTER'
---
name: execute
description: test frontmatter
---
execute prompt
EOF_EXECUTE_WITH_FRONTMATTER
cat > "$PROJECT5A/.ralph/prompts/handoff.md" <<'EOF_HANDOFF_WITH_FRONTMATTER'
---
name: handoff
description: test frontmatter
---
handoff prompt
EOF_HANDOFF_WITH_FRONTMATTER
printf 'spec\n' > "$PROJECT5A/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT5A/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$ARGS_LOG5A" "$COUNT_FILE5A"
run_start "$PROJECT5A" "$HOME5A" "$FAKE_BIN5A" env ARGS_LOG="$ARGS_LOG5A" COUNT_FILE="$COUNT_FILE5A" "$START_BIN" --teammate-mode tmux
assert_eq "$RUN_STATUS" "1" "--teammate-mode interactive two-pass exit status"
assert_eq "$(wc -l < "$ARGS_LOG5A" | tr -d '[:space:]')" "3" "--teammate-mode interactive execute plus handoff plus execute"
TEAMMATE_EXEC_FIRST="$(sed -n '1p' "$ARGS_LOG5A")"
TEAMMATE_HANDOFF="$(sed -n '2p' "$ARGS_LOG5A")"
TEAMMATE_EXEC_SECOND="$(sed -n '3p' "$ARGS_LOG5A")"
assert_contains "$TEAMMATE_EXEC_FIRST" "[--teammate-mode][tmux]" "interactive execute passes teammate mode"
assert_contains "$TEAMMATE_HANDOFF" "[--teammate-mode][tmux]" "interactive handoff passes teammate mode"
assert_contains "$TEAMMATE_HANDOFF" "[--continue][handoff prompt]" "interactive handoff still resumes Claude"
assert_not_contains "$TEAMMATE_HANDOFF" "[name: handoff]" "interactive handoff strips frontmatter"
assert_contains "$TEAMMATE_EXEC_SECOND" "[--teammate-mode][tmux]" "subsequent execute pass keeps teammate mode"

rm -f "$ARGS_LOG5A" "$COUNT_FILE5A"
run_start "$PROJECT5A" "$HOME5A" "$FAKE_BIN5A" env ARGS_LOG="$ARGS_LOG5A" COUNT_FILE="$COUNT_FILE5A" "$START_BIN" --unattended --teammate-mode auto
assert_eq "$RUN_STATUS" "1" "--unattended --teammate-mode exit status"
UNATTENDED_TEAMMATE_CALL="$(sed -n '1p' "$ARGS_LOG5A")"
assert_contains "$UNATTENDED_TEAMMATE_CALL" "[--teammate-mode][auto]" "unattended execute passes teammate mode"
assert_contains "$UNATTENDED_TEAMMATE_CALL" "[-p][execute prompt]" "unattended execute stays non-interactive"
assert_not_contains "$UNATTENDED_TEAMMATE_CALL" "[name: execute]" "unattended execute strips frontmatter"

# Case 6b: interactive Codex handoff strips frontmatter before resume prompt injection.
HOME5B="$TMP_ROOT/home-codex-handoff"
PROJECT5B="$TMP_ROOT/project-codex-handoff"
FAKE_BIN5B="$TMP_ROOT/fake-bin-codex-handoff"
ARGS_LOG5B="$TMP_ROOT/codex-handoff-args.log"
COUNT_FILE5B="$TMP_ROOT/codex-handoff-count.txt"
mkdir -p "$HOME5B" "$PROJECT5B/.ralph/prompts" "$PROJECT5B/.ralph/plans" "$FAKE_BIN5B"
cat > "$FAKE_BIN5B/codex" <<'EOF_FAKE_CODEX_HANDOFF'
#!/usr/bin/env bash
set -euo pipefail
: "${ARGS_LOG:?}"
: "${COUNT_FILE:?}"
count=0
if [[ -f "$COUNT_FILE" ]]; then
  count="$(cat "$COUNT_FILE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$COUNT_FILE"
{
  for arg in "$@"; do
    printf '[%s]' "$arg"
  done
  printf '\n'
} >> "$ARGS_LOG"
if [[ "$count" == "2" ]]; then
  echo "codex handoff failed" >&2
  exit 7
fi
if [[ "$count" == "3" ]]; then
  echo "codex execute stop" >&2
  exit 7
fi
exit 0
EOF_FAKE_CODEX_HANDOFF
chmod +x "$FAKE_BIN5B/codex"
cat > "$PROJECT5B/.ralph/prompts/execute.md" <<'EOF_CODEX_EXECUTE_WITH_FRONTMATTER'
---
name: execute
description: test frontmatter
---
codex execute prompt
EOF_CODEX_EXECUTE_WITH_FRONTMATTER
cat > "$PROJECT5B/.ralph/prompts/handoff.md" <<'EOF_CODEX_HANDOFF_WITH_FRONTMATTER'
---
name: handoff
description: test frontmatter
---
codex handoff prompt
EOF_CODEX_HANDOFF_WITH_FRONTMATTER
printf 'spec\n' > "$PROJECT5B/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT5B/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$ARGS_LOG5B" "$COUNT_FILE5B"
run_start "$PROJECT5B" "$HOME5B" "$FAKE_BIN5B" env ARGS_LOG="$ARGS_LOG5B" COUNT_FILE="$COUNT_FILE5B" "$START_BIN" --codex
assert_eq "$RUN_STATUS" "1" "interactive Codex handoff three-call exit status"
assert_eq "$(wc -l < "$ARGS_LOG5B" | tr -d '[:space:]')" "3" "interactive Codex execute plus handoff plus execute"
CODEX_HANDOFF_EXEC_FIRST="$(sed -n '1p' "$ARGS_LOG5B")"
CODEX_HANDOFF_CALL="$(sed -n '2p' "$ARGS_LOG5B")"
CODEX_HANDOFF_EXEC_SECOND="$(sed -n '3p' "$ARGS_LOG5B")"
assert_contains "$CODEX_HANDOFF_EXEC_FIRST" "[codex execute prompt]" "interactive Codex execute uses stripped body prompt"
assert_not_contains "$CODEX_HANDOFF_EXEC_FIRST" "[name: execute]" "interactive Codex execute strips frontmatter"
assert_contains "$CODEX_HANDOFF_CALL" "[exec][resume][--last][codex handoff prompt]" "interactive Codex handoff resumes with stripped prompt body"
assert_not_contains "$CODEX_HANDOFF_CALL" "[name: handoff]" "interactive Codex handoff strips frontmatter"
assert_contains "$CODEX_HANDOFF_EXEC_SECOND" "[codex execute prompt]" "interactive Codex subsequent execute still uses stripped prompt body"
assert_contains "$RUN_STDERR" "Warning: Handoff failed with status 7; continuing Ralph loop." "interactive Codex handoff failure is visible and non-fatal"
assert_contains "$RUN_STDERR" "!!! RALPH FAILURE: handoff" "interactive Codex handoff failure summary is visible"

run_start "$PROJECT5A" "$HOME5A" "$FAKE_BIN5A" "$START_BIN" --teammate-mode invalid
assert_eq "$RUN_STATUS" "2" "--teammate-mode invalid exit status"
assert_contains "$RUN_STDERR" "--teammate-mode must be one of: auto, in-process, tmux" "--teammate-mode invalid validation message"

# Case 7: container mode uses /<basename> default workdir and honors --workdir.
HOME5="$TMP_ROOT/home-container"
PROJECT5="$TMP_ROOT/project-container-default"
FAKE_BIN5="$TMP_ROOT/fake-bin-container"
DOCKER_LOG5="$TMP_ROOT/docker-calls.log"
mkdir -p "$HOME5" "$PROJECT5/.ralph/prompts" "$PROJECT5/.ralph/plans" "$FAKE_BIN5"
cat > "$FAKE_BIN5/docker" <<'EOF_FAKE_DOCKER'
#!/usr/bin/env bash
set -euo pipefail
: "${DOCKER_LOG:?}"
if [[ "${1:-}" == "inspect" ]]; then
  echo "true"
  exit 0
fi
if [[ "${1:-}" == "exec" ]]; then
  {
    for arg in "$@"; do
      printf '[%s]' "$arg"
    done
    printf '\n'
  } >> "$DOCKER_LOG"
  echo "container exec failure" >&2
  exit 7
fi
echo "unexpected docker args: $*" >&2
exit 2
EOF_FAKE_DOCKER
chmod +x "$FAKE_BIN5/docker"
cat > "$FAKE_BIN5/sleep" <<'EOF_FAKE_SLEEP'
#!/usr/bin/env bash
exit 0
EOF_FAKE_SLEEP
chmod +x "$FAKE_BIN5/sleep"
printf 'execute prompt\n' > "$PROJECT5/.ralph/prompts/execute.md"
printf 'handoff prompt\n' > "$PROJECT5/.ralph/prompts/handoff.md"
printf 'spec\n' > "$PROJECT5/.ralph/plans/SPECIFICATION.md"
printf 'plan\n' > "$PROJECT5/.ralph/plans/EXECUTION_PLAN.md"

rm -f "$DOCKER_LOG5"
run_start "$PROJECT5" "$HOME5" "$FAKE_BIN5" env DOCKER_LOG="$DOCKER_LOG5" "$START_BIN" --unattended --container test-container
assert_eq "$RUN_STATUS" "1" "container default workdir exit status"
DEFAULT_DOCKER_CALL="$(tail -n 1 "$DOCKER_LOG5")"
assert_contains "$DEFAULT_DOCKER_CALL" "[-w][/project-container-default]" "container default workdir"

rm -f "$DOCKER_LOG5"
run_start "$PROJECT5" "$HOME5" "$FAKE_BIN5" env DOCKER_LOG="$DOCKER_LOG5" "$START_BIN" --unattended --container test-container --workdir /workspace/custom
assert_eq "$RUN_STATUS" "1" "container explicit workdir exit status"
EXPLICIT_DOCKER_CALL="$(tail -n 1 "$DOCKER_LOG5")"
assert_contains "$EXPLICIT_DOCKER_CALL" "[-w][/workspace/custom]" "container explicit workdir override"

echo "test_phase8_runtime_validation.sh: PASS"
