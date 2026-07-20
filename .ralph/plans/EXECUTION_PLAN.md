# Reliable Interrupt Classification Execution Plan

## Objective

Deliver the behavior in `SPECIFICATION.md` through two independently useful
vertical slices. After the first slice, unattended main passes classify Codex
and Claude outcomes safely and consistently. After the second, the same safety
extends through handoff and callback boundaries, with complete documentation
and regression coverage.

The implementation bead is `ralph-xyh`. Beads remains the source of task
status; this document records execution order, acceptance boundaries, and
verification rather than acting as a second issue tracker.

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

1. `start` scans `ERROR_LOG` and `EXECUTION_LOG` for broad interrupt vocabulary
   before checking the child status. A status-0 Codex pass can therefore be
   changed into status 130 by arbitrary transcript text.
2. The main-pass scanners are not backend-aware. The stderr expression accepts
   `task interrupted`, the bare word `interrupted`, `sigint`, and `signal 2`
   for both Codex and Claude.
3. Main-pass stderr uses truncating redirection (`2> "$ERROR_LOG"`), but the
   scan and diagnostic code record an offset from the pre-truncation file.
   A larger old file can cause current evidence to be skipped; a smaller old
   file can make window semantics misleading. `EXECUTION_LOG` is appended, so
   its byte offset is valid and should remain append-relative.
4. The unattended Codex handoff independently scans appended stderr for
   `task interrupted` before honoring the handoff status. It can repeat the
   same false classification after a successful main pass.
5. Claude's historical compatibility behavior began with the exact phrase
   `task interrupted`, but later broadened into the shared bare-word matcher.
   Compatibility needs an exact, line-anchored Claude-only marker and must only
   be considered after authoritative status has ruled out success and status
   130.
6. Existing tests prove retry counts and status-130 handling, but do not prove
   that successful transcript text is harmless, that the current attempt is
   isolated after truncation, that a real Ralph-delivered SIGINT is forwarded,
   or that handoff and callbacks are skipped after interruption.
7. `docs/interrupts.md` and `docs/logging.md` currently describe broad log text
   as process-control evidence and therefore document the defective behavior.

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

## Verification Traceability

| Specification verification | Delivery slice | Primary evidence |
|---|---:|---|
| 1. Bare `interrupted` in successful Codex stderr | 1 | Runtime status-0 Codex fixture |
| 2. Quoted `SIGINT`, `signal 2`, `task interrupted` | 1 | Mixed-vocabulary transcript fixture |
| 3. Error-log Git diff continues to handoff/loop | 1, 2 | Execute-to-handoff call-count fixture |
| 4. Ralph-handled SIGINT exits 130 without retry | 2 | Asynchronous process/sentinel fixture |
| 5. Child status 130 is non-retriable | 1 | Single-attempt runtime fixture |
| 6. Ordinary nonzero Codex failure still retries | 1 | Retry schedule and diagnostic fixture |
| 7. Verified Claude interrupt remains non-retriable | 1, 2 | Exact-marker backend fixtures |
| 8. Incidental Claude vocabulary is harmless | 1, 2 | Prose transcript fixtures |
| 9. Current-attempt log isolation | 1 | Preloaded/truncated and appended-log fixtures |
| 10. Existing suites remain green | 1, 2 | Full project quality gate at each boundary |

## Completion State

The milestone is complete only when both pushed slice commits are visible on
`origin/main`, `ralph-xyh` is closed with test evidence, the working tree is
clean, and every required behavior in the traceability table is automated and
passing.
