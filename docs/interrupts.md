# Interrupts (Ctrl+C)

The only way to exit Ralph's loop is Ctrl+C. However, because Ralph runs an AI agent inside its loop, Ctrl+C passes through several layers before reaching Ralph itself.

## How It Works

Ralph runs in a loop: launch the agent, wait for it to finish, launch it again.
The agent *reacts* to Ctrl+C first, because it is the process you are looking at
— but a terminal delivers Ctrl+C to the whole **foreground process group**, which
includes Ralph. Ralph's own `INT` trap is pending from that same keystroke and
fires as soon as the agent hands control back.

### Interactive Mode

1. **First Ctrl+C** — Interrupts the AI agent (Claude or Codex). Both CLIs treat this as "stop the current operation" and return to their input prompt. (This is the default behavior of Codex/Claude; Ralph does not change it.)
2. **Ralph stops when the agent returns** — Ralph's trap reports `Ralph interrupted by Ctrl+C (SIGINT). Exiting with status 130.` and exits 130, running neither handoff nor the callback. This happens regardless of the agent's exit status: it holds even when the agent absorbs the signal, finishes its work normally, and exits 0.
3. **Exiting the agent *without* signalling Ralph** — `/exit`, a `q` command, or any other in-agent quit — leaves the decision to the agent's exit status:
   - **Status 0** — successful pass. Ralph continues to handoff and the next pass.
   - **Status 130** — Ralph exits 130, reported as `child process exit status 130 (SIGINT)`.
   - **Any other nonzero status** — Ralph prints the error log and exits 1.

In short: Ctrl+C typed at a terminal stops Ralph, because Ralph sits in the
process group that receives it. Quitting only the agent cleanly does **not** stop
Ralph — it moves on to the next step.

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
| 4 | **Claude only**, nonzero non-130 status, and this invocation's output contains a line that is exactly `task interrupted` starting at column 0 | Exit 130, reported as `verified Claude interrupt message` |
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
  quirks: the whole line `task interrupted` **starting at column 0**,
  case-insensitive, tolerating only trailing whitespace and a trailing CR.
  Insufficient on their own: the bare word `interrupted`, the strings `sigint`
  or `signal 2`, prose mentioning an interrupt, a diff line such as
  `+task interrupted`, and — importantly — any **indented** occurrence.

  Leading whitespace is deliberately rejected. Claude emits its own interrupt
  message at column 0, so tolerating indentation adds no verified capability
  while turning quoted text into process control: a Git diff *context* line is
  prefixed with a single space, and Markdown code blocks are indented. An
  earlier revision allowed leading whitespace, which let a diff of
  `.ralph/logs/ERROR_LOG.md` containing `␣task interrupted` convert an ordinary
  retriable Claude failure into a non-retriable exit 130 — the same defect class
  this feature exists to prevent, reproduced on the Claude side.

Log files are diagnostic data, not a process-control channel. Text can only ever
add an interrupt verdict to a Claude result that has *already* failed; it can
never override a successful exit for either backend.

The same rule governs the Codex handoff **session id**. Codex prints
`session id: <id>` at column 0 in its header, before it runs any work, so Ralph
takes the *first* column-0 header with an id-shaped value and ignores every later
occurrence. A diffed (`+session id: …`), diff-context, indented, or prose mention
cannot become the resume target; with no valid header Ralph falls back to
`exec resume --last`. Without that anchoring, a transcript that quoted a log file
could send handoff to a foreign rollout.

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
| **Claude only**, nonzero, exact column-0 `task interrupted` line in this invocation's output | Exit 130, reported as `verified Claude interrupt message during handoff` |
| Any other nonzero status | Warning plus a failure summary; the Ralph loop continues |

An ordinary handoff failure stays **non-fatal**: Ralph warns, prints the
`handoff` failure summary, runs the callback, and starts the next pass. Only an
authoritative interrupt ends the run.

Codex has no textual fallback here either. A status-0 Codex handoff whose stderr
quotes `SIGINT`, `signal 2`, or `task interrupted` — including a Git diff of
`.ralph/logs/ERROR_LOG.md` — continues normally. For Claude, an indented marker
in a quoted diff at this boundary is likewise an ordinary non-fatal failure: the
warning is printed, the callback runs, and the loop continues.

Handoff log windows follow the same redirection rule as main passes: the
unattended handoff truncates `ERROR_LOG`, so its window starts at byte 0, while
the interactive handoffs use a captured pre-invocation offset — the Codex branch
because it tees onto the appended `ERROR_LOG`, the Claude branch because stale
main-pass stderr is still sitting in the file it does not write to. The appended
`EXECUTION_LOG` always uses a captured offset, in every branch: it persists
across runs, so a byte-0 window would let an old run's `task interrupted` line
classify a later handoff. See [logging.md](logging.md) for the full window table.

#### What an interrupt skips

An interrupt exits before any remaining work at the boundary where it happened:

| Interrupted during | Handoff runs? | Callback runs? | Next pass? |
|---|---|---|---|
| Main pass (trap or status 130) | No | No | No |
| Handoff (trap or status 130) | Stops immediately | No | No |

Interactive runs share the handoff classification and the same
`exit_for_interrupt` path, so an interactive handoff that exits 130 also stops
Ralph before the callback. Two interactive caveats:

- The interactive **main pass** checks status 130 directly and has no marker
  fallback at all: any other nonzero status prints the error log and exits 1.
- The Claude marker row above is unreachable in an interactive handoff, because
  that branch sends stderr to the terminal and writes nothing to either log — its
  inspection window is empty by construction. Status remains authoritative.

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

The **unattended handoff** agent is launched the same way, for the same reason.
Bash defers a trap handler until the running foreground child returns, so an
agent invoked directly would make a Ralph-received SIGINT unactionable: the
signal would never reach the agent, and Ralph's exit would wait out the agent's
full remaining runtime before reporting. Routing the handoff through the same
launcher as a main pass means a handoff interrupt is forwarded and reported
promptly, with its authoritative source named.

The interactive handoffs are deliberately different. The interactive Claude
handoff runs the agent in Ralph's own foreground process group so it keeps the
TTY; a terminal Ctrl+C is delivered to that whole group, so the agent receives
the signal directly and no forwarding is needed.

##### Accepted gap: agents inside a container

Signal forwarding does not cross a container boundary. `docker exec` and
`podman exec` do not propagate signals to the process they start, and the agent
lives in a different PID namespace, so Ralph's process-group signal reaches only
the local exec client.

Ralph itself still behaves correctly under `--container`: it exits 130 promptly,
names the authoritative source, appends the conclusion to `EXECUTION_LOG.md`, and
runs neither handoff nor the callback. But the agent **inside** the container is
orphaned and keeps running — it can continue editing, committing, and pushing
with nothing supervising it. After interrupting a containerized run, check the
container for a surviving agent process. Tracked as `ralph-rop`.

---

**Next:** [prompts-and-plans.md](prompts-and-plans.md) - Prompt files, templates, planning docs, and blocked plans.
