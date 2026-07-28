# Reliable Interrupt Classification for Codex and Claude

## Problem

Ralph can incorrectly terminate a successful unattended Codex pass with exit
status 130 and report:

```text
--- Ralph interrupted by Codex/Claude stderr. Exiting with status 130. ---
```

The observed failure was not an interruption. Codex completed its work, emitted
a final answer and `task_complete`, pushed the intended Git commits, published
beads, and exited successfully. Ralph subsequently classified ordinary text in
Codex's stderr transcript as SIGINT.

This false classification stops the Ralph loop before handoff and the next pass,
even though the completed pass succeeded and no user or process interrupt
occurred.

## Current System

### Ralph process handling

In unattended mode, Ralph launches Codex or Claude through
`run_noninteractive_cmd`. Ralph installs a SIGINT trap around the child process,
forwards a real interrupt to the child process group, and exits with status 130.
The child process status therefore already provides an authoritative signal for
an interrupt delivered through Ralph.

After each unattended pass, Ralph also scans newly captured stderr and execution
output for interrupt-like text. The stderr matcher currently accepts any of:

```text
task interrupted
interrupted
sigint
signal 2
```

This scan runs before Ralph accepts a successful child status.

### Codex output behavior

Codex writes a detailed human-readable transcript to stderr in non-interactive
mode. That transcript can contain:

- model commentary;
- commands and their output;
- Git diffs;
- documentation and source code;
- historical log content;
- words that describe interruption behavior without reporting an interruption.

In the confirmed failure, Codex ran a Git diff that included
`.ralph/logs/ERROR_LOG.md`. The resulting stderr transcript contained ordinary
documentation sentences such as "the turn was previously interrupted." Ralph's
bare-word matcher treated that prose as a real SIGINT even though Codex returned
successfully.

The matching logic was originally introduced for unattended Claude interrupt
handling. Claude does not normally mirror arbitrary tool output into stderr in
the same way, which is why this false positive has only been observed with
Codex.

### Codex's real interruption behavior

Codex has its own Ctrl+C handling and structured terminal events. A genuine
interrupted turn is represented as an interrupted/aborted terminal state and a
non-successful process outcome. A completed rollout instead contains a final
answer and `task_complete`. Ralph must not infer a Codex interruption solely
from arbitrary transcript text.

## Required Behavior

### 1. Process outcomes are authoritative

Ralph must classify an interrupt when its own SIGINT trap fires or when the
child process terminates with status 130.

A Codex pass that returns status 0 must be treated as successful regardless of
words appearing in stderr or standard output. Successful Codex output must not
be reclassified as an interrupt by an unstructured text scan.

Non-interrupt nonzero exits must continue through the existing unattended
diagnostic and retry policy.

### 2. Interrupt detection must be backend-aware

Codex and Claude must not share a broad, unstructured stderr heuristic merely
because both are supported by the same execution loop.

For Codex:

- Use Ralph's received signal and child process status as the primary interrupt
  evidence.
- Do not treat arbitrary occurrences of `interrupted`, `sigint`, or `signal 2`
  in the Codex transcript as an interrupt.
- If any textual fallback remains, it must match a specific, verified Codex
  terminal marker rather than prose, source code, command output, or a Git diff.

For Claude:

- Preserve working unattended interrupt behavior.
- Any required textual fallback must be limited to exact, verified Claude
  interruption messages.
- The bare word `interrupted` must not be sufficient by itself.

### 3. Successful completion must be evaluated before heuristic text

The post-pass decision order must prevent a successful child outcome from being
overridden by unrelated log text.

The decision model must distinguish:

1. Ralph received a real SIGINT or the child exited 130: stop immediately with
   status 130 and do not retry.
2. The child completed successfully: continue to handoff and the next Ralph
   pass.
3. The child failed without an interrupt: capture diagnostics and apply the
   existing retry policy.
4. A backend requires a verified textual compatibility marker: evaluate only
   that backend's exact marker, without scanning arbitrary transcript prose.

### 4. Log-window handling must be internally consistent

Interrupt and failure inspection must operate on the output produced by the
current attempt only.

Ralph currently records byte offsets from existing logs while the pass may
truncate and overwrite those logs. The implementation must ensure that offsets
and redirection mode agree. It must not:

- scan stale content from a prior pass or handoff;
- skip current-pass evidence because an offset came from a larger overwritten
  file;
- interpret a self-referential diff of `ERROR_LOG.md` as control information.

Log content is diagnostic data, not a trusted process-control channel.

### 5. Real interrupts remain visible and non-retriable

For a genuine interrupt, Ralph must:

- stop the current pass without retrying;
- exit with status 130;
- print a clear console message identifying the authoritative source, such as
  Ralph SIGINT handling or child exit status 130;
- append the same conclusion to `EXECUTION_LOG.md` when available;
- avoid running handoff or callbacks after the interruption.

The change must not restore the former silent exit-0 behavior.

### 6. False-positive text must remain harmless

The following content in a successful Codex transcript must not stop Ralph:

- "previously interrupted";
- "the turn was interrupted" in documentation or test fixtures;
- the strings `SIGINT`, `signal 2`, or `task interrupted` inside source code,
  diffs, quoted logs, test data, or model commentary;
- a Git diff of `.ralph/logs/ERROR_LOG.md` containing any of those strings.

## Compatibility and Existing Behavior

- The existing four-attempt unattended retry policy and backoff delays remain
  unchanged for genuine non-interrupt failures.
- Existing diagnostic blocks and final failure summaries remain available.
- Interactive Ralph behavior remains unchanged except where required to keep
  real SIGINT reporting consistent.
- Handoff remains skipped after a real interrupt and continues after a
  successful pass.
- Both Codex and Claude remain supported.
- Existing configuration and command-line interfaces remain compatible; this
  change does not require new user configuration.

## Verification Requirements

Automated regression coverage must prove at least the following:

1. A successful Codex child with stderr containing the bare word
   `interrupted` continues normally.
2. A successful Codex child whose transcript contains `SIGINT`, `signal 2`, and
   `task interrupted` as quoted data continues normally.
3. A successful Codex child emitting a Git diff of an error log containing
   interrupt vocabulary continues to handoff or the next loop step.
4. A real SIGINT handled by Ralph exits 130 and is not retried.
5. A child process that exits 130 is not retried and is reported as an
   interrupt.
6. A normal nonzero Codex failure still produces diagnostics and uses the
   existing retry schedule.
7. Verified Claude interruption behavior remains non-retriable.
8. Ordinary Claude output containing incidental interruption vocabulary does
   not become a false positive.
9. Log truncation/append behavior and byte offsets isolate the current attempt.
10. The existing CLI, runtime validation, diagnostic retry, init, upgrade, and
    install test suites continue to pass.

Each requirement above must be proven in the branch it is claimed for, not
inferred from a sibling branch. The relevant branches are backend
(Codex/Claude) × mode (interactive/unattended) × boundary (main pass/handoff) ×
host (native/container). Coverage in one cell is not evidence about another:
every requirement-4 defect found in this cycle was already "covered" in a
different mode. Where a cell is left unproven, that must be stated as an accepted
gap rather than left implicit.

## Documentation Requirements

Update the interrupt and logging documentation to explain:

- which evidence Ralph treats as an authoritative interrupt;
- the backend-specific distinction between Codex and Claude;
- that arbitrary stderr text is diagnostic content and cannot by itself
  override a successful Codex exit;
- that real interrupts exit 130 and are never retried.

## Non-Goals

- Changing Codex source code or its Ctrl+C behavior.
- Changing Claude source code or CLI behavior.
- Suppressing Codex's verbose stderr transcript.
- Fixing the unrelated Codex model-cache warning about
  `supports_reasoning_summaries`.
- Changing unattended retry counts or backoff timings.
- Redesigning Ralph's complete logging system.
- Stopping an agent that runs **inside a container**. The interrupt requirements
  constrain Ralph's own behavior — stop, exit 130, report the source, skip
  handoff and callbacks. Signals do not cross a container PID namespace, so an
  interrupted containerized agent is orphaned and keeps working; that is a
  separate hazard, tracked as `ralph-rop`.
- Parsing historical Codex rollout JSONL as a normal runtime dependency.
- Modifying or rewriting the historical Robotics execution and error logs.

## Completion State

When this work is complete, a successful Codex pass cannot be terminated merely
because its transcript contains interruption-related words. Ralph exits 130 only
when it has authoritative evidence of a real interrupt, retains working Claude
interrupt handling, preserves existing failure retries and diagnostics, and
continues from successful execution into handoff and subsequent passes.
