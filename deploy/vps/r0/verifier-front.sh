#!/usr/bin/env bash
# Lot R0 du recentrage (2026-12-06) : controle, en lecture seule, que
# l'interface servie est bien celle qui vient d'etre compilee.
#
# Constat du 2026-12-06 : les releases web fd1292f, af9377a et 71de0c1 (mises
# en ligne le 2026-12-03) portent un index.html du 2026-11-29 06:03 qui
# charge un ancien point d'entrée (assets/index-CTtzEnJe.js) ; l'interface
# servie n'avait ni la navigation par niveaux (D-260) ni la saisie rapide
# (D-262). L'ancien controle comparait le bundle servi au premier
# index-*.js par ordre alphabetique, qui n'est pas le point d'entree.
#
# Ce controle lit le point d'entree dans l'index.html compile (seule source
# fiable) et le compare a celui que sert le site ; il verifie aussi que le
# fichier servi est identique, octet pour octet, au fichier compile.
#
# Usage : bash deploy/vps/r0/verifier-front.sh <dossier_compile> [url]
#   <dossier_compile> : sortie de `vite build` (ex. dist-vps)
#   url : https://sigtb.infranetgn.com par defaut
# Sortie 0 si conforme, 1 sinon. N'ecrit rien.
set -euo pipefail

DIST="${1:?dossier compile requis (ex. dist-vps)}"
URL="${2:-https://sigtb.infranetgn.com}"

[ -f "$DIST/index.html" ] || { echo "ECHEC : $DIST/index.html absent" >&2; exit 1; }
ATTENDU=$(grep -o 'assets/index-[A-Za-z0-9_-]*\.js' "$DIST/index.html" | head -1)
[ -n "$ATTENDU" ] || { echo "ECHEC : point d'entree introuvable dans $DIST/index.html" >&2; exit 1; }

SERVI=$(curl -s --max-time 20 -H 'Cache-Control: no-cache' "$URL/" | grep -o 'assets/index-[A-Za-z0-9_-]*\.js' | head -1 || true)
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$URL/")

echo "HTTP / : $CODE"
echo "Point d'entree compile : $ATTENDU"
echo "Point d'entree servi   : ${SERVI:-aucun}"

if [ "$SERVI" != "$ATTENDU" ]; then
  echo "ECHEC : le site ne sert pas l'interface compilee." >&2
  exit 1
fi

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
curl -s --max-time 60 -o "$TMP" "$URL/$SERVI"
if ! cmp -s "$TMP" "$DIST/$ATTENDU"; then
  echo "ECHEC : le fichier servi differe du fichier compile." >&2
  exit 1
fi
echo "CONFORME : l'interface servie est celle de $DIST."
