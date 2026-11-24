#!/usr/bin/env bash
# Chargement du jeu d'exemple Sangaredi J1/J2 (scripts/donnees-exemple-recette.sql).
# A lancer en root SUR LE SERVEUR, depuis une copie du depot :
#   bash scripts/charger-exemple.sh                       # recette (defaut) : sigtb-recette-db
#   CIBLE=production CONFIRMER_PRODUCTION=oui bash scripts/charger-exemple.sh
#                                                         # production : sigtb-db, sauvegarde prealable obligatoire
# Idempotent : si le jeu est deja present, rien n'est fait.
# Purge : production -> deploy/vps/demo/demo.sh apercu puis purger ;
#         recette    -> purger.sql dans sigtb-recette-db (voir docs/guides/donnees-exemple-recette.md).
set -euo pipefail

ICI="$(cd "$(dirname "$0")" && pwd)"
SQL="${SQL:-$ICI/donnees-exemple-recette.sql}"
CIBLE="${CIBLE:-recette}"

case "$CIBLE" in
  recette)
    CONTENEUR=sigtb-recette-db ;;
  production)
    [ "${CONFIRMER_PRODUCTION:-}" = oui ] || { echo "Production refusee : CONFIRMER_PRODUCTION=oui requis" >&2; exit 3; }
    CONTENEUR=sigtb-db ;;
  *) echo "CIBLE inconnue : $CIBLE (recette ou production)" >&2; exit 2 ;;
esac

[ -f "$SQL" ] || { echo "Fichier SQL introuvable : $SQL" >&2; exit 2; }
# Le conteneur doit exister, tourner, et porter exactement le nom attendu.
NOM="$(docker inspect -f '{{.Name}} {{.State.Running}}' "$CONTENEUR" 2>/dev/null || true)"
[ "$NOM" = "/$CONTENEUR true" ] || { echo "Conteneur $CONTENEUR absent ou arrete ($NOM)" >&2; exit 4; }
if [ "$CIBLE" = recette ]; then
  # Garde-fou : la recette ne doit jamais etre le conteneur de production.
  docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$CONTENEUR" | grep -qx 'sigtb-recette' \
    || { echo "$CONTENEUR n'appartient pas au projet compose sigtb-recette : arret" >&2; exit 4; }
fi

if [ "$CIBLE" = production ]; then
  echo "Sauvegarde prealable de la production..."
  bash /opt/sigtb/outils/sauvegarder.sh || { echo "Sauvegarde echouee : chargement annule" >&2; exit 5; }
fi

echo "Cible : $CIBLE ($CONTENEUR)"
debut=$(date +%s)
docker exec -i "$CONTENEUR" psql -U supabase_admin -d postgres -X -q -v ON_ERROR_STOP=1 -1 -f - < "$SQL"
echo "Duree : $(( $(date +%s) - debut )) s"
