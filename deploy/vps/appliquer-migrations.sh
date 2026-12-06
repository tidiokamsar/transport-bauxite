#!/usr/bin/env bash
# Applique les migrations du depot a la base SIGTB du VPS (D-017).
# Usage (root, sur le serveur) : bash deploy/vps/appliquer-migrations.sh [--tests]
#   SIGTB_CONTENEUR=sigtb-recette-db : repetition sur la base de recette (lot R0)
#
# Chaque fichier de supabase/migrations non encore applique est execute
# dans sa propre transaction (arret au premier echec), puis enregistre dans
# supabase_migrations.schema_migrations, la table utilisee par la CLI
# Supabase. --tests lance ensuite les tests pgTAP (chacun dans une
# transaction annulee : aucune donnee ne reste).
set -euo pipefail

DEPOT="$(cd "$(dirname "$0")/../.." && pwd)"
CONTENEUR="${SIGTB_CONTENEUR:-sigtb-db}"
TESTS=0
[ "${1:-}" = "--tests" ] && TESTS=1

psql_admin() { docker exec -i "$CONTENEUR" psql -U supabase_admin -d postgres -X -q "$@"; }

psql_admin -v ON_ERROR_STOP=1 <<'SQL'
CREATE SCHEMA IF NOT EXISTS supabase_migrations;
CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
  version text PRIMARY KEY,
  statements text[],
  name text
);
SQL

docker exec "$CONTENEUR" rm -rf /tmp/sigtb
docker exec "$CONTENEUR" mkdir -p /tmp/sigtb
docker cp "$DEPOT/supabase/migrations" "$CONTENEUR":/tmp/sigtb/migrations >/dev/null
docker cp "$DEPOT/supabase/tests" "$CONTENEUR":/tmp/sigtb/tests >/dev/null

# Controle d'ordre (T0-05, D-191) : une migration non appliquee dont la version
# est inferieure a la plus grande version deja enregistree s'appliquerait dans
# un ordre different du rejeu. Le script s'arrete avant d'appliquer quoi que ce
# soit ; la migration doit etre renommee au-dela du maximum present.
MAX_APPLIQUEE=$(psql_admin -tA -c "select coalesce(max(version), '') from supabase_migrations.schema_migrations")
if [ -n "$MAX_APPLIQUEE" ]; then
  HORS_ORDRE=""
  for chemin in $(ls "$DEPOT"/supabase/migrations/*.sql | sort); do
    f=$(basename "$chemin"); version=${f%%_*}
    [ "$version" \< "$MAX_APPLIQUEE" ] || continue
    deja=$(psql_admin -tA -c "select 1 from supabase_migrations.schema_migrations where version = '$version'")
    [ "$deja" = "1" ] || HORS_ORDRE="$HORS_ORDRE $f"
  done
  if [ -n "$HORS_ORDRE" ]; then
    echo "ARRET : migration(s) non appliquee(s) anterieure(s) a $MAX_APPLIQUEE :$HORS_ORDRE" >&2
    echo "Renommer au-dela de la plus grande version appliquee ; rien n'a ete applique." >&2
    exit 3
  fi
fi

APPLIQUEES=0
# Une version portee par plusieurs fichiers (doublon historique 20270113100000,
# lot R0) : quand elle n'est pas encore enregistree, tous ses fichiers sont
# appliques, dans l'ordre du rejeu, et la version n'est enregistree qu'apres
# le dernier d'entre eux. Un echec au milieu laisse la version non
# enregistree : la relance reapplique le groupe (fichiers idempotents).
mapfile -t FICHIERS < <(ls "$DEPOT"/supabase/migrations/*.sql | sort)
VERSION_APPLIQUEE_ICI=""
NOM_VERSION=""
for ((i = 0; i < ${#FICHIERS[@]}; i++)); do
  f=$(basename "${FICHIERS[$i]}")
  version=${f%%_*}
  nom=${f#*_}; nom=${nom%.sql}
  if [ "$version" != "$VERSION_APPLIQUEE_ICI" ]; then
    deja=$(psql_admin -tA -c "select 1 from supabase_migrations.schema_migrations where version = '$version'")
    [ "$deja" = "1" ] && continue
    VERSION_APPLIQUEE_ICI=$version
    NOM_VERSION=$nom
  fi
  echo "Application de $f"
  psql_admin -1 -v ON_ERROR_STOP=1 -f "/tmp/sigtb/migrations/$f" >/dev/null
  APPLIQUEES=$((APPLIQUEES + 1))
  suivante=""
  if [ $((i + 1)) -lt ${#FICHIERS[@]} ]; then
    g=$(basename "${FICHIERS[$((i + 1))]}"); suivante=${g%%_*}
  fi
  if [ "$suivante" != "$version" ]; then
    psql_admin -v ON_ERROR_STOP=1 -c \
      "insert into supabase_migrations.schema_migrations (version, name) values ('$version', '$NOM_VERSION')"
  fi
done
echo "Migrations appliquees : $APPLIQUEES"

# Bucket prive et politiques des pieces jointes (D-083) : poses par la
# migration 20261121200000 si les tables storage existent deja, sinon ici,
# des que le service storage les a creees. Idempotent.
if [ "$(psql_admin -tA -c "select to_regprocedure('public.configurer_stockage_pieces()') is not null")" = "t" ]; then
  echo "Stockage des pieces : $(psql_admin -tA -c "select public.configurer_stockage_pieces()" 2>/dev/null | tail -1)"
fi

# PostgREST relit le schema.
psql_admin -c "NOTIFY pgrst, 'reload schema'" >/dev/null

if [ "$TESTS" -eq 1 ]; then
  STATUT=0
  for t in "$DEPOT"/supabase/tests/database/*.test.sql; do
    n=$(basename "$t")
    code_test=0
    sortie=$(docker exec "$CONTENEUR" psql -U postgres -d postgres -X -q -t -f "/tmp/sigtb/tests/database/$n" 2>&1) || code_test=$?
    nb_ok=$(grep -cE '^\s*ok [0-9]+' <<< "$sortie" || true)
    # Comme le rejeu (scripts/rejeu-migrations.sh) : un fichier sans aucune
    # assertion executee (psql: error, conteneur absent) ou une sortie non
    # nulle de psql est un echec, jamais « 0 assertions » OK (revue R0).
    if [ "$code_test" -ne 0 ] || [ "$nb_ok" -eq 0 ] || grep -qE '^\s*not ok|ERROR|FATAL|psql: error|# Looks like' <<< "$sortie"; then
      echo "ECHEC $n"; grep -E '^\s*not ok|^\s*#|ERROR|FATAL|psql: error|Error response' <<< "$sortie" | sed 's/^/    /' || true; STATUT=1
    else
      echo "OK    $n : $nb_ok assertions"
    fi
  done
  exit "$STATUT"
fi
