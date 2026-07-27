# Interrupts (Ctrl+C)

The only way to exit Ralph's loop is Ctrl+C. However, because Ralph runs an AI agent inside its loop, Ctrl+C passes through several layers before reaching Ralph itself.

## How It Works

Ralph runs in a loop: launch the agent, wait for it to finish, launch it again. When you press Ctrl+C, the signal goes to the **innermost process first** — the AI agent — not to Ralph.

### Interactive Mode

1. **First Ctrl+C** — Interrupts the AI agent (Claude or Codex). Both CLIs treat this as "stop the current operation" and return to their input prompt.
2. **Second Ctrl+C** — Exits the AI agent entirely. The agent process ends and returns control to Ralph.  (Note that this is the default behavior of Codex/Claude.  Nothing changed about this)
3. **Ralph continues** — Ralph sees the agent exited and moves to the next step in its workflow (e.g., handoff). It does not stop.
4. **Keep pressing Ctrl+C** — You need to repeat the process to break through each subsequent step. Eventually Ralph's own INT trap fires and it exits cleanly.

In short: exiting the AI agent (whether via Ctrl+C, `/exit`, or any other means) does **not** exit Ralph. Ralph just moves on. You must press Ctrl+C repeatedly to break out of the entire Ralph loop.

### Non-Interactive (Unattended) Mode

Ralph wraps the agent with a SIGINT trap that forwards the signal to the agent's
process group and then exits 130.

#### What counts as an interrupt

Ralph classifies each unattended agent invocation from **process outcomes first**.
The decision order is fixed:

| Order | Evidence | Result |
|---|---|---|
| 1 | Ralph's own SIGINT trap fires | Exit 130 immediately |
| 2 | Child exits with status 130 | Exit 130, reported as `child process exit status 130 (SIGINT)` |
| 3 | Child exits with status 0 | Success — continue to handoff and the next pass |
| 4 | **Claude only**, nonzero non-130 status, and this invocation's output contains a line that is exactly `task interrupted` | Exit 130, reported as `verified Claude interrupt message` |
| 5 | Any other nonzero status | Ordinary failure — diagnostics and the retry policy apply |

A real interrupt is never retried. Ralph prints the authoritative source to
stderr and appends the same conclusion to `EXECUTION_LOG`.

#### Backend differences

- **Codex** has no textual interrupt fallback. In non-interactive mode Codex
  mirrors its whole reasoning transcript — commands, command output, Git diffs,
  source code, quoted log files — onto stderr. A status-0 Codex pass therefore
  stays successful no matter what that transcript says, including
  `previously interrupted`, `SIGINT`, `signal 2`, `task interrupted`, or a Git
  diff of `.ralph/logs/ERROR_LOG.md` containing all of them.
- **Claude** keeps a narrow compatibility fallback for CLI signal-handling
  quirks: the exact whole line `task interrupted` (case-insensitive, surrounding
  whitespace allowed). The bare word `interrupted`, the strings `sigint` or
  `signal 2`, prose mentioning an interrupt, and a diff line such as
  `+task interrupted` are all insufficient on their own.

Log files are diagnostic data, not a process-control channel. Text can only ever
add an interrupt verdict to a Claude result that has *already* failed; it can
never override a successful exit for either backend.

Inspection is limited to the current invocation. `ERROR_LOG` is truncated per
attempt, so its window starts at byte 0; `EXECUTION_LOG` is appended, so its
window starts at the byte offset captured before the invocation. Stale content
from an earlier pass cannot classify or contaminate the current one.

---

**Next:** [prompts-and-plans.md](prompts-and-plans.md) - Prompt files, templates, planning docs, and blocked plans.
