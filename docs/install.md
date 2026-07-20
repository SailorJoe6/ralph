# Install

Ralph V2 uses a global command install model.

## Default Install Layout

- Executable wrapper: `~/.local/bin/ralph`
- Runtime files: `~/.local/share/ralph`
- User config directory: `~/.ralph`

## Initial Install

```bash
mkdir -p ~/.local/share/ralph
cd ~/.local/share/ralph
git clone git@github.com:SailorJoe6/ralph.git .
./install
```

`./install` is deterministic and idempotent. Re-running it updates existing install targets in place.

## Install Script Behavior

- Installs or overwrites `~/.local/bin/ralph`.
- Installs or refreshes runtime files at `~/.local/share/ralph`.
- Copies and overwrites `~/.ralph/.env.example`.
- Does not create `~/.ralph/.env`.

If you want user-level defaults, promote the example manually:

```bash
cp ~/.ralph/.env.example ~/.ralph/.env
```

## Updating Ralph

The `ralph` launcher checks its configured upstream branch at most once per
hour. If a clean interactive checkout is behind and can fast-forward, Ralph
asks whether to pull the latest changes. Accepting runs `git pull --ff-only`
and restarts the original command with the updated launcher.

Ralph warns without prompting in a non-interactive shell. It also leaves dirty
or diverged checkouts untouched. Fetch failures and the default eight-second
timeout are warnings only, so an unavailable remote never prevents Ralph from
starting.

Startup behavior can be adjusted with ad-hoc environment variables:

- `RALPH_SKIP_UPDATE_CHECK=1` disables the check.
- `RALPH_UPDATE_CHECK_INTERVAL_SECONDS=<seconds>` changes the one-hour cache;
  `0` checks every invocation.
- `RALPH_UPDATE_FETCH_TIMEOUT_SECONDS=<seconds>` changes the fetch timeout.

Manual update remains available:

```bash
cd ~/.local/share/ralph
git pull --ff-only origin main
./install
```

## PATH Requirement

Ensure `~/.local/bin` is on your `PATH`, or the `ralph` command will not be discoverable in new shells.

---

**Next:** [init.md](init.md) - `ralph init` CLI reference and initialization workflow.
