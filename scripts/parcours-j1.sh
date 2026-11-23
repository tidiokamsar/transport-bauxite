#!/usr/bin/env bash
# Parcours J1 de bout en bout contre une vraie base (lot T3, T3-12 / T3-13 ;
# D-069 reponse 3). Rejoue toutes les migrations dans le conteneur jetable du
# rejeu (scripts/rejeu-migrations.sh --garder), puis execute
# scripts/parcours-j1.sql : comptes de test aux roles reels, jeton simule par
# request.jwt.claims, role `authenticated`, fonctions serveur uniquement.
# Jamais contre la production : le script refuse tout conteneur dont le nom
# ne commence pas par `sigtb-rejeu-`.
#
# Usage : bash scripts/parcours-j1.sh [--conteneur NOM] [--garder]
#   --conteneur NOM  reutilise un conteneur de rejeu deja pret (sinon rejeu complet)
#   --garder         laisse le conteneur en place pour inspection
# Rapport : test-results/parcours-j1.txt. Code de sortie 1 si une etape echoue.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

CONTENEUR=""
GARDER=0
while [ $# -gt 0 ]; do
  case "$1" in
    --conteneur) CONTENEUR="${2:-}"; shift 2 ;;
    --garder) GARDER=1; shift ;;
    *) echo "Option inconnue : $1" >&2; exit 2 ;;
  esac
done

RAPPORT="test-results/parcours-j1.txt"
mkdir -p test-results
debut=$(date +%s)
debut_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)

if [ -z "$CONTENEUR" ]; then
  sortie_rejeu=$(bash scripts/rejeu-migrations.sh --garder 2>&1)
  code_rejeu=$?
  echo "$sortie_rejeu" | grep -E "^(Image|Migrations|::error)" || true
  CONTENEUR=$(sed -n 's/^Conteneur conserve : \([^ ]*\).*/\1/p' <<< "$sortie_rejeu")
  if [ "$code_rejeu" -ne 0 ] || [ -z "$CONTENEUR" ]; then
    echo "::error::rejeu des migrations en echec : parcours impossible" >&2
    [ -n "$CONTENEUR" ] && docker rm -f "$CONTENEUR" >/dev/null 2>&1
    exit 1
  fi
  CREE=1
else
  CREE=0
fi
case "$CONTENEUR" in
  sigtb-rejeu-*) ;;
  *) echo "::error::conteneur $CONTENEUR refuse : seul un conteneur jetable sigtb-rejeu-* est admis" >&2; exit 2 ;;
esac

nettoyer() {
  if [ "$GARDER" -eq 0 ] && [ "$CREE" -eq 1 ]; then
    docker rm -f "$CONTENEUR" >/dev/null 2>&1 || true
  elif [ "$GARDER" -eq 1 ]; then
    echo "Conteneur conserve : $CONTENEUR (docker rm -f $CONTENEUR pour le supprimer)"
  fi
}
trap nettoyer EXIT

docker cp scripts/parcours-j1.sql "$CONTENEUR":/rejeu/parcours-j1.sql >/dev/null || exit 1
t_parcours=$(date +%s)
sortie=$(docker exec "$CONTENEUR" psql -U postgres -h localhost -d postgres -X -q -f /rejeu/parcours-j1.sql 2>&1)
duree_parcours=$(( $(date +%s) - t_parcours ))
etapes=$(sed -n '/^===ETAPES===$/,/^===FIN===$/p' <<< "$sortie" | grep -vE '^===')
# Erreurs hors etapes (syntaxe du script, conteneur disparu) : jamais un faux vert.
erreurs_script=$(grep -E '^(psql:|ERROR)' <<< "$sortie" || true)

nb=$(grep -c '|' <<< "$etapes" || true)
nb_ko=$(grep -c '^[0-9.]*|ECHEC|' <<< "$etapes" || true)
duree=$(( $(date +%s) - debut ))
sha=$(git rev-parse --short HEAD 2>/dev/null || echo inconnu)

{
  echo "Parcours J1 contre une vraie base (conteneur jetable du rejeu)"
  echo "Date (UTC) : $debut_iso ; commit : $sha ; conteneur : $CONTENEUR"
  echo "Duree totale : ${duree} s (dont parcours ${duree_parcours} s) ; etapes : $nb ; echecs : $nb_ko"
  echo
  echo "n | statut | acteur | ms | etape | preuve ou erreur"
  echo "$etapes"
  if [ -n "$erreurs_script" ]; then
    echo
    echo "Erreurs hors etapes :"
    echo "$erreurs_script"
  fi
} > "$RAPPORT"
cat "$RAPPORT"

if [ "$nb" -eq 0 ] || [ "$nb_ko" -gt 0 ] || [ -n "$erreurs_script" ]; then
  exit 1
fi
exit 0
