#!/usr/bin/env bash
# Met l'instance de RECETTE au niveau d'un commit (D-208) : migrations + pgTAP
# sur sigtb-recette-db, puis interface construite avec l'adresse et la cle
# publique de la recette. Ne touche ni la production ni les donnees de recette
# (migrations additives seulement). A lancer depuis un checkout propre du
# commit voulu (en general origin/main), sous Git Bash.
# Usage : SIGTB_HOTE=root@<adresse> SIGTB_RECETTE_URL=https://<recette> [SIGTB_CLE=<cle>] \n#           bash deploy/vps/recette/mettre-a-niveau.sh
# Erratum du 2026-12-07 (D-070) : l'adresse du serveur et celle de la recette
# etaient ecrites ici ; elles sont desormais lues dans l'environnement.
set -euo pipefail
: "${SIGTB_HOTE:?SIGTB_HOTE requis (utilisateur@adresse du serveur ; jamais dans le depot)}"
: "${SIGTB_CLE:=$HOME/.ssh/infranet_vps}"
: "${SIGTB_RECETTE_URL:?SIGTB_RECETTE_URL requis (adresse https de la recette)}"
H=$SIGTB_HOTE
O=(-i "$SIGTB_CLE" -o BatchMode=yes -o IdentitiesOnly=yes)
URL=$SIGTB_RECETTE_URL
T=$(mktemp -d)
SHA=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain -- supabase src public)" ] || { echo "Checkout modifie : arret"; exit 1; }
echo "== depot $SHA vers la recette"
git -c core.autocrlf=false archive --format=tar.gz -o "$T/depot.tar.gz" HEAD
scp -q "${O[@]}" "$T/depot.tar.gz" $H:/tmp/depot-recette-$SHA.tar.gz
ssh "${O[@]}" $H "set -e; D=/opt/sigtb-recette/depot/$SHA; mkdir -p \$D && tar -xzf /tmp/depot-recette-$SHA.tar.gz -C \$D && rm /tmp/depot-recette-$SHA.tar.gz
  cp /opt/sigtb-recette/outils/appliquer-migrations.sh \$D/deploy/vps/appliquer-migrations-recette.sh
  grep -q '^CONTENEUR=sigtb-recette-db\$' \$D/deploy/vps/appliquer-migrations-recette.sh
  bash \$D/deploy/vps/appliquer-migrations-recette.sh --tests > /opt/sigtb-recette/migr-$SHA.log 2>&1 || true
  grep -E '^(Migrations|ECHEC)|not ok' /opt/sigtb-recette/migr-$SHA.log || true
  echo \"fichiers pgTAP OK : \$(grep -cE '^OK ' /opt/sigtb-recette/migr-$SHA.log)\"
  ! grep -qE '^ECHEC|not ok|^psql:.*ERROR' /opt/sigtb-recette/migr-$SHA.log || { echo 'ARRET : migration ou pgTAP en echec sur la recette'; exit 3; }"
echo "== fonctions Edge (copie precedente conservee, controle 401)"
ssh "${O[@]}" $H "bash /opt/sigtb-recette/depot/$SHA/deploy/vps/copier-fonctions.sh /opt/sigtb-recette/depot/$SHA /opt/sigtb-recette/pile $URL"
echo "== tache planifiee de purge du journal brut GPS (R5, D-282 ; copie precedente conservee)"
HORO=$(date -u +%Y%m%dT%H%M%SZ)
ssh "${O[@]}" $H "set -e; F=/etc/cron.d/sigtb-recette-gps-bruts; [ -e \$F ] && cp -a \$F /root/sigtb-recette-gps-bruts.avant-$HORO; install -m 644 /opt/sigtb-recette/depot/$SHA/deploy/vps/cron/sigtb-recette-gps-bruts \$F && echo \"tache installee : \$F\""
echo "== interface"
ANON=$(ssh "${O[@]}" $H "grep '^ANON_KEY=' /opt/sigtb-recette/pile/.env | cut -d= -f2-")
[ -n "$ANON" ]
node scripts/copier-ocr.mjs > "$T/ocr.log" 2>&1 || { cat "$T/ocr.log"; echo "ARRET : moteur OCR absent (npm ci ?)"; exit 1; }
VITE_SUPABASE_URL=$URL VITE_SUPABASE_ANON_KEY="$ANON" NODE_OPTIONS=--max-old-space-size=4096 \
  npx vite build --outDir "$T/dist" --emptyOutDir > "$T/build.log" 2>&1 || { tail -20 "$T/build.log"; exit 1; }
unset ANON
grep -rlq "sigtb.infranetgn.com" "$T/dist/assets" && { echo "ARRET : adresse de production dans le bundle"; exit 1; } || true
tar --force-local -czf "$T/web.tar.gz" -C "$T/dist" .
scp -q "${O[@]}" "$T/web.tar.gz" $H:/tmp/web-recette-$SHA.tar.gz
ssh "${O[@]}" $H "set -e; P=\$(readlink /opt/sigtb-recette/web/current); mkdir -p /opt/sigtb-recette/web/releases/$SHA && tar -xzf /tmp/web-recette-$SHA.tar.gz -C /opt/sigtb-recette/web/releases/$SHA && rm /tmp/web-recette-$SHA.tar.gz && ln -sfn /opt/sigtb-recette/web/releases/$SHA /opt/sigtb-recette/web/current && echo \"release precedente : \$P\""
echo "== controle : HTTP $(curl -s -o /dev/null -w '%{http_code}' --max-time 20 $URL/) ; bundle $(curl -s --max-time 20 $URL/ | grep -o 'assets/index-[A-Za-z0-9_-]*\.js' | head -1)"
rm -rf "$T"
echo "RECETTE A NIVEAU : $SHA (journal pgTAP : /opt/sigtb-recette/migr-$SHA.log)"
