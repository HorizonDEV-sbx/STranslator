#!/bin/bash
# Sposta nel Cestino l'ambiente Windows: Steam, giochi e salvataggi locali inclusi.
set -euo pipefail
data="$HOME/Applications/STranslator"
[ -d "$data" ] || { echo "Niente da rimuovere."; exit 0; }
if pgrep -x wineserver >/dev/null; then echo "Chiudi prima Steam per Windows (o altri programmi Wine)."; exit 1; fi
du -sh "$data"
read -r -p "Spostare nel Cestino? [s/N] " answer
[ "$answer" = "s" ] || { echo "Annullato."; exit 0; }
/usr/bin/trash "$data"
echo "Fatto. Per completare la rimozione sposta nel Cestino anche /Applications/STranslator.app."
