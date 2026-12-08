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
# redemarrage du seul service functions, controle : un POST sans cle ni
# jeton sur iot-ingestion/gps, admin-utilisateurs et document-pdf doit
# repondre 401 avec le champ JSON "erreur" de la fonction (elle a demarre et
# lit ses en-tetes ; une erreur d'import donne 5xx, une reponse de la
# passerelle n'a pas ce champ). En cas d'echec du controle, de la copie ou du
# redemarrage (contre-verification R5, constat 2), la copie en echec est mise
# de cote (functions-echec-<horodatage>), la precedente remise, puis le
# service redemarre.
# Sorties : 0 copie verifiee ; 1 depot incomplet (rien n'est touche) ;
# 5 copie, redemarrage ou controle en echec, copie precedente remise ;
# 6 echec du retour arriere lui-meme (intervention manuelle, voir le message).
set -euo pipefail
DEPOT=${1:?depot requis}
PILE=${2:?pile requise}
URL=${3:-}
FONCTIONS="_shared iot-ingestion admin-utilisateurs document-pdf"
# Routes controlees : chemin sous /functions/v1.
CONTROLES="iot-ingestion/gps admin-utilisateurs document-pdf"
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

CORPS=""
remettre() {
  trap - ERR
  set +e
  [ -n "$CORPS" ] && rm -f "$CORPS"
  ECHEC="$PARENT/functions-echec-$HORO"
  if ! mv "$CIBLE" "$ECHEC" || ! cp -a "$AVANT" "$CIBLE"; then
    echo "ECHEC DU RETOUR ARRIERE : remettre a la main $AVANT dans $CIBLE puis redemarrer le service functions"
    exit 6
  fi
  (cd "$PILE" && docker compose restart functions >/dev/null)
  echo "ECHEC : copie precedente remise ($AVANT) ; copie en echec gardee dans $ECHEC"
  exit 5
}
trap remettre ERR

for f in $FONCTIONS; do
  rm -rf "${CIBLE:?}/$f"
  cp -r "$DEPOT/supabase/functions/$f" "$CIBLE/"
done
(cd "$PILE" && docker compose restart functions >/dev/null)
echo "fonctions copiees : $FONCTIONS ; service functions redemarre"

if [ -z "$URL" ]; then
  trap - ERR
  echo "controle HTTP non demande (pas d'adresse)"
  exit 0
fi
CORPS=$(mktemp)
for route in $CONTROLES; do
  CODE=000
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    CODE=$(curl -s -o "$CORPS" -w '%{http_code}' --max-time 20 -X POST "$URL/functions/v1/$route" || true)
    [ "$CODE" = 401 ] && grep -q '"erreur"' "$CORPS" && break
    sleep 5
  done
  echo "controle : POST $route sans cle -> HTTP $CODE (attendu 401 de la fonction)"
  if [ "$CODE" != 401 ] || ! grep -q '"erreur"' "$CORPS"; then
    remettre
  fi
done
rm -f "$CORPS"
trap - ERR
echo "FONCTIONS VERIFIEES"
