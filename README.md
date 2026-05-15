# Claude Code macOS Sandbox

## The Problem

Claude Code's `--dangerously-skip-permissions` flag removes all confirmation prompts, letting Claude execute any command, read any file, and write anywhere on your machine without asking. It's fast and frictionless — but risky. A hallucinated `rm -rf` or a read of `~/.ssh/id_rsa` goes through without a prompt.

## The Solution

This script wraps Claude Code in a macOS `sandbox-exec` container. Claude runs with `--dangerously-skip-permissions` for speed, but the operating system enforces the boundaries — Claude can only access the current project directory and essential system paths. No permission prompts, no risk of escaping the project.

Even if the model hallucinates, goes off the rails, or tries something destructive — it physically cannot touch anything outside the sandbox. The worst case is damage to the current project directory, not your system.

> **Note:** `sandbox-exec` is macOS-only. It is deprecated by Apple but still functional as of macOS 16 (Tahoe). No guaranteed support in future releases.

## What's Allowed

| Access | Paths |
|---|---|
| **Read + Write** | Current directory, `~/.claude/`, `~/.claude.json`, `~/.local/state/claude`, `~/.config/claude`, `/tmp`, `$TMPDIR` |
| **Read only** | System binaries, Homebrew, shell dotfiles (`.gitconfig`, `.zshrc`, `.npmrc`, etc.), `~/.local/share/claude`, `~/.local/bin`, `~/.config/` |
| **Version managers (read, partial write)** | `.nvm`, `.volta`, `.fnm`, `.bun`, `.deno`, `.cargo`, `.rustup`, `.pyenv`, `.rbenv`, `.goenv`, `.go` |
| **Cache (read + write)** | `~/.npm`, `~/.yarn`, `~/.pnpm-store`, `~/.cache`, `~/Library/Caches` |
| **Library (read only)** | `~/Library/Preferences`, `~/Library/Keychains`, `~/Library/Application Support` |
| **Network** | Unrestricted (required for Anthropic API, git remotes, MCP servers) |
| **Blocked** | `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.kube`, other project directories, `~/Documents`, `~/Desktop` — anything not explicitly allowed |

## Prerequisites

- **macOS** (Apple Silicon or Intel)
- **Claude Code** CLI installed

## Setup

### 1. Make it executable

```bash
chmod +x sandbox.sh
```

### 2. Alias it

Add to your `~/.zshrc` or `~/.bashrc`:

```bash
alias claude-sandbox='/path/to/sandbox/sandbox.sh'
```

Then reload your shell:

```bash
source ~/.zshrc
```

### 3. Verify

Inspect the generated sandbox profile without launching Claude Code:

```bash
claude-sandbox --dry-run
```

## Usage

```bash
cd ~/projects/my-app
claude-sandbox
```

All Claude Code flags work as normal — they're passed through to the underlying binary.

### Extra Paths

Grant access to additional directories via environment variables (colon-separated):

```bash
# Read access to another project
export CBS_READ_PATHS="$HOME/projects/other-project"
claude-sandbox

# Write access to an output directory
export CBS_WRITE_PATHS="/tmp/build-output"
claude-sandbox

# Both
export CBS_READ_PATHS="$HOME/other-project"
export CBS_WRITE_PATHS="$HOME/output"
claude-sandbox
```

## How It Works

1. Script generates a `.sb` sandbox profile in `/tmp`
2. Profile starts with `(deny default)` — everything blocked
3. Selective `(allow ...)` rules grant access to required paths
4. `sandbox-exec -f profile claude --dangerously-skip-permissions` launches Claude Code inside the sandbox
5. Profile is cleaned up on exit (including `INT`/`TERM` signals)

## Customization

Edit `sandbox.sh` to add or remove allowed paths. The profile uses Apple's Sandbox Profile Language (SBPL). Key syntax:

```scheme
;; Allow read access to a directory tree
(allow file-read* (subpath "/some/path"))

;; Allow read+write
(allow file-write* (subpath "/some/path"))

;; Allow read access to a single file
(allow file-read* (literal "/some/file"))
```

## Troubleshooting

### Claude Code fails to start
- Run with `--dry-run` to inspect the profile
- Check if your Claude binary is at an unusual path: `which claude`

### "sandbox-exec: not found"
- Only available on macOS. Not supported on Linux or Windows.

## Debugging

### 1. Inspect the generated profile

```bash
claude-sandbox --dry-run
```

This prints the full `.sb` profile without launching Claude Code. Check that your `CBS_READ_PATHS` and `CBS_WRITE_PATHS` appear in the output.

### 2. Monitor sandbox denials in real time

Open a separate terminal and run:

```bash
log stream --style compact --predicate 'sender=="Sandbox" and eventMessage contains "'$(claude --version)'"'
```

Then launch `claude-sandbox` in another terminal. Every blocked operation appears with the exact path and operation type:

```
Sandbox: <version>(<pid>) deny(1) file-read-data /Users/you/some/blocked/path
```

The format is: `deny(1) <operation> <path>`

Common operations:
- `file-read-data` — reading file contents or listing a directory
- `file-read-metadata` — stat/lstat (checking if a path exists)
- `file-write-data` — writing to a file
- `file-write-create` — creating a new file

### 3. Test a specific path

Check if a path is accessible inside the sandbox without launching Claude:

```bash
# Generate profile
claude-sandbox --dry-run > /dev/null 2>&1

# Test read access
sandbox-exec -f /tmp/claude-sandbox.*.sb ls /path/to/test

# Test write access
sandbox-exec -f /tmp/claude-sandbox.*.sb touch /path/to/test/file
```

### 4. Fix a denied path

Once you identify the blocked path from the log stream:

**Temporary** — set env vars before launching:

```bash
export CBS_READ_PATHS="/blocked/path"
claude-sandbox
```

**Permanent** — add a rule in `sandbox.sh` inside the profile heredoc:

```scheme
(allow file-read* (subpath "/path/to/allow"))
```

### 5. Known harmless denials

These appear in logs but don't affect functionality:

- `forbidden-exec-sugid` — kernel blocks setuid binaries inside any sandbox. Cannot be overridden. Harmless.
- `file-read-metadata /Users` — path resolution for intermediate directories. Add as `(literal "/Users")` if it causes issues.

## License

This project is licensed under the [GNU General Public License v3.0](LICENSE).

## Disclaimer

THIS SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

`sandbox-exec` is deprecated by Apple and may be removed in a future macOS release. This project makes no guarantees about continued platform support.
