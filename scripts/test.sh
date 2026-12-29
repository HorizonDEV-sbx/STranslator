#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if pgrep -x wineserver >/dev/null; then echo "Chiudi Steam per Windows prima dei test: l'app blocca le installazioni con un altro Wine attivo."; exit 2; fi
python3 scripts/check-strings.py
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 Sources/{Core,Fixes,AntiCheat,Updater,Shortcuts,Localization}.swift Tests/main.swift -o "$work/tests"
"$work/tests" "$work"
