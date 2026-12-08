#!/usr/bin/env bash
# Pile de RECETTE SIGTB (D-069 reponse 3), separee de la production.
# Conteneurs sigtb-recette-*, projet compose sigtb-recette, port 127.0.0.1:8300,
# donnees dans /opt/sigtb-recette. Ne touche jamais /opt/sigtb ni sigtb-*.
set -euo pipefail
DEPOT=$1
BASE=/opt/sigtb-recette
PILE=$BASE/pile
OFFICIEL=/opt/sigtb/officiel   # modele officiel, lecture seule
DOMAINE=${SIGTB_RECETTE_DOMAINE:?SIGTB_RECETTE_DOMAINE requis (nom de la recette ; jamais dans le depot)}
mkdir -p "$PILE" "$BASE/web/releases" "$BASE/sauvegardes" "$BASE/outils"
chmod 700 "$PILE" "$BASE/sauvegardes"
sed -e 's/^name: sigtb$/name: sigtb-recette/' -e 's/container_name: sigtb-/container_name: sigtb-recette-/' \
  "$DEPOT/deploy/vps/docker-compose.yml" > "$PILE/docker-compose.yml"
grep -q '^name: sigtb-recette$' "$PILE/docker-compose.yml"
! grep -E 'container_name: sigtb-[a-z]' "$PILE/docker-compose.yml" | grep -v sigtb-recette-
mkdir -p "$PILE/volumes/api" "$PILE/volumes/db" "$PILE/volumes/functions"
cp -r "$OFFICIEL/docker/volumes/api/envoy" "$PILE/volumes/api/"
for f in realtime.sql webhooks.sql roles.sql jwt.sql _supabase.sql logs.sql pooler.sql; do
  cp "$OFFICIEL/docker/volumes/db/$f" "$PILE/volumes/db/$f"; done
cp -r "$OFFICIEL/docker/volumes/functions/main" "$PILE/volumes/functions/"
cp "$OFFICIEL/docker/volumes/functions/deno.jsonc" "$PILE/volumes/functions/"
# `_shared` : code commun des fonctions (revue R5, B1 ; liste de copier-fonctions.sh).
for fonction in _shared iot-ingestion admin-utilisateurs document-pdf; do
  rm -rf "$PILE/volumes/functions/$fonction"; cp -r "$DEPOT/supabase/functions/$fonction" "$PILE/volumes/functions/"; done
if [ ! -f "$PILE/.env" ]; then
  cp "$OFFICIEL/docker/.env.example" "$PILE/.env"; chmod 600 "$PILE/.env"
  ( cd "$PILE" && sh "$OFFICIEL/docker/utils/generate-keys.sh" --update-env >/dev/null )
  rm -f "$PILE/.env.old"
  regler() { sed -i "s|^$1=.*$|$1=$2|" "$PILE/.env"; grep -q "^$1=" "$PILE/.env" || echo "$1=$2" >> "$PILE/.env"; }
  regler SUPABASE_PUBLIC_URL "https://$DOMAINE"
  regler API_EXTERNAL_URL "https://$DOMAINE/auth/v1"
  regler SITE_URL "https://$DOMAINE"
  regler ADDITIONAL_REDIRECT_URLS ""
  regler DISABLE_SIGNUP true
  regler ENABLE_ANONYMOUS_USERS false
  regler ENABLE_PHONE_SIGNUP false
  regler ENABLE_PHONE_AUTOCONFIRM false
  regler FUNCTIONS_VERIFY_JWT false
  regler PGRST_DB_SCHEMAS public
  regler SIGTB_API_PORT 8300
  echo "Secrets de recette generes (600), non affiches."
fi
# Garde : la recette n'a aucun secret commun avec la production.
for k in JWT_SECRET POSTGRES_PASSWORD ANON_KEY SERVICE_ROLE_KEY; do
  a=$(grep "^$k=" "$PILE/.env" | cut -d= -f2-); b=$(grep "^$k=" /opt/sigtb/pile/.env | cut -d= -f2-)
  [ "$a" != "$b" ] || { echo "ARRET : $k identique a la production"; exit 3; }
done
cd "$PILE"
docker compose up -d --remove-orphans 2>&1 | tail -3
for _ in $(seq 1 60); do
  etat=$(docker compose ps --format '{{.Service}}={{.Health}}' | sort | tr '\n' ' ')
  if ! grep -qE '=(starting|unhealthy)' <<< "$etat" && grep -q 'api-gw=healthy' <<< "$etat"; then break; fi
  sleep 5; done
docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
