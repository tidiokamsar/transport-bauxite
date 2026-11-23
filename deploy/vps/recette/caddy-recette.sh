#!/usr/bin/env bash
set -uo pipefail
T=$(date -u +%Y%m%dT%H%M%SZ)
SITES="sigtb.infranetgn.com app.infranetgn.com auth.infranetgn.com chantier360.infranetgn.com routes.ageroute.gov.gn astra.infranetgn.com admin.chantier360.infranetgn.com v2.infranetgn.com"
etat() { for s in $SITES; do echo "$s $(curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://$s/)"; done; }
etat > /tmp/avant.txt
cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.avant-recette-$T
mv /tmp/sigtb-recette.caddy /etc/caddy/sigtb-recette.caddy
grep -q '^import /etc/caddy/sigtb-recette.caddy$' /etc/caddy/Caddyfile || echo 'import /etc/caddy/sigtb-recette.caddy' >> /etc/caddy/Caddyfile
retour() { echo "RETOUR ARRIERE : $1"; cp /etc/caddy/Caddyfile.avant-recette-$T /etc/caddy/Caddyfile; rm -f /etc/caddy/sigtb-recette.caddy; caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1 && systemctl reload caddy; exit 1; }
caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1 || retour "validation"
systemctl reload caddy || retour "rechargement"
sleep 5
etat > /tmp/apres.txt
if ! diff /tmp/avant.txt /tmp/apres.txt; then retour "un autre site a change"; fi
cat /tmp/apres.txt
echo "Copie : /etc/caddy/Caddyfile.avant-recette-$T"
