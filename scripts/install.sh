#!/bin/bash
# Builds the potterwatch tool and links it and the Claude Code skill into place.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product potterwatch
ln -sf "$PWD/.build/release/potterwatch" /usr/local/bin/potterwatch

mkdir -p "$HOME/.claude/skills"
ln -sfn "$PWD/skill" "$HOME/.claude/skills/potterwatch"

potterwatch help > /dev/null
echo "tool:  $(command -v potterwatch)"
echo "skill: $HOME/.claude/skills/potterwatch -> $PWD/skill"
