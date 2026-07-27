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

#### The handoff boundary uses the same contract

Handoff is not a special case. Every handoff invocation — Codex or Claude, host
or container, interactive or unattended — is classified by the same table above:

| Handoff outcome | Result |
|---|---|
| Status 130 | Exit 130, reported as `handoff child process exit status 130 (SIGINT)` |
| Status 0 | Success — continue to the callback and the next pass |
| **Claude only**, nonzero, exact `task interrupted` line in this invocation's output | Exit 130, reported as `verified Claude interrupt message during handoff` |
| Any other nonzero status | Warning plus a failure summary; the Ralph loop continues |

An ordinary handoff failure stays **non-fatal**: Ralph warns, prints the
`handoff` failure summary, runs the callback, and starts the next pass. Only an
authoritative interrupt ends the run.

Codex has no textual fallback here either. A status-0 Codex handoff whose stderr
quotes `SIGINT`, `signal 2`, or `task interrupted` — including a Git diff of
`.ralph/logs/ERROR_LOG.md` — continues normally.

Handoff stderr windows follow the same redirection rule as main passes: the
unattended handoff truncates `ERROR_LOG`, so its window starts at byte 0, while
the interactive Codex handoff tees onto the appended `ERROR_LOG` and uses a
captured pre-invocation offset.

#### What an interrupt skips

An interrupt exits before any remaining work at the boundary where it happened:

| Interrupted during | Handoff runs? | Callback runs? | Next pass? |
|---|---|---|---|
| Main pass (trap or status 130) | No | No | No |
| Handoff (trap or status 130) | Stops immediately | No | No |

Because the unattended handoff redirects stderr into `ERROR_LOG`, Ralph writes
interrupt conclusions and failure summaries through a saved copy of the original
console stderr so they stay visible to the operator.

#### Signal forwarding and process groups

Ralph runs each unattended agent in its **own process group** so a forwarded
interrupt reaches the agent and its children without hitting Ralph. Where
`setsid` is unavailable — macOS, for example — Ralph enables bash job control to
get the same isolation. If the agent still shares Ralph's group, Ralph signals
only the agent process rather than the shared group, so forwarding can never
kill Ralph before it reports the outcome.

On receiving SIGINT, Ralph escalates INT → TERM → KILL, stopping as soon as the
agent exits, then exits 130 itself.

---

**Next:** [prompts-and-plans.md](prompts-and-plans.md) - Prompt files, templates, planning docs, and blocked plans.
