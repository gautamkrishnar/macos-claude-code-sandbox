#!/usr/bin/env bash
set -euo pipefail

# ── Resolve paths ──
CURRENT_DIR="$(pwd -P)"
HOME_DIR="$HOME"
TMPDIR_REAL="$(cd "${TMPDIR:-/tmp}" && pwd -P)"
USER_VAR_DIR="$(dirname "$TMPDIR_REAL")"

# ── Locate claude binary ──
CLAUDE_BIN="$(command -v claude 2>/dev/null)" || {
    echo "error: 'claude' not found in PATH." >&2
    exit 1
}

# ── Parse flags ──
DRY_RUN=false
CLAUDE_ARGS=()
for arg in "$@"; do
    if [[ "$arg" == "--dry-run" ]]; then
        DRY_RUN=true
    else
        CLAUDE_ARGS+=("$arg")
    fi
done

# ── Generate sandbox profile in /tmp ──
PROFILE_TMP="$(mktemp /tmp/claude-sandbox.XXXXXX)"
PROFILE="${PROFILE_TMP}.sb"
mv "$PROFILE_TMP" "$PROFILE"
cleanup() { rm -f "$PROFILE"; }
trap cleanup EXIT INT TERM

cat > "$PROFILE" <<SBEOF
(version 1)
(deny default)
(import "system.sb")

;; ── Low-risk blanket permits ──
(allow file-test-existence)
(allow file-ioctl)
(allow process-exec)
(allow process-exec*)
(allow process-fork)
(allow signal (target self))
(allow mach-lookup)
(allow ipc-posix-shm)
(allow sysctl-read)
(allow system-socket)

;; ── Network (Anthropic API, npm, git remotes, MCP servers) ──
(allow network*)

;; ── System binaries + libraries ──
(allow file-read*
    (subpath "/bin")
    (subpath "/sbin")
    (subpath "/usr")
    (subpath "/Library")
    (subpath "/System")
    (subpath "/dev")
    (subpath "/private/etc")
    (literal "/var")
    (literal "/private/var")
    (subpath "/private/var/db")
    (subpath "/private/var/run")
    (subpath "/private/var/select")
    (literal "/Users")
    (literal "/home"))

;; ── Homebrew (ARM + Intel) ──
(allow file-read*
    (literal "/opt")
    (subpath "/opt/homebrew")
    (subpath "/usr/local"))

;; ── Temp + per-user var dirs ──
(allow file-read*
    (subpath "/tmp")
    (subpath "/private/tmp")
    (subpath "$USER_VAR_DIR"))
(allow file-write*
    (subpath "/tmp")
    (subpath "/private/tmp")
    (subpath "$USER_VAR_DIR"))

;; ── Current project directory (full access) ──
(allow file-read*  (subpath "$CURRENT_DIR"))
(allow file-write* (subpath "$CURRENT_DIR"))

;; ── Claude installation + config ──
(allow file-read*  (subpath "$HOME_DIR/.local/share/claude"))
(allow file-read*  (subpath "$HOME_DIR/.local/state/claude"))
(allow file-write* (subpath "$HOME_DIR/.local/state/claude"))
(allow file-read*  (subpath "$HOME_DIR/.local/bin"))
(allow file-read*  (subpath "$HOME_DIR/.claude"))
(allow file-write* (subpath "$HOME_DIR/.claude"))
(allow file-write*
    (literal "$HOME_DIR/.claude.json")
    (literal "$HOME_DIR/.claude.json.lock")
    (regex #"^.*/\.claude\.json\.tmp\..+$"))

;; ── Shell + tool dotfiles (read-only) ──
(allow file-read*
    (literal "$HOME_DIR/.gitconfig")
    (literal "$HOME_DIR/.gitignore")
    (literal "$HOME_DIR/.gitignore_global")
    (literal "$HOME_DIR/.gitignore.global")
    (literal "$HOME_DIR/.npmrc")
    (literal "$HOME_DIR/.yarnrc")
    (literal "$HOME_DIR/.yarnrc.yml")
    (literal "$HOME_DIR/.zshrc")
    (literal "$HOME_DIR/.zshenv")
    (literal "$HOME_DIR/.zprofile")
    (literal "$HOME_DIR/.bashrc")
    (literal "$HOME_DIR/.bash_profile")
    (literal "$HOME_DIR/.profile")
    (literal "$HOME_DIR/.claude.json")
    (literal "$HOME_DIR/.claude.json.lock")
    (literal "$HOME_DIR/.editorconfig")
    (literal "$HOME_DIR/.node-version")
    (literal "$HOME_DIR/.nvmrc")
    (literal "$HOME_DIR/.curlrc")
    (literal "$HOME_DIR/.wgetrc"))

;; ── Node version managers (read + write + execute) ──
(allow file-read*
    (subpath "$HOME_DIR/.nvm")
    (subpath "$HOME_DIR/.fnm")
    (subpath "$HOME_DIR/.volta")
    (subpath "$HOME_DIR/.bun")
    (subpath "$HOME_DIR/.local/share/fnm")
    (subpath "$HOME_DIR/.local/share/volta")
    (subpath "$HOME_DIR/.deno")
    (subpath "$HOME_DIR/.cargo")
    (subpath "$HOME_DIR/.rustup")
    (subpath "$HOME_DIR/.pyenv")
    (subpath "$HOME_DIR/.rbenv")
    (subpath "$HOME_DIR/.goenv")
    (subpath "$HOME_DIR/.go"))
(allow file-write*
    (subpath "$HOME_DIR/.nvm/.cache")
    (subpath "$HOME_DIR/.volta")
    (subpath "$HOME_DIR/.bun/install")
    (subpath "$HOME_DIR/.fnm")
    (subpath "$HOME_DIR/.deno"))

;; ── Package manager caches (read + write) ──
(allow file-read*
    (subpath "$HOME_DIR/.npm")
    (subpath "$HOME_DIR/.yarn")
    (subpath "$HOME_DIR/.pnpm-store")
    (subpath "$HOME_DIR/.cache"))
(allow file-write*
    (subpath "$HOME_DIR/.npm")
    (subpath "$HOME_DIR/.yarn")
    (subpath "$HOME_DIR/.pnpm-store")
    (subpath "$HOME_DIR/.cache"))

;; ── XDG config (read all, write only claude) ──
(allow file-read*  (subpath "$HOME_DIR/.config"))
(allow file-write* (subpath "$HOME_DIR/.config/claude"))

;; ── User Library ──
(allow file-read*
    (subpath "$HOME_DIR/Library/Caches")
    (subpath "$HOME_DIR/Library/Preferences")
    (subpath "$HOME_DIR/Library/Keychains")
    (subpath "$HOME_DIR/Library/Application Support"))
(allow file-write*
    (subpath "$HOME_DIR/Library/Caches"))

;; ── Home directory + intermediate dirs (path resolution) ──
(allow file-read-data     (literal "$HOME_DIR"))
(allow file-read-metadata (literal "$HOME_DIR"))
(allow file-read-metadata (literal "$HOME_DIR/.local"))
(allow file-read-metadata (literal "$HOME_DIR/Library"))
(allow file-read-metadata (literal "$HOME_DIR/Applications"))

;; ── Claude URL handler app ──
(allow file-read* (subpath "$HOME_DIR/Applications/Claude Code URL Handler.app"))

;; ── Signal child processes ──
(allow signal)
SBEOF

# ── Extra read paths (colon-separated env var) ──
if [[ -n "${CBS_READ_PATHS:-}" ]]; then
    echo "" >> "$PROFILE"
    echo ";; ── CBS_READ_PATHS (user-whitelisted read access) ──" >> "$PROFILE"
    IFS=':' read -ra paths <<< "$CBS_READ_PATHS"
    for p in "${paths[@]}"; do
        [[ -n "$p" ]] && echo "(allow file-read* (subpath \"$p\"))" >> "$PROFILE"
    done
fi

# ── Extra write paths (colon-separated env var) ──
if [[ -n "${CBS_WRITE_PATHS:-}" ]]; then
    echo "" >> "$PROFILE"
    echo ";; ── CBS_WRITE_PATHS (user-whitelisted read + write access) ──" >> "$PROFILE"
    IFS=':' read -ra paths <<< "$CBS_WRITE_PATHS"
    for p in "${paths[@]}"; do
        if [[ -n "$p" ]]; then
            echo "(allow file-read* (subpath \"$p\"))" >> "$PROFILE"
            echo "(allow file-write* (subpath \"$p\"))" >> "$PROFILE"
        fi
    done
fi

if $DRY_RUN; then
    echo "── sandbox profile ($PROFILE) ──"
    cat "$PROFILE"
    echo ""
    echo "── would run: sandbox-exec -f $PROFILE $CLAUDE_BIN ${CLAUDE_ARGS[*]:-}"
    exit 0
fi

SYSTEM_PROMPT="You are running inside a macOS sandbox-exec container. \
Filesystem access is restricted to the current project directory ($CURRENT_DIR), ~/.claude/, and essential system paths. \
Paths like ~/.ssh, ~/.aws, ~/.gnupg, other project directories, ~/Documents, ~/Desktop are blocked. \
If you encounter 'Operation not permitted' or 'EACCES' errors, tell the user the exact path that was blocked \
and suggest they either add it to CBS_READ_PATHS or CBS_WRITE_PATHS env vars, or add a permanent rule in sandbox.sh. \
Do not retry blocked operations — the sandbox will deny them every time."

exec sandbox-exec -f "$PROFILE" "$CLAUDE_BIN" --dangerously-skip-permissions --append-system-prompt "$SYSTEM_PROMPT" "${CLAUDE_ARGS[@]:-}"
