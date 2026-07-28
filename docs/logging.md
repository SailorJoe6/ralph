# Logging

Ralph records error output consistently and logs full output in unattended mode.

**Log Files**
- `ERROR_LOG` captures stderr from the agent. It is overwritten on each main pass.  
- `EXECUTION_LOG` captures stdout (and prints some headers) in unattended mode and is appended to across passes so you can see how Ralph is progressing.

**Interactive Behavior**
- In interactive mode, stdout goes to the terminal.
- Stderr from the main pass is written to `ERROR_LOG` (overwriting the file).

**Unattended Behavior**
- In unattended mode, Ralph writes a pass header to `EXECUTION_LOG` and appends agent output.
- `ERROR_LOG` is overwritten per pass.  It's worth noting that codex outputs all of it's reasoning on stderr whenever it's in a non-interactive mode.  Claude has no similar capability.  

**Logs Are Diagnostic Data, Not Control Signals**

Because Codex mirrors its full transcript (commands, output, Git diffs, source,
quoted log files) onto stderr, log text cannot be trusted as process control.
Ralph classifies each unattended invocation from the child's exit status first:
a status-0 pass is successful regardless of anything in `ERROR_LOG` or
`EXECUTION_LOG`. Codex has no textual interrupt fallback at all; Claude keeps one
narrow compatibility case — an already-failed Claude invocation whose current
output contains a line that is exactly `task interrupted` starting at column 0.
Indented occurrences are excluded on purpose, because a Git diff context line and
a Markdown code block are both indented. The Codex handoff session id is anchored
the same way: only the first column-0 `session id:` header can be resumed, so a
diffed or quoted id in the transcript cannot redirect handoff. See
[interrupts.md](interrupts.md) for the full decision order.

**Log Windows**

Inspection and diagnostics cover only the current attempt, and the window start
matches the redirection mode:

| Log | Redirection | Window start |
|---|---|---|
| `ERROR_LOG` (main pass) | truncating (`2>`) | byte 0 |
| `ERROR_LOG` (unattended handoff) | truncating (`2>`) | byte 0 |
| `ERROR_LOG` (interactive Codex handoff) | appending (`tee -a`) | byte offset captured before the invocation |
| `ERROR_LOG` (interactive Claude handoff) | not written (stderr goes to the terminal) | byte offset captured before the invocation, so the window is empty |
| `EXECUTION_LOG` (main pass, unattended handoff) | appending (`>>`) | byte offset captured before the attempt or invocation |
| `EXECUTION_LOG` (interactive handoffs) | not written by the agent | byte offset captured before the invocation, so the window is empty |

This keeps a large log from a prior pass from hiding the current attempt's stderr
in a diagnostic block, and keeps stale content from being read as current
evidence.

Whenever `EXECUTION_LOG` already exists, its window starts at the captured size,
never at byte 0. The file is append-only and survives across runs, so byte 0
would mean "scan the whole history" — an interrupt conclusion or a
`task interrupted` line written by an earlier unattended run could then classify
a later invocation. Branches that write nothing to `EXECUTION_LOG` (both
interactive handoffs) capture the size anyway, which yields an empty window rather
than the entire file. On a first run the file does not exist yet, so the offset
stays 0 and the window is empty either way.

**Handoff Logging**

The unattended handoff appends stdout to `EXECUTION_LOG` and truncates
`ERROR_LOG`, exactly like a main pass, and is classified by the same status-first
rules. Because that block redirects stderr into `ERROR_LOG`, Ralph writes
operator-facing output — interrupt conclusions and failure summaries — through a
saved copy of the console stderr it started with, so they remain visible on the
terminal instead of disappearing into the log.

An ordinary handoff failure logs a `handoff` failure summary to both the console
and `EXECUTION_LOG` and is non-fatal: the callback runs and the loop continues.
An interrupt at the handoff boundary appends its conclusion to `EXECUTION_LOG`
and exits 130 before the callback or the next pass. See
[interrupts.md](interrupts.md).

The unattended handoff agent is launched through the same process-group launcher
as a main pass, so a Ralph-received SIGINT during handoff is forwarded and its
conclusion is logged promptly rather than after the agent finishes on its own.

**Retry with Diagnostics (Unattended Only)**

When the agent exits with a non-zero status in unattended mode, Ralph captures a structured diagnostic block to `EXECUTION_LOG` and retries the failed pass up to 3 times (4 total attempts) with exponential backoff:

| Attempt | Delay before retry |
|---------|-------------------|
| 1 (original) | — |
| 2 (1st retry) | 5 seconds |
| 3 (2nd retry) | 15 seconds |
| 4 (3rd retry) | 45 seconds |

Each failed attempt produces a diagnostic block in `EXECUTION_LOG`:

```
--- DIAGNOSTIC (pass N, attempt M) ---
Timestamp: 2026-05-17T14:32:01+0000
Exit code: 137 (SIGKILL)
CLI version: codex 0.1.0
Error log (new content): ...
Last 20 lines of output from this pass: ...
Disk usage: ...
Memory: ...
Load: ...
--- END DIAGNOSTIC ---
```

After all retries are exhausted, Ralph writes a final summary and exits 1:
```
--- FINAL: All 4 attempts failed for pass N. Exiting. ---
```

Retry rules:
- Exit code 130 (SIGINT) is never retried.
- A verified Claude interrupt marker is never retried.
- Interrupt vocabulary appearing anywhere else in the logs has no effect on retries.
- Interactive mode is unaffected — it still exits immediately on non-zero.
- Backoff values are hardcoded (not configurable).

---

**Next:** [permissions.md](permissions.md) - Permission elevation and unattended safety controls.
