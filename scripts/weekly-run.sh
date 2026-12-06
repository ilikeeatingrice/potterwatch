#!/bin/bash
# The weekly Potterwatch run (design 9.1, Route 2): Claude Code runs once, headless, follows
# "Route 2: weekly" in skill/SKILL.md, and exits. The LaunchAgent app.potterwatch.weekly runs
# this on Sunday at 09:00. Run it by hand with --dry-run to see what it would add: a dry run
# adds no show and writes no file.
#
# What the run may do is enforced by Claude Code, not by the prompt:
#   --restricted        the owner's settings files are not loaded (so neither his permission
#                       mode nor his hooks and plugins), and the file tools stay inside the
#                       working folder, which is the tool's home folder
#   --tools             only Bash, Read, Edit and Write; --strict-mcp-config: no MCP servers
#   --permission-mode dontAsk, --permission-prompts none
#                       a call no rule allows is refused, never asked
#   permissions.allow   potterwatch read commands, potterwatch add, edits of TASTE.md and of
#                       weekly/*.md (a dry run: the read commands only)
#   PreToolUse hook     `potterwatch weekly-guard` refuses every other command, including the
#                       ones Claude Code treats as read-only (cat, ls, grep), every shell
#                       operator, remove, add without --suggest weekly or without a directory
#                       id, --again, and every other file. Claude Code blocks a call only when a
#                       hook exits 2, so the hook command fails closed: it exits 2 unless the
#                       guard ran, exited 0 and printed nothing (a missing binary would exit
#                       127 and let the call through). scripts/check-weekly-hook.sh checks this.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
MODE=real
case "${1:-}" in
  "") ;;
  --dry-run) MODE=dry-run ;;
  *) echo "usage: scripts/weekly-run.sh [--dry-run]" >&2; exit 1 ;;
esac

# The run is stopped after this many seconds.
MAX_SECONDS=1800
# The run stops once Claude Code estimates it has spent this much.
MAX_BUDGET_USD=5

export PATH="${PATH:+$PATH:}$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export CLAUDE_CODE_DISABLE_AUTO_MEMORY=1
POTTERWATCH="$(command -v potterwatch)" || { echo "potterwatch is not installed: run scripts/install.sh" >&2; exit 1; }
CLAUDE="$(command -v claude)" || { echo "claude is not on PATH" >&2; exit 1; }
HOME_DIR="$("$POTTERWATCH" home | sed -n 's/^folder: //p')"
[ -d "$HOME_DIR" ] || { echo "potterwatch home gave no folder" >&2; exit 1; }
case "$HOME_DIR$POTTERWATCH" in
  *'"'* | *"'"* | *\\*) echo "a path holds a quote or a backslash: $HOME_DIR $POTTERWATCH" >&2; exit 1 ;;
esac
TODAY="$(date +%Y-%m-%d)"
ABS="${HOME_DIR#/}"   # a permission rule writes an absolute path as //path

ALLOW='"Bash(potterwatch home *)", "Bash(potterwatch suggestions *)", "Bash(potterwatch removed *)", "Bash(potterwatch list *)", "Bash(potterwatch history *)", "Bash(potterwatch episodes *)", "Bash(potterwatch search *)"'
GUARD="'$POTTERWATCH' weekly-guard"
if [ "$MODE" = real ]; then
  ALLOW="$ALLOW, \"Bash(potterwatch add *)\", \"Edit(//$ABS/TASTE.md)\", \"Edit(//$ABS/weekly/*.md)\""
  PROMPT="Today is $TODAY. Run the weekly Potterwatch suggestions now: follow \"Route 2: weekly\" in the potterwatch skill text you were given, every step, in order. Nobody is watching and nobody can answer a question, so do not ask any. Your working folder is the tool's home folder."
else
  GUARD="$GUARD --dry-run"
  PROMPT="Today is $TODAY. This is a DRY RUN of the weekly Potterwatch suggestions. Follow \"Route 2: weekly\" in the potterwatch skill text you were given, with these changes: do every reading step and every potterwatch search, but do not run potterwatch add, do not edit the taste notes and do not write the summary file; those calls are refused. Instead print, in this order: what you would write into the taste notes, how many shows you may add, each show you would add with the exact potterwatch add command, and the summary file you would write. Nobody can answer a question, so do not ask any."
fi

# Fails closed: exit 2 (block) unless the guard exits 0 with no output. A guard that is
# missing, crashes, is killed, refuses, prints anything (a hook's stdout can carry a decision),
# or takes more than 10 seconds (perl's alarm kills it, well inside the hook's own 60-second
# limit, whose expiry would not block) blocks the call.
HOOK="out=\$(/usr/bin/perl -e 'alarm 10; exec @ARGV or exit 2' $GUARD) || exit 2; case \$out in '') exit 0 ;; esac; echo 'The weekly guard printed output, so the call is refused.' >&2; exit 2"

SETTINGS="$(mktemp -t potterwatch-weekly)"
trap 'rm -f "$SETTINGS"' EXIT
cat > "$SETTINGS" <<EOF
{
  "permissions": {
    "allow": [$ALLOW],
    "deny": ["Edit(//$ABS/journal.json)"],
    "blockReadsOutsideWorkingDirectories": true
  },
  "claudeMdExcludes": ["**/CLAUDE.md", "**/CLAUDE.local.md", "**/AGENTS.md"],
  "autoMemoryEnabled": false,
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash|Edit|Write|NotebookEdit", "hooks": [{"type": "command", "command": "$HOOK", "timeout": 60}]}
    ]
  }
}
EOF

cd "$HOME_DIR"
echo "== potterwatch weekly run, $MODE, $(date '+%Y-%m-%d %H:%M:%S %Z')"
STATUS=0
/usr/bin/perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$MAX_SECONDS" \
  "$CLAUDE" -p "$PROMPT" \
  --restricted --tools "Bash,Read,Edit,Write" --settings "$SETTINGS" \
  --permission-mode dontAsk --permission-prompts none \
  --strict-mcp-config --disable-slash-commands --no-session-persistence \
  --append-system-prompt-file "$REPO/skill/SKILL.md" \
  --max-budget-usd "$MAX_BUDGET_USD" < /dev/null || STATUS=$?
echo "== done, $(date '+%Y-%m-%d %H:%M:%S %Z'), exit $STATUS"
exit "$STATUS"
