#!/usr/bin/env bash
# Controle d'ordre des migrations (T0-05, D-191).
# Toute migration ajoutee par la branche courante doit porter une version
# strictement superieure a la plus grande version presente sur la reference
# (origin/main par defaut). Sinon la production, qui applique tout fichier non
# encore passe, l'executerait dans un ordre different du rejeu.
# Usage : bash scripts/controle-ordre-migrations.sh [reference]
set -euo pipefail
cd "$(dirname "$0")/.."
REF="${1:-origin/main}"
if ! git rev-parse --verify -q "$REF" >/dev/null; then
  echo "Reference $REF introuvable : controle d'ordre non execute." >&2
  exit 0
fi
MAX_REF=$(git ls-tree --name-only "$REF" supabase/migrations/ | sed 's#.*/##' | grep -E '^[0-9]{14}_' | sort | tail -1 | cut -d_ -f1)
AJOUTEES=$(git diff --name-only --diff-filter=A "$REF"...HEAD -- supabase/migrations/ | sed 's#.*/##' || true)
NON_SUIVIES=$(git ls-files --others --exclude-standard supabase/migrations/ | sed 's#.*/##' || true)
STATUT=0
for f in $AJOUTEES $NON_SUIVIES; do
  v=${f%%_*}
  if [ ! "$v" \> "$MAX_REF" ]; then
    echo "::error::$f : version $v inferieure ou egale au maximum de $REF ($MAX_REF)"
    STATUT=1
  fi
done
[ "$STATUT" -eq 0 ] && echo "Ordre des migrations : conforme (maximum de $REF : $MAX_REF)"
exit "$STATUT"
