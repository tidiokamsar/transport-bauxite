#!/usr/bin/env bash
# Copie des fonctions Edge du depot vers une pile (production ou recette),
# A LANCER SUR LE SERVEUR. Revue R5 (constat B1, 2026-12-08) : le dossier
# commun `_shared` (lecture bornee du corps, D-237) n'etait copie par aucun
# script ; iot-ingestion l'importe depuis R5. Les scripts de mise a niveau
# (r0/deployer.sh, recette/mettre-a-niveau.sh) appellent ce script.
#
# Usage : bash copier-fonctions.sh <depot> <pile> [<adresse https du site>]
#   <depot> : copie du depot extraite sur le serveur (ex. /opt/sigtb/depot/courant)
#   <pile>  : dossier de la pile Supabase (ex. /opt/sigtb/pile)
#
# Etapes : copie precedente conservee (functions-avant-<horodatage>, a cote
# de la pile ; jamais supprimee par ce script), copie des fonctions,
# redemarrage du seul service functions, controle : POST sans cle sur
# iot-ingestion/gps doit repondre 401 (la fonction a demarre et lit ses
# en-tetes ; une erreur d'import donne 5xx). En cas d'echec, la copie en
# echec est mise de cote (functions-echec-<horodatage>) et la precedente
# remise, puis le service redemarre.
# Sorties : 0 copie verifiee ; 1 depot incomplet (rien n'est touche) ;
# 5 controle en echec, copie precedente remise.
set -euo pipefail
DEPOT=${1:?depot requis}
PILE=${2:?pile requise}
URL=${3:-}
FONCTIONS="_shared iot-ingestion admin-utilisateurs document-pdf"
HORO=$(date -u +%Y%m%dT%H%M%SZ)
CIBLE="$PILE/volumes/functions"
PARENT=$(dirname "$PILE")

for f in $FONCTIONS; do
  [ -d "$DEPOT/supabase/functions/$f" ] || { echo "ARRET : $f absent du depot $DEPOT"; exit 1; }
done
[ -d "$CIBLE" ] || { echo "ARRET : $CIBLE introuvable (pile non installee)"; exit 1; }

AVANT="$PARENT/functions-avant-$HORO"
cp -a "$CIBLE" "$AVANT"
echo "copie precedente des fonctions : $AVANT"
for f in $FONCTIONS; do
  rm -rf "${CIBLE:?}/$f"
  cp -r "$DEPOT/supabase/functions/$f" "$CIBLE/"
done
(cd "$PILE" && docker compose restart functions >/dev/null)
echo "fonctions copiees : $FONCTIONS ; service functions redemarre"

[ -n "$URL" ] || { echo "controle HTTP non demande (pas d'adresse)"; exit 0; }
CODE=000
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
  CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 -X POST "$URL/functions/v1/iot-ingestion/gps" || true)
  [ "$CODE" = 401 ] && break
  sleep 5
done
echo "controle : POST iot-ingestion/gps sans cle -> HTTP $CODE (attendu 401)"
if [ "$CODE" != 401 ]; then
  ECHEC="$PARENT/functions-echec-$HORO"
  mv "$CIBLE" "$ECHEC"
  cp -a "$AVANT" "$CIBLE"
  (cd "$PILE" && docker compose restart functions >/dev/null)
  echo "ECHEC : copie precedente remise ($AVANT) ; copie en echec gardee dans $ECHEC"
  exit 5
fi
echo "FONCTIONS VERIFIEES"
