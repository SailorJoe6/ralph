# Ralph Developer Guide

This guide is for contributors working on Ralph itself.

**Prerequisites**
- Bash and standard Unix utilities (`mkdir`, `cat`, `sed`, `awk`).
- Git.
- Optional: Claude CLI or Codex CLI for running `ralph`, `ralph init`, and `ralph upgrade`.
- Optional: Docker or Podman if you plan to test container execution.
- Optional: beads CLI (`bd`) if you use beads-based prompts.

**Local Workflow**
- Run `ralph --help`, `ralph start --help`, `ralph init --help`, and `ralph upgrade --help` to validate CLI usage.
- Update the bundled skill templates under `skills/default/<phase>/SKILL.md` and `skills/beads/<phase>/SKILL.md` when changing workflow guidance.
- Keep documentation in `docs/` synchronized with any behavior changes in `ralph`, `ralph init`, or `ralph upgrade`.

**Testing Expectations**
- Nine automated shell suites live in `tests/`. Run all of them plus the
  CLI help smokes as the full project quality gate after any runtime change.
- Expect exactly one red suite: `test_update_check.sh` fails on macOS for a
  pre-existing reason (`ralph-hr2`). Before blaming new work for any suite
  failure, confirm it against a clean tree — `git stash`, re-run, `git stash pop`.
- The gate, suite by suite:
- Run `ralph --help`, `ralph start --help`, `ralph init --help`, and `ralph upgrade --help`.
- Run `bash tests/test_cli_dispatch.sh` to validate command dispatch behavior.
- Run `bash tests/test_config_precedence.sh` to validate config precedence and project-path resolution.
- Run `bash tests/test_runtime_root_enforcement.sh` to validate V2 runtime `.ralph` root enforcement diagnostics.
- Run `bash tests/test_phase8_runtime_validation.sh` to validate runtime behaviors covered by Phase 8 (missing prompt guidance, unattended logging, freestyle normalization, resume-first-pass semantics, and container workdir defaults/overrides) plus interrupt classification at the main-pass and handoff boundaries. This suite takes a few minutes: several cases exercise the four-attempt retry schedule, and three deliver a real SIGINT to a live Ralph process (one during a main pass, one per backend during unattended handoff). Those SIGINT cases launch Ralph under `set -m` on purpose — a background child of a non-interactive shell inherits `SIGINT` as *ignored*, and `trap ... INT` cannot override an inherited `SIG_IGN`, so without job control the signal is silently discarded. Each is watchdog-bounded, so a swallowed signal fails with a diagnosis instead of hanging. The handoff SIGINT cases assert on *promptness* (how many ticks the agent logged before Ralph exited), not just exit status: a deferred trap still exits 130 eventually, so status alone cannot tell a fixed runtime from a broken one.
- Prove a new assertion can fail before trusting it. Add the test, then run it
  against the pre-fix runtime — `git worktree add /tmp/prefix HEAD --detach` — and
  confirm it goes red. Three rounds of interrupt-classification defects lived
  inside green fixtures that asserted the behavior they found rather than the
  behavior specified; each was caught only by mutation. Corollary: when a defect's
  symptom is "eventually correct", assert on the mechanism (timing, sentinels, log
  windows), because exit status passes either way.
- Coverage gap to know about: no suite exercises interrupt forwarding with a **real** container runtime. Ralph's signal forwarding cannot cross a container PID namespace, so an interrupted containerized agent is orphaned and keeps running (`ralph-rop`). A fake `docker` shim cannot surface this; reproducing it needs a live container.
- Run `bash tests/test_init_v2.sh` to validate deterministic V2 `ralph init` behavior.
- Run `bash tests/test_upgrade_v2.sh` to validate deterministic V2 `ralph upgrade` migration behavior and safety constraints.
- Run `bash tests/test_install_v2.sh` to validate V2 global install behavior and idempotency.
- Run `bash tests/test_diagnostic_retry.sh` to validate unattended mode diagnostic capture, retry-with-backoff behavior, the `classify_agent_outcome` decision order, and `codex_session_id_from_log` (this suite extracts the real helpers out of `start` with `awk`, so renaming `claude_interrupt_marker_present`, `classify_agent_outcome`, or `codex_session_id_from_log` there will fail the extraction check on purpose).
- Run `bash tests/test_update_check.sh` to validate cached startup update checks, guarded prompts, and fast-forward-only restart behavior. Known issue: the "accepted update confirmation" assertion fails on macOS because the BSD `script` fallback does not forward piped stdin to the child's TTY read (tracked in beads as `ralph-hr2`).
- If you have the CLIs installed, run a smoke test with `ralph` in a sandbox project.
- Optional: run `shellcheck ralph start init upgrade install` if you have ShellCheck installed.
