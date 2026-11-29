#!/usr/bin/env bash
# Audit de complexite : donnees lues dans une base ou les migrations de
# supabase/migrations ont ete rejouees (mesure executee, pas une lecture des
# fichiers SQL).
#   - matrice role x module REELLE (public.role_permissions, enum user_role) ;
#   - gabarits des fiches de saisie (public.v_fiches_gabarits), si la vue existe.
#
# Usage :
#   bash scripts/rejeu-migrations.sh --garder      # affiche le bilan et le nom du conteneur
#   bash docs/simplification/donnees/scripts/extraire-base-rejouee.sh <conteneur> "<bilan du rejeu>"
#   docker rm -f <conteneur>
#
# Le bilan est la ligne affichee par le rejeu (« Migrations : 194 passent,
# 0 echouent ») : il est recopie tel quel dans le champ `source`. Sans ce
# second argument, le bilan est relu dans test-results/rejeu-migrations.txt
# (attention : Playwright vide test-results au debut de chaque execution).
#
# Ecrit docs/simplification/donnees/matrice-roles.json et gabarits-fiches.json.
set -euo pipefail
export MSYS_NO_PATHCONV=1

NOM="${1:?nom du conteneur du rejeu (scripts/rejeu-migrations.sh --garder)}"
BILAN="${2:-}"
cd "$(dirname "$0")/../../../.."
# Dossier relatif : MSYS_NO_PATHCONV empeche la conversion de /tmp pour node.
TMP="docs/simplification/donnees/.extraction-$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

sql() { docker exec "$NOM" psql -U supabase_admin -h localhost -d postgres -X -q -tA -c "$1"; }

sql "select coalesce(json_agg(e.enumlabel order by e.enumsortorder), '[]') from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'user_role'" > "$TMP/roles.json"
sql "select coalesce(json_agg(m order by m), '[]') from (select distinct module as m from public.role_permissions) s" > "$TMP/modules.json"
sql "select coalesce(json_agg(json_build_object('role', role, 'module', module, 'can_view', can_view, 'can_create', can_create, 'can_edit', can_edit, 'can_delete', can_delete, 'can_approve', can_approve) order by role, module), '[]') from public.role_permissions" > "$TMP/droits.json"
sql "select coalesce(json_agg(r order by r), '[]') from (select distinct role::text as r from public.role_permissions) s" > "$TMP/roles_matrice.json"
if [ "$(sql "select to_regclass('public.v_fiches_gabarits') is not null")" = "t" ]; then
  sql "select coalesce(json_agg(json_build_object('type_fiche', type_fiche, 'code', code, 'version', version, 'nom', nom, 'orientation', orientation, 'sections', sections) order by code), '[]') from public.v_fiches_gabarits" > "$TMP/gabarits.json"
else
  echo "null" > "$TMP/gabarits.json"
fi

if [ -z "$BILAN" ]; then
  RAPPORT="test-results/rejeu-migrations.txt"
  NB_TOTAL=$(ls supabase/migrations/*.sql | wc -l | tr -d ' ')
  BILAN="$(grep -c '^OK ' "$RAPPORT") migrations appliquees sur $NB_TOTAL ($(grep -c '^ECHEC ' "$RAPPORT" || true) echec), derniere $(grep '^OK ' "$RAPPORT" | tail -1 | awk '{print $2}')"
fi
NB_FICHIERS=$(ls supabase/migrations/*.sql | wc -l | tr -d ' ')
DERNIER_FICHIER=$(ls supabase/migrations/*.sql | sort | tail -1 | xargs basename)
SHA=$(git rev-parse --short HEAD)

node docs/simplification/donnees/scripts/ecrire-base-rejouee.mjs "$TMP" "$BILAN" "$NB_FICHIERS" "$DERNIER_FICHIER" "$SHA"
