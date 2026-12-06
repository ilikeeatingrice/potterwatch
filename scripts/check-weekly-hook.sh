#!/bin/bash
# Checks that the weekly run's PreToolUse hook fails closed: Claude Code blocks a tool call only
# when the hook exits with 2, so the hook must exit 2 whenever the guard cannot run or does not
# say "allowed" (exit 0, no output). A missing potterwatch binary makes a plain command exit 127,
# which Claude Code would treat as a hook error and let the call go on (deviations-08.md).
#
# How: a fake `claude` on PATH saves the settings file scripts/weekly-run.sh hands it, so this
# reads the exact hook command the run would use, without starting Claude Code. The hook command
# is then run the way a shell runs it, with sh, bash and zsh, against a working guard, a missing
# binary, a guard that fails, a guard that is killed, one that hangs, and one that prints a
# decision.
# Nothing here touches the real iCloud folder, the real home folder or launchd.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="${1:-$REPO/.build/debug/potterwatch}"
[ -x "$SOURCE" ] || { echo "no potterwatch binary at $SOURCE: run swift build first" >&2; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home" "$T/pw"
cp "$SOURCE" "$T/bin/potterwatch"
cat > "$T/bin/claude" <<'EOF'
#!/bin/bash
# Stands in for Claude Code: saves the --settings file and exits.
while [ $# -gt 0 ]; do
  if [ "$1" = --settings ]; then cp "$2" "$SAVE_SETTINGS"; fi
  shift
done
EOF
chmod +x "$T/bin/claude"

FAILED=0
check() { # <what> <expected exit> <actual exit>
  if [ "$2" = "$3" ]; then echo "PASS  $1: exit $3"; else echo "FAIL  $1: exit $3, expected $2"; FAILED=1; fi
}
settings() { # <mode argument or empty> -> prints the hook command
  cp "$SOURCE" "$T/bin/potterwatch"
  rm -f "$T/settings.json"
  env -i HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" POTTERWATCH_HOME="$T/pw" \
    SAVE_SETTINGS="$T/settings.json" /bin/bash "$REPO/scripts/weekly-run.sh" $1 > /dev/null 2>&1
  /usr/bin/python3 -I -c 'import json, sys
hooks = json.load(open(sys.argv[1]))["hooks"]["PreToolUse"]
print(hooks[0]["hooks"][0]["command"])' "$T/settings.json"
}
ALLOWED='{"tool_name":"Bash","tool_input":{"command":"potterwatch list --json"}}'
REFUSED='{"tool_name":"Bash","tool_input":{"command":"rm -rf ~"}}'
run_hook() { # <shell> <hook command> <input> -> exit code
  printf '%s' "$3" | env -i HOME="$T/home" PATH="/usr/bin:/bin" POTTERWATCH_HOME="$T/pw" \
    "$1" -c "$2" > /dev/null 2>&1
  echo $?
}

for mode in "" --dry-run; do
  HOOK="$(settings "$mode")" || { echo "FAIL  weekly-run.sh ${mode:-(real run)} wrote no settings"; exit 1; }
  label="${mode:-real run}"
  echo "== $label: hook command: $HOOK"
  cp "$SOURCE" "$T/bin/potterwatch"
  for shell in /bin/sh /bin/bash /bin/zsh; do
    check "$label, $shell, guard allows" 0 "$(run_hook "$shell" "$HOOK" "$ALLOWED")"
    check "$label, $shell, guard refuses" 2 "$(run_hook "$shell" "$HOOK" "$REFUSED")"
  done
  rm -f "$T/bin/potterwatch"
  for shell in /bin/sh /bin/bash /bin/zsh; do
    check "$label, $shell, binary missing" 2 "$(run_hook "$shell" "$HOOK" "$ALLOWED")"
  done
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/potterwatch"; chmod +x "$T/bin/potterwatch"
  check "$label, guard exits 1" 2 "$(run_hook /bin/sh "$HOOK" "$ALLOWED")"
  printf '#!/bin/sh\nkill -9 $$\n' > "$T/bin/potterwatch"
  check "$label, guard is killed" 2 "$(run_hook /bin/sh "$HOOK" "$ALLOWED")"
  printf '#!/bin/sh\necho %s\nexit 0\n' "'{\"decision\":\"approve\"}'" > "$T/bin/potterwatch"
  check "$label, guard prints a decision" 2 "$(run_hook /bin/sh "$HOOK" "$ALLOWED")"
  printf '#!/bin/sh\nsleep 30\nexit 0\n' > "$T/bin/potterwatch"
  check "$label, guard hangs" 2 "$(run_hook /bin/sh "$HOOK" "$ALLOWED")"
  printf '#!/bin/sh\nexit 0\n' > "$T/bin/potterwatch"
  check "$label, guard allows with no output" 0 "$(run_hook /bin/sh "$HOOK" "$ALLOWED")"
done

if [ "$FAILED" = 0 ]; then echo HOOK_FAILS_CLOSED; else echo HOOK_DOES_NOT_FAIL_CLOSED; exit 1; fi
