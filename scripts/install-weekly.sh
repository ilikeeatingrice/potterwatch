#!/bin/bash
# Installs the weekly Potterwatch run: a LaunchAgent (label app.potterwatch.weekly) that runs
# scripts/weekly-run.sh once every Sunday at 09:00 local time. If the Mac is sleeping then, launchd
# runs it when the Mac wakes; if the Mac is off or nobody is logged in, that week is skipped.
# Run scripts/install.sh first. Turn the job off with scripts/uninstall-weekly.sh.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL=app.potterwatch.weekly
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGS="$HOME/Library/Logs/Potterwatch"
DOMAIN="gui/$(id -u)"

CLAUDE="$(command -v claude)" || { echo "claude is not on PATH. Install Claude Code first." >&2; exit 1; }
POTTERWATCH="$(command -v potterwatch)" || { echo "potterwatch is not installed. Run scripts/install.sh first." >&2; exit 1; }
"$POTTERWATCH" weekly-guard < /dev/null > /dev/null 2>&1 && status=0 || status=$?
if [ "$status" -ne 2 ]; then
  echo "The installed potterwatch has no weekly-guard. Run scripts/install.sh first." >&2
  exit 1
fi
case "$REPO$HOME$CLAUDE$POTTERWATCH" in
  *'&'* | *'<'* | *'>'*) echo "a path holds &, < or >, which this script does not write into a plist" >&2; exit 1 ;;
esac
"$POTTERWATCH" home > /dev/null
mkdir -p "$LOGS" "$(dirname "$PLIST")"
JOB_PATH="$(dirname "$CLAUDE"):$(dirname "$POTTERWATCH"):/usr/bin:/bin:/usr/sbin:/sbin"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/bash</string>
		<string>$REPO/scripts/weekly-run.sh</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>HOME</key>
		<string>$HOME</string>
		<key>PATH</key>
		<string>$JOB_PATH</string>
		<key>LANG</key>
		<string>en_US.UTF-8</string>
	</dict>
	<key>StartCalendarInterval</key>
	<dict>
		<key>Weekday</key>
		<integer>0</integer>
		<key>Hour</key>
		<integer>9</integer>
		<key>Minute</key>
		<integer>0</integer>
	</dict>
	<key>RunAtLoad</key>
	<false/>
	<key>StandardOutPath</key>
	<string>$LOGS/weekly.log</string>
	<key>StandardErrorPath</key>
	<string>$LOGS/weekly.log</string>
</dict>
</plist>
EOF
plutil -lint "$PLIST"
launchctl bootout "$DOMAIN/$LABEL" 2> /dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Installed $LABEL: every Sunday at 09:00, log in $LOGS/weekly.log."
echo "Run it by hand without adding anything: scripts/weekly-run.sh --dry-run"
echo "Turn it off: scripts/uninstall-weekly.sh"
