## Project Overview

macOS `sandbox-exec` wrapper for Claude Code. Runs Claude with `--dangerously-skip-permissions` inside an OS-level sandbox that restricts filesystem access to the current working directory. Single-file project — all logic lives in `sandbox.sh`.

## Architecture

`sandbox.sh` does four things in order:

1. **Resolve paths** — `pwd -P` for project dir, real `$TMPDIR`, locate `claude` binary
2. **Generate SBPL profile** — writes a `.sb` tempfile to `/tmp/claude-sandbox.XXXXXX.sb` with `(deny default)` baseline, then selective `(allow ...)` rules
3. **Append user paths** — reads `CBS_READ_PATHS` / `CBS_WRITE_PATHS` env vars (colon-separated), appends `(allow file-read*)` / `(allow file-write*)` rules
4. **Exec** — `sandbox-exec -f $PROFILE claude --dangerously-skip-permissions --append-system-prompt "..." "${CLAUDE_ARGS[@]}"`

Cleanup trap (`EXIT INT TERM`) removes the tempfile.

### Sandbox profile layers

| Layer | What it allows |
|---|---|
| `(import "system.sb")` | Apple's base system profile |
| Blanket permits | `file-test-existence`, `process-exec*`, `process-fork`, `network*`, `mach-lookup`, etc. |
| System read-only | `/bin`, `/usr`, `/Library`, `/System`, `/opt/homebrew` |
| Temp dirs | Full read+write to `/tmp`, `$TMPDIR`, user var dir |
| Project dir | Full read+write to `$(pwd -P)` |
| Claude config | Read+write `~/.claude/`, `~/.claude.json`, `~/.local/state/claude` |
| Shell dotfiles | Read-only `.gitconfig`, `.zshrc`, `.npmrc`, etc. |
| Version managers | Read (some write) for `.nvm`, `.volta`, `.fnm`, `.bun`, `.deno`, `.cargo`, `.pyenv`, `.rbenv` |
| Package caches | Read+write `.npm`, `.yarn`, `.pnpm-store`, `.cache` |
| User env vars | `CBS_READ_PATHS` → read; `CBS_WRITE_PATHS` → read+write |

Sensitive dirs (`~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.kube`) are blocked by the `(deny default)` baseline.

## Testing & Debugging

```bash
# Preview generated profile without launching Claude
./sandbox.sh --dry-run

# Monitor sandbox denials in real time (separate terminal)
log stream --style compact --predicate 'sender=="Sandbox"'

# Test a specific path inside the sandbox
sandbox-exec -f /tmp/claude-sandbox.*.sb ls /path/to/test

# Lint the script
shellcheck sandbox.sh
```

## Conventions

- SBPL comments use `;;` prefix
- Profile sections are separated by `;; ── Section Name ──` headers
- All flags except `--dry-run` pass through to `claude` unchanged
- Script uses `set -euo pipefail` — fail fast on any error

**Shared components**: `@rhc-shared-components/*` packages. Source lives at user's home directory. Ask the user for path to local shared components repo if not present in your memory.