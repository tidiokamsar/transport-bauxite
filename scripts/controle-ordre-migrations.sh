#!/usr/bin/env bash
# Controle d'ordre des migrations (T0-05, D-191).
# Toute migration ajoutee par la branche courante doit porter une version
# strictement superieure a la plus grande version presente sur la reference
# (origin/main par defaut). Sinon la production, qui applique tout fichier non
# encore passe, l'executerait dans un ordre different du rejeu.
# Usage : bash scripts/controle-ordre-migrations.sh [reference]
set -euo pipefail
cd "$(dirname "$0")/.."
# Versions en double (lot R0, 2026-12-06) : deploy/vps/appliquer-migrations.sh
# enregistre une version une seule fois ; deux fichiers de meme version
# divergent entre le rejeu et une base deja en service. Seul le doublon
# historique 20270113100000 est tolere, avec exactement ses deux fichiers
# (corrige par 20270116090000). Controle independant de la reference.
DOUBLONS_STATUT=0
for v in $(ls supabase/migrations/ | grep -E '^[0-9]{14}_' | cut -d_ -f1 | sort | uniq -d || true); do
  n=$(ls supabase/migrations/ | grep -c "^${v}_")
  if [ "$v" = "20270113100000" ] && [ "$n" -eq 2 ]; then continue; fi
  echo "::error::version $v portee par $n fichiers de supabase/migrations"
  DOUBLONS_STATUT=1
done
for f in $(ls supabase/migrations/ | grep -vE '^[0-9]{14}_.+\.sql$' || true); do
  echo "::error::$f : nom hors convention <AAAAMMJJHHMMSS>_<nom>.sql"
  DOUBLONS_STATUT=1
done

REF="${1:-origin/main}"
if ! git rev-parse --verify -q "$REF" >/dev/null; then
  echo "Reference $REF introuvable : controle d'ordre non execute (doublons controles)." >&2
  exit "$DOUBLONS_STATUT"
fi
MAX_REF=$(git ls-tree --name-only "$REF" supabase/migrations/ | sed 's#.*/##' | grep -E '^[0-9]{14}_' | sort | tail -1 | cut -d_ -f1)
if ! BASE=$(git merge-base "$REF" HEAD 2>/dev/null); then
  echo "::error::base commune introuvable avec $REF (clone superficiel ?) : git fetch --unshallow" >&2
  exit 1
fi
AJOUTEES=$(git diff --name-only --no-renames --diff-filter=A "$BASE" HEAD -- supabase/migrations/ | sed 's#.*/##' || true)
INDEXEES=$(git diff --cached --name-only --no-renames --diff-filter=A -- supabase/migrations/ | sed 's#.*/##' || true)
NON_SUIVIES=$(git ls-files --others --exclude-standard supabase/migrations/ | sed 's#.*/##' || true)
STATUT=$DOUBLONS_STATUT
for f in $(printf "%s\n" $AJOUTEES $INDEXEES $NON_SUIVIES | sort -u); do
  v=${f%%_*}
  if [ ! "$v" \> "$MAX_REF" ]; then
    echo "::error::$f : version $v inferieure ou egale au maximum de $REF ($MAX_REF)"
    STATUT=1
  fi
done
[ "$STATUT" -eq 0 ] && echo "Ordre des migrations : conforme (maximum de $REF : $MAX_REF ; aucune version en double hors doublon historique)"
exit "$STATUT"
