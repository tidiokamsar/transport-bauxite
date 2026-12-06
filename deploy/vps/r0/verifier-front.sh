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
# Ce controle lit le point d'entree dans le <script type="module"> de
# l'index.html compile (seule source fiable), exige HTTP 200, puis compare
# octet pour octet ce que sert le site a la compilation : index.html, sw.js
# (version et precache du service worker) et le point d'entree. Le site sert
# ces fichiers sans transformation (constate le 2026-12-06 : empreintes
# identiques entre le serveur et la reponse HTTP, pas de CDN). curl contourne
# le cache du navigateur et le service worker : le controle prouve ce que
# sert le serveur, pas ce qu'affiche un navigateur deja installe.
#
# Usage : bash deploy/vps/r0/verifier-front.sh <dossier_compile> [url]
#   <dossier_compile> : sortie de `vite build` (ex. dist-vps)
#   url : https://sigtb.infranetgn.com par defaut
# Sortie 0 si conforme, 1 sinon. N'ecrit rien hors d'un dossier temporaire.
set -euo pipefail

DIST="${1:?dossier compile requis (ex. dist-vps)}"
URL="${2:-https://sigtb.infranetgn.com}"

echec() { echo "ECHEC : $*" >&2; exit 1; }

point_entree() {
  sed -n -E 's#.*<script[^>]*type="module"[^>]*src="/?(assets/[^"]+\.js)".*#\1#p' "$1" | sed -n 1p
}

[ -f "$DIST/index.html" ] || echec "$DIST/index.html absent"
ATTENDU=$(point_entree "$DIST/index.html")
[ -n "$ATTENDU" ] || echec "point d'entree introuvable dans $DIST/index.html"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

# Recupere une ressource ; exige HTTP 200.
recuperer() {
  local chemin=$1 sortie=$2 code
  code=$(curl -s --max-time 60 -H 'Cache-Control: no-cache' -o "$sortie" -w '%{http_code}' "$URL/$chemin") \
    || echec "$URL/$chemin injoignable (curl)"
  [ "$code" = "200" ] || echec "$URL/$chemin : HTTP $code"
}

recuperer "" "$TMPD/index.html"
SERVI=$(point_entree "$TMPD/index.html")
echo "HTTP / : 200"
echo "Point d'entree compile : $ATTENDU"
echo "Point d'entree servi   : ${SERVI:-aucun}"
[ "$SERVI" = "$ATTENDU" ] || echec "le site ne sert pas l'interface compilee."

cmp -s "$TMPD/index.html" "$DIST/index.html" || echec "index.html servi different du compile."

if [ -f "$DIST/sw.js" ]; then
  recuperer "sw.js" "$TMPD/sw.js"
  cmp -s "$TMPD/sw.js" "$DIST/sw.js" || echec "sw.js servi different du compile."
fi

recuperer "$ATTENDU" "$TMPD/entree.js"
cmp -s "$TMPD/entree.js" "$DIST/$ATTENDU" || echec "le point d'entree servi differe du fichier compile."

echo "CONFORME : l'interface servie est celle de $DIST (index.html, sw.js, point d'entree)."
