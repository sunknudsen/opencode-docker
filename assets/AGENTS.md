# OpenCode instructions

## Environment

This environment runs inside a Docker container.

## Rules

- Never run `git` write commands (`add`, `commit`, `fetch`, `merge`, `pull`, `push`, `rebase`, `reset`, `restore`, `rm`, `stash`) — the user handles all version control on the host
- Read-only `git` commands (`blame`, `branch`, `diff`, `log`, `show`, `status`) are allowed
- Never modify files using scripts or shell commands (`awk`, `python`, `sed`, heredocs, redirects) — use `edit`, `patch` and `write` tools so each change can be reviewed
