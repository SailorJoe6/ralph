
---

Pass 1 (attempt 1):
Session complete and pushed. Here's the status.

## What I did

**Task chosen:** Slice 1 of the Reliable Interrupt Classification plan — the root-cause fix for the reported bug where a successful unattended Codex pass was killed with exit 130.

**Audit first.** The plan referenced an implementation bead `ralph-xyh` that was never created in beads, and the runtime still had the original broad scanners at `start:455-475`, so Slice 1 was entirely unimplemented. Baseline was green (5 suites) before I touched anything.

**The fix** (`start`, commit `bdfe670`):
- Replaced `interrupt_detected_in_error_log` / `interrupt_detected_in_output_log` with `claude_interrupt_marker_present` (exact whole line `task interrupted`) and `classify_agent_outcome`, which decides **status-first**: 130 → interrupt, 0 → success (no text can override it), nonzero *Claude only* → exact marker, else → existing retry policy. Codex has no text fallback at all.
- Fixed the log window: `ERROR_LOG` is truncated per attempt, so its window now starts at byte 0 instead of a stale pre-truncation offset that could hide the current attempt's stderr from the diagnostic block.
- Interrupt messages now name the authoritative source.

## Evidence

- `tests/test_diagnostic_retry.sh` — 41 passed, 0 failed. New Test 7 `awk`-extracts the real helpers out of `start`, so the assertions can't drift from shipped code.
- `tests/test_phase8_runtime_validation.sh` — PASS with five new runtime cases (Codex false-positive transcript incl. a Git diff of `ERROR_LOG.md` reaching handoff and the next pass; backend-aware Claude classification; Codex no-fallback; stale-larger-log isolation).
- **Falsification check:** ran the new suite against `git show HEAD:start` with assertions softened — **14 distinct assertions fail pre-fix, all pass post-fix**. One log-window assertion initially passed pre-fix vacuously (the failure summary leaks the marker via an unwindowed `tail -20`), so I retargeted it at the extracted DIAGNOSTIC block.
- Full gate: 4/4 CLI help smokes exit 0; 8/9 shell suites pass. `test_update_check.sh` fails identically at `HEAD` with the runtime stashed — the pre-existing macOS BSD `script` stdin defect already tracked as `ralph-hr2`, unrelated to this work. ShellCheck is not installed; recorded rather than adding a dependency.

Docs updated in `docs/interrupts.md` (decision table + backend differences), `docs/logging.md` (log-window table, "logs are diagnostic data" section, retry rules), and `DEVELOPERS.md`.

## Beads and plan

`ralph-b6h` closed with the evidence above. `ralph-6u8` created for Slice 2 and made dependent on it. The plan now carries a Status section, per-gap open/closed marks, a Slice 1 results section with reproduction commands, and a traceability table with status per requirement. I also noted the bead-ID correction in the plan since `ralph-xyh` never existed.

Pushed: `main` is up to date with `origin/main`, working tree clean, no stashes. Note `bd sync` doesn't exist in this beads version (that's the open `ralph-605`); no Dolt remote is configured, so beads is local-only by design here.

## Next task

`ralph-6u8` — Slice 2. The remaining spec gap is the interactive Codex handoff branch at `start:953`, which still runs a broad `grep -q "task interrupted"` over appended handoff stderr. Worth flagging one correction to the plan's own audit, which I recorded in the doc: the plan said the *unattended* handoff has this scan, but the unattended branch has none — the defect is in the interactive branch.

--- Ralph interrupted by Codex/Claude output. Exiting with status 130. ---

---

Pass 1 (attempt 1):
Execution error
--- Ralph interrupted by Ctrl+C (SIGINT). Exiting with status 130. ---

---

Pass 1 (attempt 1):
No Dolt remote is configured, so beads state lives in the local Dolt history plus the exported `.beads/issues.jsonl` (which is gitignored by project choice). No plan-related issues remain open — the 5 remaining are unrelated to this spec.

Per my instructions I completed one primary task and should stop here rather than proceed to archiving the plan. Both slices are now done, which means archiving is the next session's task.

## Status

**Task chosen:** Slice 2 of the reliable-interrupt-classification spec — the last remaining specification gap. Committed as `4a4764f`, pushed to `origin/main`, working tree clean.

**What I found:** Slice 2 existed as uncommitted work in progress. Auditing it surfaced two defects.

**Defect A — a real runtime bug (`ralph-daa`), not in the plan.** `run_noninteractive_cmd` resolved its signal target via `ps -o pgid=` whenever `setsid` is missing — always the case on macOS. A plain background child shares Ralph's process group, so the target `-$pgid` was **Ralph's own group**: the trap's `kill -INT/-TERM/-KILL` signaled Ralph itself, SIGKILLing it before it could report. Measured before the fix: **exit 137, no console message, no `EXECUTION_LOG` conclusion** — a direct violation of spec requirement 5. Fixed by launching under job control, never signaling a group equal to Ralph's own, and escalating only while the agent is alive.

**Defect B — the new test hung forever.** A background child of a non-interactive shell inherits `SIGINT = SIG_IGN`, and `trap ... INT` *cannot* override an inherited `SIG_IGN`. The test's `kill -INT` was a silent no-op; I observed it run 8+ minutes and 20 callback passes before killing it. Fixed with `set -m` plus a watchdog so a swallowed signal now fails with a diagnosis instead of hanging.

**Slice 2 proper:** `finish_handoff` now applies `classify_agent_outcome` to every handoff invocation (Codex/Claude × host/container × interactive/unattended), deleting the standalone text scan. Two supporting fixes were required: the unattended handoff was swallowing its exit status in `|| echo "Warning..."` so no classification was possible, and output raised inside that block was being captured into `ERROR_LOG` instead of reaching the terminal (now routed through a saved console stderr on fd 9).

**Evidence:**
- `test_phase8_runtime_validation.sh` **PASS** with 6 new cases (3a-6…3a-11)
- 8/9 suites pass; `test_update_check.sh` fails **identically at HEAD with my changes stashed** — pre-existing `ralph-hr2`, verified unrelated
- All four CLI help smokes exit 0; ShellCheck not installed (recorded, not added)
- **Falsification:** run against a worktree at `b0f5833` with assertions made non-fatal → **17 distinct assertions fail pre-fix, all pass after**
- Verified `MAX_ATTEMPTS=4` and the backoff schedule are untouched

**Docs:** `docs/interrupts.md` gained the handoff decision table, an interrupt-skips matrix, and a signal-forwarding/process-group section; `docs/logging.md` gained per-branch handoff log windows; `DEVELOPERS.md` documents the suite's runtime and the `set -m` requirement.

Beads `ralph-6u8` and `ralph-daa` are closed with evidence; the execution plan records Slice 2 results and all 10 traceability rows are now DONE.

**One caveat worth flagging:** `bd dolt push` has no remote configured, so beads state persists only in local Dolt plus the gitignored `.beads/issues.jsonl`. It survives locally but won't reach another machine.

**Next session:** both slices are complete and documented, so archiving `SPECIFICATION.md`, `EXECUTION_PLAN.md`, and `EXECUTION_LOG.md` into `.ralph/plans/archive/` is the remaining step.

----------------
Running handoff...
## Status

The reliable-interrupt-classification cycle is **complete**. Both slices are implemented, documented, tested, and pushed; all three implementation beads are closed. No code work remains on this spec — only the archive move.

Handoff-specific work this pass: recorded the milestone's completion state and load-bearing invariants in `EXECUTION_PLAN.md`, created `ralph-aud` for the archive step, annotated two pre-existing beads that a new programmer would otherwise misread, and repaired `DEVELOPERS.md`, whose test paths were all stale from the V1→V2 layout move.

Working tree clean, `main` up to date with `origin/main` at `2f9bc20`.

## Evidence

| Claim | Artifact |
|---|---|
| Cycle complete and pushed | `git log`: Slice 1 `bdfe670`, Slice 2 `4a4764f`, handoff docs `2f9bc20`; `git status --short --branch` → `## main...origin/main` |
| Interrupt behavior covered | `bash tests/test_phase8_runtime_validation.sh` → `PASS` (cases 3a-1…3a-11) |
| Tests are meaningful, not tautological | Falsification against a `git worktree` at `b0f5833` with assertions made non-fatal: **17 distinct assertions fail pre-fix, all pass after** |
| One tolerated red suite, unrelated | `bash tests/test_update_check.sh` → exit 1 at `accepted update confirmation`; **fails identically at HEAD with the runtime stashed** (`git stash` / `git stash pop`) — pre-existing `ralph-hr2` |
| Rest of gate green | 8/9 suites PASS; all four `ralph … --help` smokes exit 0; `bash -n start` clean; ShellCheck not installed (recorded, not added) |
| `DEVELOPERS.md` paths were broken | `ls -d ralph/tests` → `Not a directory` (`ralph` is a file); `ls tests/*.sh | wc -l` → `9`, contradicting the file's "There are no automated tests in this repository" |
| `ralph-699` implemented but undocumented | `start:27,316-319,735,781` present; `grep -rn PASSTHROUGH docs/ README.md` → no matches |

## Next Step

Work `ralph-aud`: create `.ralph/plans/archive/reliable-interrupt-classification/`, move `SPECIFICATION.md`, `EXECUTION_PLAN.md`, and `.ralph/logs/EXECUTION_LOG.md` into it (matching the existing `unattended-diagnostic-retry/` three-file layout), add the row to `.ralph/plans/archive/README.md`, then commit and push.

This is not merely tidiness: `ralph` picks its phase from which planning docs exist, so until those files move, every run re-enters the execute phase on a finished cycle.

## Beads Update

| Issue | Action |
|---|---|
| `ralph-6u8` | **Closed** — Slice 2 delivered in `4a4764f`, with the test/falsification evidence in the close reason |
| `ralph-daa` | **Closed** — created and fixed this session; the process-group defect found while writing the real-SIGINT test |
| `ralph-aud` | **Created (P2, chore)** — the archive move, with full steps, acceptance criteria, and why phase selection depends on it |
| `ralph-699` | **Notes added** — its description reads past-tense and commit `9907475` claims "Closes ralph-699", but it is correctly still open: zero `docs/` coverage and only one thin assertion. Notes list the exact code locations and what remains |
| `ralph-hr2` | **Notes added** — re-verified still failing, plus the stash-differential method proving it is not caused by this cycle's work |

Unrelated and untouched: `ralph-605`, `ralph-azu`, `ralph-fiq`.

One caveat to carry forward: `bd dolt push` has no remote configured, and `.beads/` is gitignored, so beads state lives only in local Dolt plus `.beads/issues.jsonl` on this machine. If the next programmer works elsewhere, the issues won't travel with the repo.

Ready to hand off — awaiting further instructions.

---

Pass 2 (attempt 1):
Done and pushed. Status:

## Task completed: `ralph-5fg` — interactive handoff `EXECUTION_LOG` window offset

**What I chose and why.** The plan asserted the milestone was COMPLETE with only archiving left. Auditing the shipped code against the spec instead of against the plan found spec requirement 4 ("log-window handling must be internally consistent") still violated at the two *interactive* handoff call sites, which passed a hardcoded `EXECUTION_LOG` offset of `0`. Since that file is append-only and survives across runs, `0` means "scan the whole history" — so a bare `task interrupted` line left by any earlier unattended run made a later interactive Claude handoff failure (status 7) exit 130 as a "verified Claude interrupt", skipping the callback and the next pass.

**Evidence.**
- Falsified against a pre-fix `git worktree` at HEAD: `expected: 1, actual: 130`. Helper-level repro: `classify_agent_outcome 7 ... 0` → `interrupt-marker`; with the captured offset → `failure`.
- New runtime case 3a-12 in `tests/test_phase8_runtime_validation.sh` (Claude + Codex + a `HANDOFF_EXIT=130` positive control) passes on the fixed tree, fails on the pre-fix tree.
- Three mutation checks; the fixture guard now reads only `head -c "$SEED_SIZE"` because the whole-file version was tautological — Ralph's own failure summary quotes `ERROR_LOG`, which legitimately contains the marker.
- Gate: 4/4 help smokes, `bash -n` clean, 8/9 suites pass. `test_update_check.sh` fails pre-existing — confirmed by stashing all five files and re-running (`ralph-hr2`, BSD `script` stdin on macOS). shellcheck is not installed; recorded rather than added as a dependency, per the plan.

**Also fixed:** two documentation defects found while verifying. `docs/interrupts.md` claimed interactive Ctrl+C behavior depends on the agent's exit status; measured with real group SIGINT, Ralph exits 130 in all three variants because a terminal signals the whole foreground process group. And my own first rewrite overstated marker parity for interactive runs — the interactive main pass never calls `classify_agent_outcome`, and the Claude marker row is unreachable in an interactive handoff.

**Files:** `start` (3 edits), `tests/test_phase8_runtime_validation.sh` (+118), `docs/interrupts.md`, `docs/logging.md`, `.ralph/plans/EXECUTION_PLAN.md`. Commit `3fecf10`, pushed; `git status` shows `## main...origin/main` clean. `ralph-5fg` closed with the evidence; invariant recorded via `bd remember`.

**Two things for you to know.**
1. I did **not** archive the cycle (`ralph-aud`, still ready). You asked for one task, and archiving on the plan's own claim is exactly what would have hidden this bug. The plan's "Next Action: Archive" section now opens with a warning that it already said "no implementation work remains" once and was wrong, and instructs the next session to re-audit against the spec first.
2. `bd dolt push` has no remote configured, and `.beads/` is gitignored — beads history is local-only. Not in scope here, but worth deciding on.

----------------
Running handoff...

---

Pass 1 (attempt 1):
Working tree clean, no stashes, `main` in sync with `origin/main`, no blocked issues.

## Status

**Task chosen this session:** the pre-archive code-vs-spec audit the execution plan demanded — and then fixing what it found, rather than archiving.

The plan claimed the milestone was COMPLETE with only the archive move left, but carried a self-warning that the same claim had been wrong once before. The audit found **four more shipped violations** of the spec's core principle ("log content is diagnostic data, not a trusted process-control channel"), each with a measured end-to-end repro against the shipped runtime *before* any code changed.

**Fixed and shipped (commit `27dd7ea`, pushed):**

- **`ralph-by0` (P0)** — `claude_interrupt_marker_present` matched `^[[:space:]]*task interrupted...`. A Git diff *context* line starts with a single space, so a diff of `ERROR_LOG.md` quoting the marker turned a retriable Claude failure into a non-retriable exit 130 after 1 attempt, silently deleting the 4-attempt retry policy. Now column-0 only. Measured: `exit 130 / 1 attempt` → `exit 1 / 4 attempts`, 0 exit-130 messages.
- **`ralph-4i0` (P1)** — the Codex handoff session id came from `awk 'END { print id }'` over the whole `ERROR_LOG`, i.e. the last match anywhere. New `codex_session_id_from_log` takes the first column-0 header with an id-shaped value. Measured: `exec resume 9999-STALE-HIJACK` → `exec resume 1111-REAL-SESSION`; with the strengthened fixture the pre-fix runtime resumed `prose-hijack-session in passing` — an id scraped from an English sentence.

Both fixes were falsified in a detached pre-fix worktree (every new assertion fails there with the correct diagnosis). Notably, **two existing fixtures and one unit assertion had encoded the by0 defect** by asserting indented markers exit 130 — the green suite was evidence about the fixtures, not the spec.

**Quality gate:** `test_diagnostic_retry.sh` 56 passed / 0 failed (was 41); `test_phase8_runtime_validation.sh` PASS; 8 of 9 suites green. `test_update_check.sh` fails identically with all changes stashed — pre-existing macOS BSD `script` defect (`ralph-hr2`).

**Docs:** `docs/interrupts.md` (decision-table row 4, Claude backend bullet, new Codex session-id anchoring paragraph, handoff table), `docs/logging.md`, `DEVELOPERS.md` (extraction-guard note for the new helper).

**Deliberately out of scope, filed with measured repros:** `ralph-5k8` (`capture_diagnostic` appends its dump into the `EXECUTION_LOG` window it then reads — the "last 20 lines from this pass" showed only the dump, never the real stdout) and `ralph-dsr` (`print_failure_summary` ignores offsets and tails the whole `ERROR_LOG` — a handoff failure printed main-pass noise and the real error appeared zero times).

**Not done, on purpose:** `ralph-aud` (archive the cycle) is now unblocked but I did not archive. Two audits in a row found shipped violations, and the plan now records the known-unproven cells for the next one: the container branch has no classification coverage at any boundary, and there is no real-SIGINT coverage at the handoff boundary. I also left alone a subagent claim that the interactive Ctrl+C model in the docs is backwards — it contradicts a measurement already recorded in the plan, and needs its own cycle rather than a drive-by edit.

Awaiting further instructions.

----------------
Running handoff...
Ready to hand off.

## Status

Handoff-ready. Working tree clean, `main` at `f7632a0`, in sync with `origin/main`.

Two commits this cycle: `27dd7ea` (the `ralph-by0` / `ralph-4i0` fixes) and `f7632a0` (handoff doc + spec updates). Both pushed.

The cycle is **not** archivable. `ralph-aud` blocks on a new audit bead, `ralph-l6v`, because the plan's completion table has now been true-and-wrong twice. Three things the next programmer needed and did not have: the audit method existed only in the plan's prose with no bead to claim; `ralph-aud`'s own description still asserted "there is NO code work left in this cycle"; and the `start` line references in `ralph-5k8` / `ralph-dsr` had drifted ~44 lines when `27dd7ea` landed. All three are fixed.

## Evidence (file/line, log name, command output, or other artifact)

- `bash tests/test_diagnostic_retry.sh` → `Results: 56 passed, 0 failed` (was 41 before this cycle's Test 7 rows and Test 8).
- `bash tests/test_phase8_runtime_validation.sh` → `PASS`.
- `bash -n start tests/test_diagnostic_retry.sh tests/test_phase8_runtime_validation.sh` → clean.
- `git status --short --branch` → `## main...origin/main`, no modified files, no stashes.
- `bd blocked` → one entry: `ralph-aud` blocked by `[ralph-l6v]`. `bd ready` → `ralph-l6v` at P1, top of the list.
- Container coverage gap confirmed, not assumed: `tests/test_phase8_runtime_validation.sh:1617` and `:1623` are the only `--container` invocations in the suite, and both test workdir defaults/overrides — no classification assertions.
- Line anchors re-derived for the two open bugs: `capture_diagnostic` at `start:621`, error dump `start:664-666`, output window `start:671-673`, group append `start:682`; `print_failure_summary` at `start:685-725` with the offset-free tails at `start:710` and `start:713`; handoff call site `start:767` via `finish_handoff` at `start:744`, whose callers at `start:1089`, `:1127`, `:1156` already pass the offsets it needs.
- `f7632a0` is docs-only (`git diff --stat` → 2 files, plan + spec), so no suite re-run was required beyond the syntax check.

## Next Step

`ralph-l6v` — the third pre-archive audit. Highest-yield starting point is the two known-unproven branches: the container invocation path has no interrupt-classification coverage at any boundary (a container has its own PID namespace, so process-group signal forwarding and the observed child status are not the native case), and real-SIGINT coverage exists only for the main pass (case 3a-11), leaving spec requirement 5 unproven at the handoff boundary.

The bar, set by the two prior rounds: a measured end-to-end repro against the shipped runtime *before* any code changes. Code reading alone found none of the four defects; an adversarial fake agent running the real `start` found all of them.

## Beads Update

| Issue | Change |
|---|---|
| `ralph-by0` (P0) | **Closed.** Reason records the measured repro (exit 130/1 attempt → exit 1/4 attempts), the rejected alternative, the two fixtures that had encoded the defect, and the falsification result. |
| `ralph-4i0` (P1) | **Closed.** Reason records `exec resume 9999-STALE-HIJACK` → `exec resume 1111-REAL-SESSION` and the pre-fix runtime resuming an id scraped from prose. |
| `ralph-l6v` (P1) | **Created.** Owns the audit method, the branch matrix, both unproven cells with file/line anchors, the evidence bar, and the rejected approaches. Now blocks `ralph-aud`. |
| `ralph-aud` (P2) | Description corrected — dropped the false "NO code work left" claim; notes field records that it has blocked on three separate rounds of post-completion findings. Now blocked by `ralph-l6v`. |
| `ralph-5k8` (P2) | Line refs refreshed to current anchors; added fix direction (capture the tail before opening `>>`, or build the block in a temp file — the offsets are already correct, the write ordering is not), the harness to use, and a warning about the tautological-guard trap. |
| `ralph-dsr` (P2) | Line refs refreshed; added fix direction (thread the offsets the callers already hold; an empty window is the *correct* answer for the interactive Claude handoff and should say so) and case 3a-12 as the closest model. |

Plan and spec changes, kept non-duplicative: `SPECIFICATION.md` verification requirements now state that each requirement must be proven in the branch it is claimed for (backend × mode × boundary × host) — the gap that allowed all three rounds of misses. `EXECUTION_PLAN.md`'s Next Action section was cut from ~60 lines to ~25 by delegating the method and gap detail to `ralph-l6v`, and now records the one open question that would otherwise be re-discovered: whether `docs/interrupts.md` has the interactive Ctrl+C model right (shipped text matches a measurement, a reviewer disagrees, an intermediate rewrite already got it wrong — needs a measurement and its own cycle).

Awaiting further instructions.

---

Pass 2 (attempt 1):
Session complete and pushed. `ralph-aud` (the archive) is now unblocked — the next session's work.

## What I did

**Objective chosen:** `ralph-l6v`, the third pre-archive audit that gated `ralph-aud`. It was the only P1 ready item and the plan named it as the blocker.

**Defect found and fixed — `ralph-5w6` (P1).** The unattended handoff invoked the agent directly, while the main pass and interactive Codex handoff both go through `run_noninteractive_cmd`. Bash defers a trap handler until the running foreground child returns, so a SIGINT delivered to Ralph's pid during handoff was never forwarded, and Ralph's exit waited out the agent's whole remaining runtime.

Measured before any code change, identical stimulus (`kill -INT <ralph-pid>`, fake agent traps INT but otherwise runs 100×0.1s ticks):

| SIGINT during | exit | latency | forwarded | agent ticks |
|---|---|---|---|---|
| main pass | 130 | 0s | YES | 4 |
| handoff (before) | 130 | **12s** | **NO** | **100** |
| handoff (after) | 130 | 1s | YES | 4 |

Why nobody hit it: signalling the process *group* — what a terminal Ctrl+C does — gave `0s / YES / 3 ticks`. Only signalling Ralph's pid alone exposes it. Falsified three ways against a pre-fix `git worktree`.

**Second finding — `ralph-rop` (P2, accepted gap).** With a real alpine container, 2/2 runs showed Ralph exiting 130 correctly (source named, no handoff, no callback) while the in-container agent stayed alive and advanced 5→24 ticks two seconds after Ralph exited. Signals don't cross a PID namespace. Spec requirement 5 constrains Ralph's own behavior only, so this is filed and documented rather than silently dropped.

**Coverage:** new runtime case 3a-13 for `--codex` and `--claude`. It asserts on *promptness* (ticks at exit < 40 of 100), not just exit status — a deferred trap still exits 130 eventually, so every status assertion passed against the broken runtime.

**Audit output:** a 13-row branch × requirement matrix in the plan, every cell citing an artifact or declared a gap. The container classification cells came back clean under an 8-case adversarial sweep. Two gaps stated explicitly: `ralph-rop`, and container/interactive (needs a real TTY).

**Gate:** 4 CLI help smokes exit 0; 8 of 9 suites PASS. `test_update_check.sh` fails identically with the changes stashed — pre-existing `ralph-hr2`. ShellCheck isn't installed; recorded rather than added as a dependency.

**Docs:** `docs/interrupts.md` (launcher rationale, why the interactive handoffs differ, the container accepted gap), `docs/logging.md`, `DEVELOPERS.md` (three real-SIGINT cases, the promptness rationale, the real-container gap).

**Beads:** `ralph-l6v` and `ralph-5w6` closed with evidence; `ralph-rop` open. Pushed as `5c4e74a`; `git status` shows `## main...origin/main`.

One thing to flag: `bd sync` no longer exists as a subcommand, and `bd dolt push` printed a remote-URL help message rather than pushing — no Dolt remote appears to be configured. The beads state is committed to git via `.beads/issues.jsonl` (29 issues exported on commit), so nothing is stranded, but the CLAUDE.md close protocol references a command that's gone.

----------------
Running handoff...
Ready to hand off.

## Status

The reliable-interrupt-classification cycle has no implementation work left. All planning-doc loose ends are now carried in beads, so nothing is lost when `ralph-aud` archives the docs.

- `ralph-l6v` (third pre-archive audit) and `ralph-5w6` (P1, SIGINT not forwarded during unattended handoff) closed with evidence.
- `ralph-7fi` filed for the plan's one unresolved question — whether `docs/interrupts.md` describes interactive Ctrl+C correctly. It carries all three positions on record, notes which two were already wrong, and specifies the pty-based method, since both wrong answers came from reasoning about bash semantics rather than measuring.
- `ralph-rop` rewritten with a full rebuild recipe: its `/tmp` scaffold is gone, and the plan's dead `/tmp/aud_l6v/*` pointers are replaced with the three probe traps that cost real time.
- Containerized-agent orphaning added to the spec's Non-Goals — previously implicit, and the spec's own branch clause requires unproven cells be stated as accepted gaps.
- `ralph-dsr`'s cited line numbers had drifted (start:1089/1127/1156 → 1096/1134/1163); corrected in notes with a "re-grep rather than trust" warning.
- `DEVELOPERS.md` gained the mutation-testing rule: prove a new assertion can fail against a pre-fix worktree before trusting it.

## Evidence (file/line, log name, command output, or other artifact)

| Claim | Artifact |
|---|---|
| Handoff SIGINT is forwarded and prompt | `tests/test_phase8_runtime_validation.sh:1031` case 3a-13, both backends; re-run after the doc edits → `EXIT=0`, `test_phase8_runtime_validation.sh: PASS` |
| Fix is in the runtime | `start` unattended-handoff block, both backends routed through `run_noninteractive_cmd`; commit `5c4e74a` |
| Pre-fix defect measured | `130 / 12s / NOT forwarded / 100 ticks` vs main pass `130 / 0s / forwarded / 4`; after fix `130 / 1s / forwarded / 4` |
| Assertion is load-bearing | Soft-failing the forwarding and message assertions against `git worktree add /tmp/prefix_5w6 HEAD --detach` still failed on the tick bound (100 of 100) |
| Container orphan | 2/2 real-alpine runs: `ralph_exit=130 ticks_at_exit=5 ticks_2s_later=24 still_alive=YES` |
| `ralph-dsr` line drift | `grep -n finish_handoff start` → 1096, 1134, 1163 |
| Beads content persisted | `bd show ralph-rop \| grep -c "REPRODUCTION RECIPE"` → 1; same check passed for `ralph-dsr`, `ralph-aud`, `ralph-7fi` |
| Pushed | `5c4e74a..6b281c0 main -> main`; `git status --short --branch` → `## main...origin/main`; no stashes |

## Next Step

`ralph-aud` — archive the cycle. It is the only unblocked cycle work and its description now holds the four `git mv` steps plus the list of what deliberately survives the archive. It matters beyond tidiness: Ralph picks its workflow phase from which planning docs exist, so every `ralph` run re-enters the execute phase on a finished cycle until those files move.

Two things worth your attention that I did not act on:

1. **`.beads/` is gitignored** (`.gitignore:21`, since commit `a5dc861`), and the `beads-sync` branch is at `bd1c004` from 2026-02-23 — five months stale. Every `bd` write logs `auto-export: git add failed`, and `bd stats` re-imports "into empty database" each invocation, which silently reverted one of my closes until I re-ran it. A new programmer cloning this repo gets **no beads issues at all** — which would lose this entire handoff. Worth deciding before the next session.
2. **`bd sync` no longer exists** as a subcommand, and `bd dolt push` prints remote-URL help rather than pushing (`bd doctor`: "No remotes configured"). `CLAUDE.md`'s mandatory close protocol and `AGENTS.md` both still reference it; `ralph-605` covers the AGENTS.md half.

## Beads Update

| ID | Change |
|---|---|
| `ralph-l6v` | CLOSED — 13-row branch × requirement matrix delivered; container cells proven by an 8-case sweep; handoff real-SIGINT gap closed |
| `ralph-5w6` | CLOSED — fixed, tested by case 3a-13, falsified three ways against a pre-fix worktree |
| `ralph-7fi` | CREATED (P2, task, `discovered-from: ralph-6u8`) — interactive Ctrl+C doc-correctness question |
| `ralph-rop` | UPDATED — full rebuild recipe, spec relationship, fix direction, doc-cleanup step in acceptance |
| `ralph-aud` | UPDATED — accurate audit history; lists `ralph-rop`/`ralph-5k8`/`ralph-dsr`/`ralph-7fi` as surviving the archive; points at the two sections a future change must read |
| `ralph-dsr` | UPDATED — stale line refs corrected in notes |

30 issues total, 10 open, 0 blocked, 0 in progress.

---

Pass 3 (attempt 1):
Pushed and clean: `## main...origin/main`, no stashes, `6b281c0..78421aa`.

## Status

The plan was finished, so my one task was the archive (`ralph-aud`) — but I verified that claim before acting on it rather than trusting the plan, because each of the three prior audits in this cycle found a shipped defect after the plan said it was done.

**Evidence gathered**

- **Quality gate** at a clean tree: 4/4 CLI help smokes exit 0; 8 of 9 suites PASS, including `test_phase8_runtime_validation.sh` and `test_diagnostic_retry.sh`. `test_update_check.sh` fails only at `Assertion failed: accepted update confirmation` — the pre-existing macOS `ralph-hr2`. The tree was clean at `6b281c0`, so no local change can be implicated.
- **All 7 runtime invariants CONFIRMED** in `start`, verified twice independently (once by me, once by a subagent, reaching identical citations): Codex has no text fallback (`start:597`), status precedes text (`start:587-595`), the Claude marker is an exact column-0 whole line (`start:531`), no call site passes a literal 0 `EXECUTION_LOG` offset (all four use `wc -c`), the session id is column-0 anchored (`start:555-566`), every unattended handoff goes through the forwarding launcher (`start:1076-1091`), and forwarding never targets Ralph's own pgid (`start:487-489`).
- **All 4 documentation requirements COVERED** with citations in `docs/interrupts.md` and `docs/logging.md`, plus the handoff-boundary model and the `ralph-rop` accepted gap.

**Archive landed** at `78421aa`: three files in `.ralph/plans/archive/reliable-interrupt-classification/`, README row dated 2026-07-27. One wrinkle worth noting for next time — `.ralph/logs/` is gitignored, so `EXECUTION_LOG.md` needed `mv` + explicit `git add` rather than `git mv`; I recorded that in the bead. Confirmed the operational payoff: `ralph` now falls through to free-form interactive mode instead of re-entering execute on a finished cycle.

**Beads:** closed `ralph-aud`; closed `ralph-azu` as stale (commit `a5d0ef8` fixed it in April — the suite passes now). Filed four issues, none blocking the archive: `ralph-lm8` (P2 — `.beads/` is gitignored, so a **fresh clone gets zero issues**; the tracker exists only in this working copy), `ralph-ay7` (P3 — `docs/containers.md` never mentions the interrupt orphan gap), `ralph-mt8` (P3 — session-id scan is first-*valid*-match, contradicting its own comment; low risk since column-0 anchoring holds).

Of the 11 remaining open issues, `ralph-lm8` is the one I'd flag for your attention — it's a durability risk to the whole tracker, not a code defect.
