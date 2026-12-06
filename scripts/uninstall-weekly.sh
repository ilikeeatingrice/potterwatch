#!/bin/bash
# Turns the weekly Potterwatch run off. Route 1 (suggestions on demand) keeps working, and the
# journal, the taste notes and the weekly summaries stay where they are.
set -euo pipefail
LABEL=app.potterwatch.weekly
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null || true
rm -f "$PLIST"
echo "The weekly run is off: $LABEL is unloaded and $PLIST is gone."
echo "Turn it on again: scripts/install-weekly.sh"
