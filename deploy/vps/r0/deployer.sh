#!/usr/bin/env bash
# Lot R0 du recentrage (2026-12-06) : mise en ligne de main sur le VPS SIGTB.
# Prepare par Claude, LANCE PAR LE PROPRIETAIRE (mandat du 5 decembre,
# section 9 : aucun deploiement en production sans lui ; reponse du
# proprietaire du 2026-12-06 : « Je prepare, vous lancez »).
#
# Corrige les deux defauts constates en R0 :
#   - l'interface en ligne est une ancienne compilation (index.html du
#     2026-11-29 06:03) : la compilation est refaite ici depuis main, et le
#     controle apres compare ce que sert le site a la compilation
#     (verifier-front.sh) ; en cas d'ecart, l'interface precedente est remise
#     automatiquement ;
#   - la version 20270114110000 (matrice des roles, D-275) n'est pas
#     enregistree : elle l'est avant les migrations (sinon le script
#     d'application s'arrete sur le controle d'ordre).
#
# Usage, depuis la racine d'une copie propre, extraite sur la version a
# mettre en ligne, sur un poste qui a la cle SSH du serveur (l'adresse du
# serveur n'est jamais dans le depot) :
#   git fetch --tags origin && git checkout <version repetee en recette>
#   SIGTB_HOTE=root@<adresse> SIGTB_CLE=~/.ssh/<cle> SIGTB_CIBLE=<version> bash deploy/vps/r0/deployer.sh
# SIGTB_CIBLE : etiquette ou commit repete en recette (par defaut origin/main,
# c'est-a-dire tout ce qui est fusionne au moment du lancement). La copie doit
# etre exactement sur cette version, et la version doit etre fusionnee dans
# main (ancetre de origin/main).
#
# Etapes : 0 controles locaux ; 1 compilation de l'interface (avant toute
# ecriture sur le serveur : un echec ne laisse rien a moitie fait) ;
# 2 sauvegarde verifiee ; 3 depot sur le serveur ; 4 enregistrement de la
# matrice ; 5 migrations et pgTAP sur la base du serveur ; 5 bis fonctions
# Edge (copier-fonctions.sh, controle 401) ; 5 ter tache de purge du
# journal brut GPS (cron/sigtb-gps-bruts) ; 6 mise en ligne,
# release precedente conservee ; 7 controle apres, retour arriere
# automatique de l'interface si le controle echoue.
#
# Sorties : 0 mise en ligne verifiee ; 1 arret avant toute ecriture ou
# sauvegarde non verifiee ; 2 migrations ou tests en echec (interface
# inchangee) ; 3 compilation non conforme (role JWT) ; 4 controle apres en
# echec, interface precedente remise ; 5 fonctions Edge en echec (copie
# precedente des fonctions remise, interface inchangee).
#
# Retour arriere manuel :
#   interface : ssh ... "ln -sfn <release precedente affichee> /opt/sigtb/web/current"
#   base      : bash deploy/vps/restaurer.sh avec la sauvegarde affichee a l'etape 2
#               (decision du proprietaire : efface les saisies faites depuis).
# Les assets des releases precedentes sont recopies (cp -n) pour les
# navigateurs qui ont encore l'ancien index.html ; ils ne sont jamais purges
# par ce script (une purge est une suppression : decision du proprietaire).
set -euo pipefail

: "${SIGTB_HOTE:?SIGTB_HOTE requis (utilisateur@adresse du serveur)}"
: "${SIGTB_CLE:?SIGTB_CLE requis (chemin de la cle SSH)}"
URL=https://sigtb.infranetgn.com
O=(-i "$SIGTB_CLE" -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=30)
distant() { ssh "${O[@]}" "$SIGTB_HOTE" "$@"; }
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
HORO=$(date -u +%Y%m%dT%H%M%SZ)

echo "== 0. controles locaux"
git fetch -q --tags origin
CIBLE="${SIGTB_CIBLE:-origin/main}"
SHA=$(git rev-parse --short HEAD)
CIBLE_SHA=$(git rev-parse --verify -q "$CIBLE^{commit}") || { echo "ARRET : version $CIBLE introuvable"; exit 1; }
[ "$(git rev-parse HEAD)" = "$CIBLE_SHA" ] || { echo "ARRET : la copie n'est pas sur $CIBLE (git checkout $CIBLE)"; exit 1; }
git merge-base --is-ancestor "$CIBLE_SHA" origin/main || { echo "ARRET : $CIBLE n'est pas fusionnee dans main"; exit 1; }
[ -z "$(git status --porcelain -- supabase src public deploy scripts)" ] \
  || { echo "ARRET : copie modifiee ou fichiers non suivis :"; git status --porcelain -- supabase src public deploy scripts; exit 1; }
bash scripts/controle-ordre-migrations.sh
NB_TESTS=$(git ls-files 'supabase/tests/database/*.test.sql' | wc -l | tr -d ' ')
echo "version $CIBLE ($SHA) ; $NB_TESTS fichiers pgTAP attendus"

echo "== 1. compilation de l'interface (lecture seule sur le serveur)"
ANON=$(distant "grep '^ANON_KEY=' /opt/sigtb/pile/.env | cut -d= -f2-")
[ -n "$ANON" ] || { echo "ARRET : cle publique introuvable"; exit 1; }
node scripts/copier-ocr.mjs > "$TMPD/ocr.log" 2>&1 || { tail -20 "$TMPD/ocr.log"; echo "ARRET : copie OCR"; exit 1; }
VITE_SUPABASE_URL=$URL VITE_SUPABASE_ANON_KEY="$ANON" NODE_OPTIONS=--max-old-space-size=4096 \
  npx vite build --outDir dist-vps --emptyOutDir > "$TMPD/build.log" 2>&1 || { tail -20 "$TMPD/build.log"; echo "ARRET : compilation"; exit 1; }
unset ANON
node -e "
const fs=require('fs'),p=require('path');const roles=new Set();
for(const f of fs.readdirSync('dist-vps/assets')){const t=fs.readFileSync(p.join('dist-vps/assets',f),'utf8');
for(const m of t.matchAll(/eyJ[A-Za-z0-9_-]+\.(eyJ[A-Za-z0-9_-]+)\.[A-Za-z0-9_-]+/g)){roles.add(JSON.parse(Buffer.from(m[1],'base64url')).role)}}
const r=[...roles];console.log('roles JWT de la compilation :',r.join(','));if(r.length!==1||r[0]!=='anon'){process.exit(3)}"
ENTREE=$(sed -n -E 's#.*<script[^>]*type="module"[^>]*src="/?(assets/[^"]+\.js)".*#\1#p' dist-vps/index.html | sed -n 1p)
[ -n "$ENTREE" ] && [ -f "dist-vps/$ENTREE" ] || { echo "ARRET : point d'entree introuvable dans dist-vps/index.html"; exit 1; }
echo "point d'entree compile : $ENTREE"

echo "== 2. sauvegarde"
if ! distant "cmp -s /opt/sigtb/outils/sauvegarder.sh -" < deploy/vps/sauvegarder.sh; then
  echo "ATTENTION : /opt/sigtb/outils/sauvegarder.sh differe de deploy/vps/sauvegarder.sh (copie du serveur utilisee)"
fi
SAUVEGARDE=$(distant "bash /opt/sigtb/outils/sauvegarder.sh > /tmp/sauvegarde-$SHA.log 2>&1 && ls -t /opt/sigtb/sauvegardes/sigtb-*.dump | head -1") \
  || { echo "ARRET : sauvegarde en echec ; fin du journal :"; distant "tail -20 /tmp/sauvegarde-$SHA.log" || true; exit 1; }
distant "test -s '$SAUVEGARDE' && cd /opt/sigtb/sauvegardes && sha256sum -c '$(basename "$SAUVEGARDE").sha256' >/dev/null && docker exec -i sigtb-db pg_restore --list < '$SAUVEGARDE' >/dev/null" \
  || { echo "ARRET : sauvegarde non verifiee"; exit 1; }
echo "sauvegarde verifiee (somme et sommaire lisibles ; restauration non rejouee ici) : $SAUVEGARDE"

echo "== 3. depot sur le serveur"
git -c core.autocrlf=false archive --format=tar.gz -o "$TMPD/depot.tar.gz" HEAD
scp -q "${O[@]}" "$TMPD/depot.tar.gz" "$SIGTB_HOTE:/tmp/depot-$SHA.tar.gz"
distant "set -e; D=/opt/sigtb/depot/$SHA; [ -e \$D ] && D=\$D-$HORO; mkdir -p \$D && tar --no-same-owner -xzf /tmp/depot-$SHA.tar.gz -C \$D && rm /tmp/depot-$SHA.tar.gz && ln -sfn \$D /opt/sigtb/depot/courant"

echo "== 4. enregistrement de la matrice des roles (D-275)"
distant "cd /opt/sigtb/depot/courant && CONFIRMER=oui bash deploy/vps/r0/enregistrer-matrice-roles.sh sigtb-db"

echo "== 5. migrations et pgTAP sur la base du serveur"
distant "cd /opt/sigtb/depot/courant && bash deploy/vps/appliquer-migrations.sh --tests" > "$TMPD/migrations.log" 2>&1 || true
grep -E '^Migrations|^ECHEC|not ok|ERROR|FATAL|psql: error|ARRET' "$TMPD/migrations.log" | head -40 || true
NB_OK=$(grep -c '^OK ' "$TMPD/migrations.log" || true)
if grep -qE '^ECHEC|not ok|ERROR|FATAL|psql: error|ARRET' "$TMPD/migrations.log" \
   || ! grep -q '^Migrations appliquees' "$TMPD/migrations.log" \
   || grep -qE '^OK .* : 0 assertions' "$TMPD/migrations.log" \
   || [ "$NB_OK" != "$NB_TESTS" ]; then
  echo "ARRET : migrations ou tests en echec ($NB_OK fichiers verts sur $NB_TESTS) ; interface inchangee. Sauvegarde : $SAUVEGARDE"
  exit 2
fi
echo "pgTAP : $NB_OK fichiers verts sur $NB_TESTS"

echo "== 5 bis. fonctions Edge (copie precedente conservee, controle 401)"
# Revue R5 (B1, 2026-12-08) : les fonctions n'etaient copiees que par
# installer.sh ; une mise a niveau laissait l'ancienne copie (sans `_shared`).
distant "bash /opt/sigtb/depot/courant/deploy/vps/copier-fonctions.sh /opt/sigtb/depot/courant /opt/sigtb/pile $URL"   || { echo "ARRET : fonctions Edge en echec (sortie 5 du script : copie precedente remise ; sortie 6 : retour arriere a faire a la main, voir son message) ; interface inchangee. Base migree, sauvegarde : $SAUVEGARDE"; exit 5; }

echo "== 5 ter. tache planifiee de purge du journal brut GPS (R5, D-282)"
# Copie precedente conservee si elle existe ; la purge ne touche que les
# messages de diagnostic au-dela de gps_bruts_conservation_jours (30).
distant "set -e; F=/etc/cron.d/sigtb-gps-bruts; [ -e \$F ] && cp -a \$F /root/sigtb-gps-bruts.avant-$HORO;   install -m 644 /opt/sigtb/depot/courant/deploy/vps/cron/sigtb-gps-bruts \$F && echo \"tache installee : \$F\""

echo "== 6. mise en ligne (release precedente conservee)"
tar --force-local -czf "$TMPD/web.tar.gz" -C dist-vps . 2>/dev/null || tar -czf "$TMPD/web.tar.gz" -C dist-vps .
scp -q "${O[@]}" "$TMPD/web.tar.gz" "$SIGTB_HOTE:/tmp/web-$SHA.tar.gz"
PRECEDENTE=$(distant "readlink /opt/sigtb/web/current" || true)
[ -n "$PRECEDENTE" ] || { echo "ARRET : release en ligne introuvable ; rien n'a ete bascule. Base migree, sauvegarde : $SAUVEGARDE"; exit 1; }
echo "release precedente : $PRECEDENTE"
# Jamais de rm -rf : une release du meme SHA (relance) est conservee et la
# nouvelle est horodatee. Bascule atomique du lien (mv -T).
distant "set -e; R=/opt/sigtb/web/releases/$SHA; [ -e \$R ] && R=\$R-$HORO; mkdir -p \$R \
  && tar --no-same-owner -xzf /tmp/web-$SHA.tar.gz -C \$R && rm /tmp/web-$SHA.tar.gz \
  && { [ -d '$PRECEDENTE/assets' ] && cp -n '$PRECEDENTE'/assets/* \$R/assets/ 2>/dev/null; true; } \
  && ln -sfn \$R /opt/sigtb/web/current.nouveau && mv -T /opt/sigtb/web/current.nouveau /opt/sigtb/web/current \
  && echo \"release en ligne : \$R\"" \
  || echo "ATTENTION : la bascule a signale une erreur ; le controle decide du retour arriere."

echo "== 7. controle apres"
if ! bash deploy/vps/r0/verifier-front.sh dist-vps "$URL"; then
  distant "ln -sfn '$PRECEDENTE' /opt/sigtb/web/current.nouveau && mv -T /opt/sigtb/web/current.nouveau /opt/sigtb/web/current"     || echo "ATTENTION : la commande de retour arriere a echoue."
  REMIS=$(distant "readlink /opt/sigtb/web/current" || true)
  ATT=$(distant "sed -n -E 's#.*<script[^>]*type=\"module\"[^>]*src=\"/?(assets/[^\"]+\\.js)\".*#\\1#p' '$PRECEDENTE/index.html' | sed -n 1p" || true)
  SRV=$(curl -s --max-time 30 "$URL/" | sed -n -E 's#.*<script[^>]*type="module"[^>]*src="/?(assets/[^"]+\.js)".*#\1#p' | sed -n 1p || true)
  echo "ECHEC du controle : interface precedente remise (lien : $REMIS ; point d'entree attendu $ATT, servi $SRV)."
  [ "$REMIS" = "$PRECEDENTE" ] && [ -n "$ATT" ] && [ "$ATT" = "$SRV" ] || echo "ATTENTION : retour arriere de l'interface NON confirme ; intervenir a la main."
  echo "Base migree, sauvegarde : $SAUVEGARDE"
  exit 4
fi
echo "MISE EN LIGNE $SHA VERIFIEE. Sauvegarde : $SAUVEGARDE ; release precedente : $PRECEDENTE"
