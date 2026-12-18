#!/bin/bash
# Uso: scripts/launch.sh [AppID]   senza AppID apre solo Steam per Windows
app=/Applications/STranslator.app
[ -d "$app" ] || app="$(dirname "$0")/../dist/STranslator.app"
exec "$app/Contents/MacOS/STranslator" --launch "$@"
