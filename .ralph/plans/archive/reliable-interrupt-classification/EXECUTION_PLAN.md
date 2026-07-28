# Reliable Interrupt Classification Execution Plan

## Objective

Deliver the behavior in `SPECIFICATION.md` through two independently useful
vertical slices. After the first slice, unattended main passes classify Codex
and Claude outcomes safely and consistently. After the second, the same safety
extends through handoff and callback boundaries, with complete documentation
and regression coverage.

The implementation beads are `ralph-b6h` (Slice 1) and `ralph-6u8` (Slice 2).
Beads remains the source of task status; this document records execution order,
acceptance boundaries, and verification rather than acting as a second issue
tracker.

> **Bead-ID correction.** This plan was originally written against a single bead
> `ralph-xyh`, which was never created in beads. Slice 1 is tracked by
> `ralph-b6h` and Slice 2 by `ralph-6u8`. Read references to `ralph-xyh` below as
> "the bead for the slice being worked".

## Status

- **Slice 1: COMPLETE** (commit `bdfe670`). Main-pass classification is
  status-first and backend-aware; Codex has no text fallback; the Claude
  fallback is an exact whole-line marker; main-pass log windows match their
  redirection mode. Evidence is recorded under "Slice 1 results" below.
- **Slice 2: COMPLETE.** The standalone Codex handoff text scan is gone; every
  handoff invocation is classified by `finish_handoff` → `classify_agent_outcome`.
  Building the real-SIGINT test exposed a genuine runtime defect (`ralph-daa`):
  on hosts without `setsid` the interrupt forward targeted Ralph's *own* process
  group. Both are fixed and covered. Evidence is under "Slice 2 results" below.
- **Slice 2 follow-up: COMPLETE** (`ralph-5fg`). A post-completion audit of the
  shipped code against the specification found requirement 4 still violated at
  the two *interactive* handoff call sites, which passed a hardcoded
  `EXECUTION_LOG` offset of 0. Fixed and covered by runtime case 3a-12. Evidence
  is under "Slice 2 follow-up results" below.
- **Second follow-up: COMPLETE** (`ralph-by0`, `ralph-4i0`, commit `27dd7ea`).
  The pre-archive audit this plan demanded found two more shipped violations,
  both reproduced end-to-end before any code changed. Evidence is under "Second
  follow-up results" below. Two lower-severity diagnostic defects were also
  found and filed for a separate cycle (`ralph-5k8`, `ralph-dsr`) — they degrade
  operator diagnostics but cannot misclassify an outcome.
- **Third audit: COMPLETE** (`ralph-l6v`). It found one more shipped defect
  (`ralph-5w6`, P1: a real SIGINT during unattended handoff was never forwarded)
  and one out-of-scope operational hazard (`ralph-rop`: container agents survive
  an interrupt). The defect is fixed and covered by runtime case 3a-13; the
  hazard is documented as an accepted gap. Evidence and the full branch ×
  requirement matrix are under "Third audit results" below.
- **Cycle archivable now.** `ralph-l6v` and `ralph-5w6` are closed with evidence,
  so `ralph-aud` — which holds the archive steps — is ready. `ralph-rop`,
  `ralph-5k8`, and `ralph-dsr` survive the archive as standalone bugs.

## Current-State Audit

The audit was performed from `main` at `1c0aa7c`, which matched
`origin/main` before this plan was written.

### What already works

- `run_noninteractive_cmd` launches the child in a process group, installs a
  temporary INT trap, forwards SIGINT, and returns the child status.
- Exit status 130 already has a dedicated, visible `exit_for_interrupt` path
  that writes to stderr and `EXECUTION_LOG.md` and exits 130.
- Ordinary unattended failures retain four attempts with delays of 0, 5, 15,
  and 45 seconds, structured diagnostics, and a final failure summary.
- Successful execute passes proceed to handoff, and callbacks run after the
  handoff boundary.
- The documented baseline is green: all CLI help smokes and all nine shell test
  suites pass. ShellCheck is optional and was not installed during the audit.

### Gaps against the specification

Gaps 1, 2, 3, 5, and the main-pass parts of 6 and 7 were closed by Slice 1.
Gap 4 and the handoff/callback parts of 6 and 7 remain open for Slice 2.

1. ~~`start` scans `ERROR_LOG` and `EXECUTION_LOG` for broad interrupt
   vocabulary before checking the child status.~~ **Closed in Slice 1.**
2. ~~The main-pass scanners are not backend-aware.~~ **Closed in Slice 1.**
3. ~~Main-pass stderr uses truncating redirection (`2> "$ERROR_LOG"`) but
   records an offset from the pre-truncation file.~~ **Closed in Slice 1**:
   `error_offset` is now fixed at 0 and `EXECUTION_LOG` remains
   append-relative.
4. **OPEN (Slice 2).** The interactive Codex handoff at `start:953`
   independently scans appended stderr for `task interrupted` before honoring
   the handoff status. It can repeat the same false classification after a
   successful main pass. (Note: the *unattended* handoff branch has no scan; the
   defect lives in the interactive branch, which uses the same broad substring
   match.)
5. ~~Claude compatibility needs an exact, line-anchored Claude-only marker
   evaluated only after status has ruled out success and 130.~~ **Closed in
   Slice 1** via `claude_interrupt_marker_present`.
6. **PARTIALLY OPEN (Slice 2).** Slice 1 added coverage proving successful
   transcript text is harmless, the current attempt is isolated after
   truncation, Codex has no text fallback, and status 130 is non-retriable.
   Still unproven: a real Ralph-delivered SIGINT is forwarded, and handoff and
   callbacks are skipped after interruption.
7. **PARTIALLY OPEN (Slice 2).** `docs/interrupts.md` and `docs/logging.md` now
   document the main-pass model correctly. They still need the handoff-boundary
   model.

### Implementation boundary

The change belongs in `start`, the runtime validation and diagnostic retry test
harnesses, and the interrupt/logging documentation. No CLI or configuration
surface needs to change. `ralph`, `init`, `upgrade`, `install`, historical logs,
and external Codex or Claude sources remain outside the implementation scope.

## Cross-Slice Design Rules

The outcome decision order is fixed for every unattended agent invocation:

1. A SIGINT caught by Ralph's trap exits 130 from the trap path.
2. Child status 130 exits 130 through `exit_for_interrupt`, identifying child
   status as the source.
3. Child status 0 is success. No text in stdout or stderr may override it.
4. For a nonzero, non-130 Claude result only, an exact whole-line verified
   compatibility marker (`task interrupted`, case-insensitive and whitespace
   tolerant) may classify the result as an interrupt.
5. Every other nonzero result follows the existing diagnostic and retry policy.

Codex has no text fallback. Log files are diagnostic data. Current-attempt
inspection must match the redirection mode: a truncated error log starts at
byte zero, while an appended execution or handoff log uses a captured byte
offset.

Each slice must end as a deployable repository state. Before beginning the next
slice, its focused and regression tests must pass, its bead notes must reflect
the evidence, and its commit must be pushed. The closeout sequence is:

```bash
git status --short
git add <slice files>
git commit -m "<slice outcome>"
git pull --rebase
bd sync
git push
git status --short --branch
```

The final status must show the branch up to date with `origin/main`. If a slice
discovers separate follow-up work, create a bead linked with
`discovered-from:ralph-xyh`; do not add a Markdown task list.

## Vertical Slice 1: Trust Process Outcomes for Main Passes

### User-visible capability

A successful unattended Codex or Claude execution pass continues normally even
when its transcript contains interrupt terminology, while a real status-130
interrupt remains visible and non-retriable and an ordinary failure still
receives diagnostics and retries.

### Implementation

1. Replace the shared broad scanners with an outcome classification path that
   receives the backend and child status explicitly.
2. Evaluate status 130 and status 0 before any compatibility-marker logic.
3. Disable text-based interrupt classification for Codex entirely.
4. Restrict the Claude fallback to the exact verified whole-line marker and
   apply it only to nonzero, non-130 Claude results.
5. Make main-pass log windows internally consistent: treat the truncating
   `ERROR_LOG` as current-attempt content beginning at byte zero and retain an
   append-relative offset for `EXECUTION_LOG` diagnostics.
6. Preserve the four-attempt retry schedule, diagnostic format, final failure
   summary, interactive behavior, and visible `exit_for_interrupt` logging.
7. Update `docs/interrupts.md` and the main-pass portions of `docs/logging.md`
   as part of the capability, not as a later cleanup.

### Automated acceptance

Extend the runtime-level fixtures, with focused helper coverage only where it
improves failure diagnosis, to prove:

- status-0 Codex stderr containing `previously interrupted`, `SIGINT`,
  `signal 2`, and `task interrupted` remains successful;
- quoted source, test data, and a Git-style diff of `ERROR_LOG.md` containing
  all interrupt vocabulary remain harmless and the pass reaches handoff;
- status-0 Claude output with incidental interrupt vocabulary remains
  successful;
- a nonzero Claude result containing only the exact whole-line compatibility
  marker exits 130 without retry, while prose containing the same words does
  not;
- child status 130 exits 130 after one attempt with a source-specific message
  in stderr and `EXECUTION_LOG.md`;
- an ordinary nonzero Codex result still makes exactly four attempts with the
  existing delays and diagnostic blocks;
- a pre-existing `ERROR_LOG` larger than the current attempt cannot hide
  current stderr, and stale prior content cannot classify or contaminate the
  current attempt.

### Slice 1 quality gate

```bash
bash tests/test_diagnostic_retry.sh
bash tests/test_phase8_runtime_validation.sh
bash -n start tests/test_diagnostic_retry.sh tests/test_phase8_runtime_validation.sh
```

Then run all CLI help smokes and all nine documented shell suites before the
slice commit. Run ShellCheck on `ralph start init upgrade install` when the tool
is available; record its absence rather than installing a new dependency as
part of this feature.

### Slice 1 completion boundary

Record the focused and full-suite results in `ralph-xyh`, commit the runtime,
tests, and updated docs together, execute the closeout sequence, and verify the
commit is present on `origin/main` before starting Slice 2.

### Slice 1 results (delivered)

Implemented in `start`:

- `interrupt_detected_in_error_log` and `interrupt_detected_in_output_log` were
  replaced by `claude_interrupt_marker_present` (exact whole-line
  `^[[:space:]]*task interrupted[[:space:]]*$`, case-insensitive) and
  `classify_agent_outcome`, which returns
  `interrupt-status | success | interrupt-marker | failure` in that precedence
  order and consults text only for a nonzero, non-130 Claude result.
- The main unattended loop now dispatches on that outcome instead of scanning
  logs before checking status.
- `error_offset` is fixed at 0 to match the truncating `2> "$ERROR_LOG"`
  redirection; `output_offset` remains the pre-attempt `EXECUTION_LOG` size.
- Interrupt messages now name the authoritative source:
  `child process exit status 130 (SIGINT)` and
  `verified Claude interrupt message`.

Tests added (`tests/test_phase8_runtime_validation.sh` cases 3a-1 … 3a-5, and
`tests/test_diagnostic_retry.sh` Test 7, which `awk`-extracts the two real
helpers out of `start` so the assertions cannot drift from shipped code):

| Requirement | Coverage |
|---|---|
| Bare `interrupted` / quoted `SIGINT` / `signal 2` / `task interrupted` in status-0 Codex stderr is harmless | Case 3a-2 fixture emits all of them plus a Git diff of `ERROR_LOG.md` |
| Status-0 Codex reaches handoff and the next loop step | Case 3a-2 asserts the handoff call and the second execute call |
| Status-0 Claude with incidental vocabulary stays successful | Case 3a-3 `success-with-vocabulary` |
| Nonzero Claude with the exact marker exits 130 after one attempt | Case 3a-3 `exact-marker` |
| Nonzero Claude with the same words as prose still retries 4× | Case 3a-3 `prose-only` |
| Codex has no text fallback (exact marker + nonzero still retries 4×) | Case 3a-4 |
| Child status 130 is non-retriable with a source-specific message | Case 3a-1 and case 3a of the pre-existing suite |
| Current-attempt log isolation with a larger stale `ERROR_LOG` | Case 3a-5, asserting on the extracted DIAGNOSTIC block, not the failure summary |
| Decision-order unit behavior, whitespace/case tolerance, offset windows, missing files | Test 7 (25 assertions) |

Reproduction and evidence:

```bash
bash tests/test_diagnostic_retry.sh            # 41 passed, 0 failed
bash tests/test_phase8_runtime_validation.sh   # PASS
bash -n start tests/test_diagnostic_retry.sh tests/test_phase8_runtime_validation.sh
```

Full gate: all four CLI help smokes exit 0; eight of the nine shell suites pass.
`tests/test_update_check.sh` fails at the "accepted update confirmation"
assertion, and it fails **identically at `HEAD` with the runtime stashed** — the
pre-existing macOS BSD `script` stdin defect already tracked as `ralph-hr2`. It
is unrelated to this work.

ShellCheck was not installed; per the slice instructions its absence is recorded
rather than adding a dependency.

Pre-fix falsification (the check that the new tests are meaningful): running the
new suite against `git show HEAD:start` with assertions made non-fatal produced
**14 distinct failing assertions**, including
`interrupt vocabulary in successful Codex stderr is harmless`,
`successful Codex pass reaches handoff`, `exact Claude marker exits 130`,
`nonzero Codex failure keeps the four-attempt schedule`, and
`diagnostics show current attempt stderr despite a larger prior log`. All 14 pass
after the fix.

## Vertical Slice 2: Preserve the Contract Through Handoff and Callbacks

### User-visible capability

A successful pass reliably crosses into handoff and the next loop even when
Codex emits self-referential diffs or interrupt words during execute or handoff.
A genuine interrupt during either boundary exits 130, runs neither later
handoff work nor callbacks, and cannot be retried or silently downgraded.

### Implementation

1. Remove the standalone Codex handoff text scan and apply the same
   status-first, backend-aware outcome policy used by main passes.
2. Preserve normal handoff compatibility: ordinary handoff failures remain
   visible and non-fatal unless the authoritative outcome is an interrupt.
3. Ensure Ralph-delivered SIGINT and child status 130 use source-specific
   messages, append the conclusion to `EXECUTION_LOG.md`, and exit before any
   remaining handoff, callback, or next-pass action.
4. Keep appended handoff stderr inspection, if needed for the exact Claude
   compatibility marker, isolated with an append-relative current-invocation
   offset.
5. Finish `docs/interrupts.md` and `docs/logging.md` with the backend-specific
   execute/handoff model, status precedence, non-retry guarantee, and the rule
   that stderr transcript data cannot override successful Codex status.

### Automated acceptance

Add end-to-end runtime fixtures with call-count and sentinel files to prove:

- a status-0 Codex execute transcript containing a Git diff of an error log
  reaches handoff and the following loop step;
- status-0 Codex handoff stderr containing all interrupt vocabulary does not
  terminate Ralph;
- child status 130 in the main pass is attempted once and creates neither a
  handoff sentinel nor a callback sentinel;
- a real SIGINT sent to the running Ralph process is forwarded, exits Ralph
  with 130, logs the authoritative source, and creates no handoff/callback
  sentinel;
- status 130 during unattended handoff exits 130 before callback or the next
  pass;
- ordinary non-interrupt handoff failure retains its warning, diagnostic
  summary, non-fatal continuation, and callback behavior;
- Claude's exact fallback remains backend-only and incidental prose stays
  harmless at the handoff boundary;
- container and host invocation branches continue to use the same outcome
  semantics through existing fake-runtime coverage.

### Slice 2 quality gate

Run the focused runtime and diagnostic suites, syntax-check every changed shell
file, then run the complete project gate:

```bash
./ralph --help
./ralph start --help
./ralph init --help
./ralph upgrade --help
bash tests/test_cli_dispatch.sh
bash tests/test_config_precedence.sh
bash tests/test_runtime_root_enforcement.sh
bash tests/test_phase8_runtime_validation.sh
bash tests/test_init_v2.sh
bash tests/test_upgrade_v2.sh
bash tests/test_install_v2.sh
bash tests/test_diagnostic_retry.sh
bash tests/test_update_check.sh
```

Run ShellCheck when available. Inspect the final diff specifically for changes
to retry counts, backoff timing, CLI/config interfaces, interactive flow, or
historical logs; none are allowed by this specification.

### Slice 2 completion boundary

Update `ralph-xyh` with the final requirement-to-test evidence and close it only
after all acceptance criteria pass. Commit the handoff/runtime tests and final
docs as one working slice, execute the closeout sequence, and verify the branch
is clean and up to date with `origin/main`.

### Slice 2 results (delivered)

Implemented in `start`:

- `finish_handoff` applies `classify_agent_outcome` to every handoff invocation
  (Codex/Claude × host/container × interactive/unattended). The standalone
  `grep -q "task interrupted"` scan in the interactive Codex handoff is deleted.
  Interrupts report `handoff child process exit status 130 (SIGINT)` or
  `verified Claude interrupt message during handoff`; every other nonzero status
  keeps its warning, `handoff` failure summary, callback, and next pass.
- The unattended handoff now captures a real status. Previously each branch ended
  in `|| echo "Warning: Handoff failed (non-fatal)"`, which swallowed the status
  so no classification was possible.
- Operator-facing output is written through fd 9, a saved duplicate of the
  console stderr Ralph started with. Without it, interrupt conclusions and
  failure summaries raised inside the unattended handoff block would be captured
  into `ERROR_LOG` instead of reaching the terminal.
- `handle_ctrl_c` now appends its conclusion to `EXECUTION_LOG` and names the
  exit status, matching `exit_for_interrupt`.
- The `run_noninteractive_cmd` INT trap calls `exit_for_interrupt`, so a
  Ralph-received SIGINT is reported with its authoritative source instead of
  exiting 130 silently.

**Defect found while writing the test (`ralph-daa`), not anticipated by the plan.**
`run_noninteractive_cmd` resolved its signal target with
`ps -o pgid=` whenever `setsid` was unavailable — which is *always* the case on
macOS. A plain background child shares Ralph's process group, so the resolved
target `-$pgid` was **Ralph's own group**: the trap's `kill -INT/-TERM/-KILL`
signaled Ralph itself, SIGKILLing it before `exit_for_interrupt` could run.
Measured behavior before the fix: exit **137**, no console message, no
`EXECUTION_LOG` conclusion — a direct violation of specification requirement 5.
Fixes: launch under bash job control so the agent leads its own process group;
never signal a group that still equals Ralph's own (fall back to the child pid);
and escalate INT → TERM → KILL via `ralph_forward_interrupt`, stopping as soon as
the agent exits so Ralph always survives to report.

Tests added (`tests/test_phase8_runtime_validation.sh` cases 3a-6 … 3a-11):

| Requirement | Coverage |
|---|---|
| Status-0 Codex handoff stderr full of interrupt vocabulary does not terminate Ralph | Case 3a-6 (also asserts callback + next execute pass) |
| Main-pass status 130 creates neither handoff nor callback sentinel | Case 3a-7 |
| Status 130 during unattended handoff exits before callback and next pass | Case 3a-8 (console + `EXECUTION_LOG`) |
| Claude's exact marker applies at handoff; Codex has no fallback there | Case 3a-9 (both backends) |
| Ordinary handoff failure keeps warning, summary, non-fatal continuation, callback | Case 3a-10 |
| A real SIGINT is forwarded, exits 130, names its source, skips handoff/callback | Case 3a-11 |

The test harness needed two fixes of its own, both real constraints worth
recording:

1. A background child of a **non-interactive** shell inherits `SIGINT = SIG_IGN`,
   and `trap ... INT` **cannot override an inherited SIG_IGN**. The first draft
   of case 3a-11 launched Ralph with `( ... ) &`, so `kill -INT` was a silent
   no-op and the suite hung indefinitely (observed: 8+ minutes, 20 callback
   runs). The case now uses `set -m` around the launch.
2. The case is time-bounded by a watchdog: if Ralph ignores the signal it fails
   with "Ralph ignored a real SIGINT and had to be killed after 20s" instead of
   hanging.

Reproduction and evidence:

```bash
bash tests/test_phase8_runtime_validation.sh   # PASS
bash -n start tests/test_phase8_runtime_validation.sh
```

Full gate at the Slice 2 boundary — all four CLI help smokes exit 0; eight of the
nine shell suites pass:

| Suite | Result |
|---|---|
| `test_cli_dispatch.sh` | PASS |
| `test_config_precedence.sh` | PASS |
| `test_runtime_root_enforcement.sh` | PASS |
| `test_phase8_runtime_validation.sh` | PASS |
| `test_init_v2.sh` | PASS |
| `test_upgrade_v2.sh` | PASS |
| `test_install_v2.sh` | PASS |
| `test_diagnostic_retry.sh` | PASS |
| `test_update_check.sh` | FAIL — pre-existing `ralph-hr2` |

`test_update_check.sh` fails at "accepted update confirmation" and fails
**identically at `HEAD` with the runtime stashed** (verified via `git stash`),
confirming the pre-existing macOS BSD `script` stdin defect is unrelated.
ShellCheck was not installed; its absence is recorded rather than adding a
dependency.

Pre-fix falsification: the new cases were run against a `git worktree` at
`b0f5833` (pre-Slice-2) with assertions made non-fatal, producing **17 distinct
failing assertions**, including `a real SIGINT exits Ralph with 130`,
`a real SIGINT is forwarded to the agent process group`,
`handoff status 130 exits 130`, `handoff interrupt must not run the callback`,
`exact Claude marker during handoff exits 130`,
`ordinary handoff failure prints its summary`, and
`unattended Codex handoff resumes the recorded session id`. All 17 pass after the
fix.

Documentation: `docs/interrupts.md` gains the handoff-boundary decision table,
the what-an-interrupt-skips matrix, and a signal-forwarding/process-group
section. `docs/logging.md` gains per-branch handoff log windows and a handoff
logging section covering the saved-console-stderr rule.

### Slice 2 follow-up results (`ralph-5fg`, delivered)

The Slice 2 closeout declared the milestone complete. A later independent audit
of `start` against the specification — not of the plan's own claims — found
specification requirement 4 still violated in the code Slice 2 shipped.

**Defect.** `EXECUTION_LOG` is append-only and survives across runs, so an offset
of 0 means "scan the entire history", not "scan nothing". Both interactive handoff
call sites passed a literal `0` for that window while carefully computing a real
offset for `ERROR_LOG`. A `task interrupted` line left in `EXECUTION_LOG.md` by
any earlier unattended run therefore classified a *later* interactive Claude
handoff failure as an interrupt.

Measured end-to-end against the pre-fix runtime: an interactive Claude run whose
handoff fails with status 7 exits **130** with
`Ralph interrupted by verified Claude interrupt message during handoff`, skipping
the callback and next pass. Expected 1 with a non-fatal warning.

**Fix.** Capture the pre-invocation `EXECUTION_LOG` size in both interactive
branches, matching the unattended handoff pattern. Neither branch writes to that
log, so the window is empty by construction rather than unbounded.

**Why Slice 2 missed it.** Every handoff case (3a-6 … 3a-11) runs `--unattended`.
Neither interactive `finish_handoff` call site had any classification coverage, so
requirement 9 was only proven for main-pass and unattended-handoff windows.

Tests added — runtime case 3a-12, covering both interactive branches:

| Requirement | Coverage |
|---|---|
| Stale `EXECUTION_LOG` marker cannot classify an interactive Claude handoff failure | 3a-12 Claude run (status 1, non-fatal warning, next pass reached) |
| Same for the interactive Codex branch | 3a-12 Codex run |
| Narrowing the window does not disable genuine handoff interrupts | 3a-12 positive control (`HANDOFF_EXIT=130` → exit 130, source named, next pass skipped) |
| The fixture is load-bearing | `MARKER_SENTINEL` plus `assert_interactive_window_seed_intact`, which asserts on the seeded prefix only |

Reproduction and falsification:

```bash
bash tests/test_phase8_runtime_validation.sh   # PASS
bash -n start tests/test_phase8_runtime_validation.sh
git worktree add /tmp/prefix_ralph HEAD --detach   # pre-fix runtime
```

Three mutation checks, each producing the correct diagnosis:

| Mutation | Result |
|---|---|
| Case 3a-12 against the pre-fix `start` | FAILS: `expected: 1, actual: 130` |
| Seeded marker line deleted, pre-fix `start` | FAILS on the fixture guard, not the behavior assertion |
| Seeded marker line deleted, fixed `start` | FAILS on the fixture guard |

A first draft of the guard asserted on the whole post-run `EXECUTION_LOG` and
survived deletion of the seed, because Ralph's own failure summary quotes
`ERROR_LOG` (which legitimately contains the marker). The guard now reads only the
seeded byte prefix.

Two documentation corrections came out of the same review:

- `docs/interrupts.md` "Interactive Mode" described pre-`bdfe670` behavior
  ("Ralph continues … it does not stop"). Measured: a terminal Ctrl+C reaches
  Ralph too, because Ralph is in the signalled foreground process group, so
  Ralph's own trap exits 130 **regardless of the agent's status** — verified for
  an agent that absorbs the signal, works 6 more seconds, and exits 0. An
  intermediate rewrite of mine claimed the opposite (that exit status decides) and
  was itself wrong; the shipped text is the measured behavior.
- The handoff parity claim was overstated. The interactive main pass has no marker
  fallback at all, and the Claude marker row is unreachable in an interactive
  handoff because that branch writes to neither log. Both caveats are now stated.

### Second follow-up results (`ralph-by0`, `ralph-4i0`, delivered)

The previous session's closeout said "no implementation work remains" and left
only the archive move. The audit this plan mandated — of the *code* against the
*specification*, not of this document's claims — found two more violations. Both
were reproduced end-to-end against the shipped runtime **before** any code
changed, so neither is a speculative finding.

**Defect A (`ralph-by0`, P0): the original bug class had reappeared on the Claude
side.** `claude_interrupt_marker_present` matched
`^[[:space:]]*task interrupted[[:space:]]*$` — allowing *leading* whitespace —
and was applied to both `ERROR_LOG` and `EXECUTION_LOG` (where Claude stdout
lands). A Git diff *context* line carries a single leading space, and Markdown
code blocks are indented, so quoted text again became process control.

Measured before the fix (`--claude --unattended`, agent exits 1, stderr contains
a diff of `.ralph/logs/ERROR_LOG.md` whose context line is `␣task interrupted`):
**exit 130 after 1 attempt**, `Ralph interrupted by verified Claude interrupt
message`. Expected exit 1 after 4 attempts. The four-attempt retry policy was
silently deleted and the loop stopped. After the fix: exit 1, 4 attempts, zero
exit-130 messages.

Fix: anchor the marker at column 0 (`^task interrupted[[:space:]]*$`). Trailing
whitespace, trailing CR, and case remain tolerated because those are cosmetic;
indentation is not, because it is the signature of quoted content. Claude emits
its own message at column 0, so this removes no verified capability.

**Rejected approach — do not re-litigate.** Keeping leading-whitespace tolerance
and instead trying to *detect* diff/code-block context (e.g. skipping lines after
a `diff --git` header, or tracking fence state) was considered and rejected: it
reintroduces transcript parsing as a control channel, which is exactly what
specification requirement 4 forbids. Column anchoring needs no knowledge of the
surrounding format.

Note the two fixtures that had to change: case 3a-3 `exact-marker` and case 3a-9
`handoff-exact-marker` both emitted `␣␣Task Interrupted␣␣`, and Test 7 asserted
leading-whitespace tolerance outright. Those assertions encoded the defect, so
the tests passed while the behavior was wrong — a reminder that a green suite
only proves consistency with whatever the fixtures assume.

**Defect B (`ralph-4i0`, P1): the Codex handoff session id was hijackable by
quoted log text.** Both handoff call sites extracted it with
`awk -F 'session id:' '/session id:/ {id=$2} END {print id}'` over the whole
`ERROR_LOG`, keeping the **last** match anywhere in the file. Specification
requirement 4 names this exact scenario: "interpret a self-referential diff of
`ERROR_LOG.md` as control information."

Measured before the fix: a successful Codex pass emitting its real header
`session id: 1111-REAL-SESSION` followed by a diff of `.ralph/logs/ERROR_LOG.md`
containing `+session id: 9999-STALE-HIJACK` caused Ralph to run
`codex … exec resume 9999-STALE-HIJACK`. With the strengthened fixture the
pre-fix runtime resumed `prose-hijack-session in passing` — an id scraped out of
an English sentence. Handoff work is written against a foreign or nonexistent
rollout. After the fix: `resume 1111-REAL-SESSION`.

Fix: `codex_session_id_from_log` requires a column-0 `session id:` header, takes
the **first** match (the real header precedes any work the agent does), and
requires an id-shaped value (one `[A-Za-z0-9_-]` token). No valid header means no
id, so the caller keeps its existing `exec resume --last` fallback.

Tests added:

| Requirement | Coverage |
|---|---|
| Indented marker in a quoted diff keeps the 4-attempt schedule (main pass) | Case 3a-3 `diff-context` (diff context line, `+` line, and an indented code block) |
| Same at the handoff boundary, non-fatal, callback still runs | Case 3a-9 `handoff-diff-context` |
| Column-0 marker still exits 130 non-retriably | Case 3a-3 `exact-marker`, 3a-9 (fixtures corrected to column 0) |
| Marker tolerates case, trailing whitespace, trailing CR but not indentation | `test_diagnostic_retry.sh` Test 7 (3 new prose rows: space-, 4-space-, tab-indented) |
| A diffed/context/indented/prose session id cannot hijack the resume target | Case 3a-6 (4 rival ids below the real header) + `SESSION_HIJACK_SENTINEL` fixture guard |
| Session id extraction unit behavior (first match, id shape, empty, missing file) | Test 8, 10 assertions, `awk`-extracted from `start` so it cannot drift |

Reproduction and falsification:

```bash
bash tests/test_diagnostic_retry.sh            # 56 passed, 0 failed
bash tests/test_phase8_runtime_validation.sh   # PASS
bash -n start tests/test_diagnostic_retry.sh tests/test_phase8_runtime_validation.sh
git worktree add /tmp/prefix_by0 HEAD --detach  # pre-fix runtime
```

| Mutation | Result |
|---|---|
| New Test 7 rows against pre-fix `start` | FAILS 3×: `expected failure, got interrupt-marker` |
| Case 3a-3 `diff-context` against pre-fix `start` | FAILS: `expected: 1, actual: 130` |
| Case 3a-6 hijack rows against pre-fix `start` | FAILS: resumed `prose-hijack-session in passing` |
| Test 8 against pre-fix `start` | FAILS on the extraction guard (helper absent) |

Full gate after both fixes: four CLI help smokes exit 0; eight of nine suites
pass. `test_update_check.sh` fails at "accepted update confirmation" and fails
**identically with all five changed files stashed** — pre-existing `ralph-hr2`.
ShellCheck is still not installed; recorded rather than added as a dependency.

Documentation: `docs/interrupts.md` and `docs/logging.md` now state the column-0
anchoring for both the Claude marker and the Codex session id, and explain *why*
indentation is rejected.

### Third audit results (`ralph-l6v`, delivered)

Method: build fake agents and run the real `start` end-to-end against the two
known-unproven cells. The container cell used a **real** `alpine` docker
container, not the fake `docker` shim the existing suite uses — that distinction
is what produced `ralph-rop`.

**Defect A (`ralph-5w6`, P1): a real SIGINT during unattended handoff was never
forwarded.** The unattended handoff invoked the agent *directly*, unlike the main
pass and the interactive Codex handoff, which both go through
`run_noninteractive_cmd`. Bash defers a trap handler until the running foreground
child returns, so the signal was unactionable: it never reached the agent, Ralph's
exit waited out the agent's full remaining runtime, and Ralph printed the generic
`handle_ctrl_c` message instead of naming the source. This violates Slice 2
implementation requirement 3 ("exit before any remaining handoff, callback, or
next-pass action") — Ralph waited *for* the remaining handoff work.

Measured before the fix, identical stimulus (`kill -INT <ralph-pid>`), fake agent
traps INT and exits at once but otherwise runs 100 × 0.1s ticks:

| SIGINT during | exit | Ralph exit latency | forwarded | agent ticks |
|---|---|---|---|---|
| main pass | 130 | 0s | YES | 4 |
| unattended handoff | 130 | **12s** | **NO** | **100** |

After the fix the handoff row reads `130 / 1s / YES / 4` — the main-pass numbers.

*Why no user had hit it:* a terminal Ctrl+C signals the whole foreground process
group, so the agent gets it directly. Measured at the handoff boundary:
signalling the **group** gave `latency=0s, forwarded=YES, ticks=3`; signalling
Ralph's **pid** gave `latency=12s, forwarded=NO, ticks=100`. The gap appears only
when SIGINT reaches Ralph's pid alone — `kill -INT <pid>`, a supervisor or init
signalling the main pid, or Ralph running as a background job.

Fix: route every unattended handoff invocation through `run_noninteractive_cmd`.
The container branch expands the docker command explicitly because
`run_noninteractive_cmd` may exec through `setsid`, which cannot invoke the
`container_exec` shell function. The interactive Claude handoff is deliberately
**not** changed: it needs the agent in Ralph's foreground group for TTY access,
and a terminal Ctrl+C reaches it directly there.

Tests added — runtime case 3a-13, both backends:

| Requirement | Coverage |
|---|---|
| A real handoff SIGINT is forwarded to the handoff agent | 3a-13 `forward_sentinel`, Codex and Claude |
| It exits 130 naming Ralph's own handler, not the generic Ctrl+C message | 3a-13 console + `EXECUTION_LOG` assertions |
| It runs neither remaining handoff work nor the callback | 3a-13 callback sentinel |
| It exits *promptly* rather than after the agent finishes | 3a-13 tick-count bound (< 40 of 100) |
| The fixture is load-bearing | 3a-13 asserts the agent was mid-run when signalled (`ticks_at_signal >= 1`) |

The promptness assertion exists because exit status cannot falsify this defect:
a deferred trap still exits 130, just late. Verified by soft-failing the
forwarding and message assertions against the pre-fix runtime — the tick bound
alone still caught it, reporting `ticks when signalled: 4, ticks when Ralph
exited: 100`.

Reproduction and falsification:

```bash
bash tests/test_phase8_runtime_validation.sh   # PASS
bash -n start tests/test_phase8_runtime_validation.sh
git worktree add /tmp/prefix_5w6 HEAD --detach  # pre-fix runtime
```

| Mutation | Result |
|---|---|
| Case 3a-13 against the pre-fix `start` | FAILS: forwarding sentinel missing |
| Same, forwarding + message assertions soft-failed | FAILS on the tick bound (100 of 100) |

**Defect B (`ralph-rop`, P2, accepted gap): container agents survive an
interrupt.** Signal forwarding cannot cross a container PID namespace —
`docker exec` does not propagate signals, and the agent is in a different
namespace. Measured with a real container, 2/2 runs identical: Ralph exits 130
promptly and correctly (source named, no handoff, no callback), but the
in-container agent was still alive and had advanced from 5 to 24 ticks two
seconds *after* Ralph exited.

Recorded as an **accepted gap**, not a blocker: specification requirement 5
constrains Ralph's own behavior (stop, exit 130, report, skip handoff/callbacks)
and Ralph satisfies every clause. Stopping an agent inside a container is not a
stated requirement. It is filed rather than dropped because it is a real hazard —
an unsupervised agent can keep committing and pushing — and is documented in
`docs/interrupts.md` and `DEVELOPERS.md`.

**Branch × requirement matrix** (backend × mode × boundary × host). `—` means the
cell does not exist. Cells marked *audit* were proven by this round's probes; the
container/interactive column is the residual gap.

| Cell | Classification (reqs 1-3, 5-9) | Real SIGINT (req 4) |
|---|---|---|
| Codex / unattended / main / native | PROVEN 3a-1,2,4,5 | PROVEN 3a-11 |
| Codex / unattended / handoff / native | PROVEN 3a-6,9,10 | PROVEN 3a-13 |
| Claude / unattended / main / native | PROVEN 3a-3 | PROVEN by shared launcher; 3a-13 covers Claude at handoff |
| Claude / unattended / handoff / native | PROVEN 3a-9 | PROVEN 3a-13 |
| Codex / interactive / main / native | PROVEN 3a-12 (status-only path) | PROVEN 3a-11 path shared |
| Codex / interactive / handoff / native | PROVEN 3a-12 | PROVEN 3a-12 positive control |
| Claude / interactive / main / native | PROVEN 3a-12 | Ralph's own trap; measured in Slice 2 follow-up |
| Claude / interactive / handoff / native | PROVEN 3a-12 | By design in Ralph's foreground group — documented |
| Codex / unattended / main / container | PROVEN — audit sweep | GAP `ralph-rop` |
| Codex / unattended / handoff / container | PROVEN — audit sweep | GAP `ralph-rop` |
| Claude / unattended / main / container | PROVEN — audit sweep | GAP `ralph-rop` |
| Claude / unattended / handoff / container | PROVEN — audit sweep | GAP `ralph-rop` |
| Any / interactive / any / container | ASSUMED — accepted gap (needs a TTY; not automatable in this suite) | GAP `ralph-rop` |

The container classification cells were proven by an eight-case adversarial sweep
(a fake `docker` that execs the real command, plus a fake agent emitting a
self-referential `ERROR_LOG` diff with four rival session ids and full interrupt
vocabulary). Every cell behaved identically to its native counterpart: the
adversarial success transcript resumed `real-container-session`, status 130 at
both boundaries exited 130 with the source named and no callback, the exact
Claude marker fired only for Claude, and Codex had no text fallback. The sweep
was re-run after the `ralph-5w6` fix with identical results.

Two accepted gaps, both stated rather than left implicit: `ralph-rop`
(interrupts cannot cross into a container) and the container/interactive row
(that path requires a real TTY, which the harness cannot supply).

Full gate after the fix: four CLI help smokes exit 0; eight of nine suites pass.
`test_update_check.sh` fails at "accepted update confirmation" and fails
**identically with `start` and the test file stashed** — pre-existing
`ralph-hr2`. ShellCheck is still not installed; recorded rather than added.

The durable artifacts of this audit are runtime cases 3a-6…3a-13. The probe
scaffolds themselves lived under `/tmp/aud_l6v/` and are **not** recoverable; the
only one worth rebuilding is the real-container orphan check, whose recipe is
written out in full in `ralph-rop`. Three traps that cost time and are worth
knowing before rebuilding any of them:

- The fake agent must detect a handoff invocation by scanning **all** arguments
  for `resume` / `--continue`. Permission flags precede the subcommand, so a
  positional check (`$2 == resume`) never fires and the probe silently measures
  nothing.
- A container fake must select which phase is slow from a file the host writes,
  or both phases behave identically and the measurement is meaningless.
- Write probes as `.sh` files and run them with `bash`. The default shell here is
  zsh, where inline `set -m` fails outright.

### Why two audits in a row found shipped violations

All three misses share one shape: **a requirement was proven in one branch and
assumed in the others.** `ralph-5fg` hid behind handoff coverage that was
`--unattended`-only. `ralph-by0` and `ralph-4i0` hid behind fixtures that
asserted the buggy behavior was correct. `ralph-5w6` hid behind main-pass SIGINT
coverage, in the one handoff branch that did not share the main pass's launcher.
A green suite is evidence about the fixtures, not about the specification.

The third audit adds two transferable lessons:

- **Assert on the mechanism, not just the outcome.** `ralph-5w6` still exits 130.
  Every status assertion passes against the broken runtime; only a *promptness*
  measurement (tick counts) falsifies it. When a defect's symptom is "eventually
  correct", exit status is not a test.
- **A fake that stands in for a boundary cannot test the boundary.** The fake
  `docker` shim made the container path look native, so it could never surface
  `ralph-rop`. The PID-namespace question needed a real container.

## Verification Traceability

| Specification verification | Delivery slice | Primary evidence | Status |
|---|---:|---|---|
| 1. Bare `interrupted` in successful Codex stderr | 1 | Runtime case 3a-2 | DONE |
| 2. Quoted `SIGINT`, `signal 2`, `task interrupted` | 1 | Runtime case 3a-2 | DONE |
| 3. Error-log Git diff continues to handoff/loop | 1, 2 | Runtime case 3a-2 (execute → handoff → next pass call log); case 3a-6 (handoff-stderr variant) | DONE |
| 4. Ralph-handled SIGINT exits 130 without retry | 2, follow-up 3 | Runtime case 3a-11 (watchdog-bounded process/sentinel fixture, main pass); case 3a-13 (unattended handoff, both backends, asserts forwarding *and* promptness) | DONE |
| 5. Child status 130 is non-retriable | 1 | Runtime case 3a-1 (single attempt); case 3a-7 (no sentinels) | DONE |
| 6. Ordinary nonzero Codex failure still retries | 1 | Runtime case 3a-4 (4 attempts + final summary) | DONE |
| 7. Verified Claude interrupt remains non-retriable | 1, 2 | Runtime case 3a-3 `exact-marker`; case 3a-9 (handoff); `test_diagnostic_retry.sh` Test 7 | DONE |
| 8. Incidental Claude vocabulary is harmless | 1, 2, follow-up 2 | Runtime case 3a-3 `success-with-vocabulary` / `prose-only` / `diff-context`; case 3a-9 `handoff-diff-context`; case 3a-10 (handoff prose); Test 7 indented rows | DONE |
| 9. Current-attempt log isolation | 1, follow-ups 1-2 | Runtime case 3a-5 (stale larger log); Test 7 offset assertions; case 3a-12 (interactive handoff windows); case 3a-6 + Test 8 (session id cannot be read from quoted log text) | DONE |
| 10. Existing suites remain green | 1, 2, follow-ups 1-3 | Full project quality gate (8/9 suites; `test_update_check.sh` pre-existing `ralph-hr2`, verified identical with changes stashed) | DONE at the third audit boundary |

## Completion State

**Every known exit condition is met, and this time the branch matrix backs it.**
The identical table was true before `ralph-5fg`, and before `ralph-by0` and
`ralph-4i0` — but each of those rounds asserted coverage it had not measured. The
third audit measured every cell and states its two remaining gaps explicitly.

| Condition | State |
|---|---|
| Both slice commits on `origin/main` | Slice 1 `bdfe670`, Slice 2 `4a4764f` |
| Follow-up defects fixed and pushed | `ralph-5fg` (follow-up 1); `ralph-by0` + `ralph-4i0` (follow-up 2); `ralph-5w6` (third audit) |
| Implementation beads closed with evidence | `ralph-b6h`, `ralph-6u8`, plus the discovered `ralph-daa`, `ralph-5fg`, `ralph-by0`, `ralph-4i0`, `ralph-5w6` |
| Working tree clean and up to date | `git status --short --branch` → `## main...origin/main` |
| Every traceability row automated and passing | All 10 rows DONE |
| Out-of-scope defects filed, not silently dropped | `ralph-5k8`, `ralph-dsr` (diagnostic quality; cannot misclassify an outcome); `ralph-rop` (containerized agent orphaned by an interrupt) |
| Branch coverage proven, not inferred | **ESTABLISHED** — 13-row matrix under "Third audit results", with two accepted gaps: `ralph-rop` (agent survival inside a real container) and container/interactive classification (needs a real TTY) |

Specification requirements 1-6 and verification requirements 1-10 are
implemented, documented in `docs/interrupts.md` and `docs/logging.md`, and
covered by automated tests. Every branch the specification names — backend ×
mode × boundary × host — is now either proven by a cited artifact or named as an
accepted gap. Nothing is left implicit.

## Next Action: Archive

**Three audits, three rounds of shipped defects, then a clean matrix.** This
section claimed "no implementation work remains" twice and was wrong both times:
round one missed `ralph-5fg` (requirement 4 at the interactive handoff sites);
round two found `ralph-by0` (P0) and `ralph-4i0` (P1). Round three — `ralph-l6v`
— found `ralph-5w6` (P1: a real SIGINT during unattended handoff was never
forwarded) and the out-of-scope `ralph-rop`. `ralph-5w6` is fixed, covered by
runtime case 3a-13, and falsified against a pre-fix worktree. The difference from
the earlier rounds is not confidence, it is the matrix: each cell now cites an
artifact or is declared a gap.

So the next action is **`ralph-aud`** — the archive. It holds the steps. Keep the
lesson that made the audits work: **prefer adversarial repro against the shipped
runtime over re-reading this plan.**

Related but deliberately **not** blocking the archive: `ralph-5k8` and
`ralph-dsr`. Both degrade operator diagnostics without being able to misclassify
an outcome or change a retry decision, so they survive the archive as standalone
bugs. Each carries its measured repro and a fix direction.

Unrelated to this cycle — do not treat as unfinished work: `ralph-699`,
`ralph-hr2`, `ralph-605`, `ralph-azu`, `ralph-fiq`. `ralph-hr2` is the
pre-existing `test_update_check.sh` failure this cycle's gate deliberately
tolerated.

### Open question, carried out of this cycle

Whether `docs/interrupts.md` describes the interactive Ctrl+C model correctly is
unresolved and does **not** block the archive. It is tracked by **`ralph-7fi`**,
which carries the three competing positions, the two that were already wrong, and
the pty-based method needed to settle it. The measurement this cycle produced is
under "Slice 2 follow-up results" above.

## Constraints a Future Change Must Not Break

These are the load-bearing invariants this cycle established. Re-litigating any
of them will reintroduce a fixed bug:

- **Never classify an interrupt from log text for Codex.** Codex mirrors its
  whole transcript — diffs, source, quoted logs — onto stderr. This was the
  original bug. Only Claude has a text fallback, and only the exact whole-line
  marker on an already-failed result.
- **Status is checked before text, always.** A status-0 result is successful and
  no text may override it.
- **Never signal a process group that equals Ralph's own.** See `ralph-daa` and
  the Slice 2 results; doing so SIGKILLs Ralph before it can report.
- **`set -m` is required, not stylistic, when launching an agent without
  `setsid` and when a test signals a live Ralph.** A background child of a
  non-interactive shell inherits `SIGINT = SIG_IGN`, which `trap` cannot
  override. Removing it silently discards signals and hangs the suite.
- **Operator-facing output inside the unattended handoff must go through the
  saved console stderr (fd 9).** That block redirects fd 2 into `ERROR_LOG`, so
  plain `>&2` writes vanish from the terminal.
- **Retry counts (`MAX_ATTEMPTS=4`) and backoff delays (0/5/15/45s) are out of
  scope** for interrupt work and were verified unchanged.
- **Text taken from a log must be anchored at column 0.** Both the Claude
  interrupt marker and the Codex handoff session id are read out of transcripts
  that quote diffs, code blocks, and log files. A Git diff *context* line begins
  with a single space and code blocks are indented, so leading-whitespace
  tolerance is what converts quoted data into process control. See `ralph-by0`
  and `ralph-4i0`. Do not "fix" this by parsing diff or fence context instead —
  that reintroduces the transcript as a control channel.
- **When reading a header out of a log, take the FIRST match, not the last.** The
  real Codex `session id:` header precedes any work the agent does, so everything
  after it is transcript data. The old `END { print id }` awk idiom took the last
  match and resumed whatever id the agent happened to quote (`ralph-4i0`).
- **Never pass a literal `0` window offset for `EXECUTION_LOG`.** It is
  append-only and outlives the run, so `0` scans every prior pass. See
  `ralph-5fg`. Branches that write nothing to it must still capture the current
  size — that is what makes the window empty.
- **A "the fixture was really present" guard must read only the seeded prefix.**
  Ralph appends a failure summary that quotes `ERROR_LOG`, so a whole-file
  assertion passes even when the seed lost the line it was testing.
