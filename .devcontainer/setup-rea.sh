#!/usr/bin/env bash
# Install REA (npm package `rea-agents`, CLI `rea`) globally and register it
# with Claude Code at user scope: MCP server in ~/.claude.json plus the
# reverse-engineer-anything skill in ~/.claude/skills. Setup is additive and
# backs up ~/.claude.json; it never installs Hopper without --install-hopper.
#
# Pin a version with REA_VERSION=x.y.z; defaults to the latest release.
set -euo pipefail

version="${REA_VERSION:-latest}"

echo "Installing rea-agents@${version}"
npm install -g "rea-agents@${version}"

rea setup --client claude_code --yes
rea doctor --client claude_code --skill --provider ghidra ||
  echo "rea doctor reported problems; see its output above." >&2

echo "REA is registered with Claude Code. Restart Claude Code to load the rea MCP server."
