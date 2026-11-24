#!/usr/bin/env bash
# Documents officiels d'exemple, RECETTE SEULEMENT (jamais en production) :
# leur numerotation officielle (documents_numerotation) n'est pas purgeable.
# A lancer en root sur le serveur, apres scripts/charger-exemple.sh :
#   bash scripts/documents-exemple-recette.sh            # genere RAPPORT-JOUR, ETAT-CBG, ORDRE-PAIE
#   bash scripts/documents-exemple-recette.sh retirer    # retire ces documents (avant une purge du jeu sur la recette)
set -euo pipefail

CONTENEUR=sigtb-recette-db
[ "${CONTENEUR}" = sigtb-recette-db ] || exit 4
NOM="$(docker inspect -f '{{.Name}} {{.State.Running}}' "$CONTENEUR" 2>/dev/null || true)"
[ "$NOM" = "/$CONTENEUR true" ] || { echo "Conteneur $CONTENEUR absent ou arrete" >&2; exit 4; }
docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$CONTENEUR" | grep -qx 'sigtb-recette' \
  || { echo "$CONTENEUR n'appartient pas au projet sigtb-recette : arret" >&2; exit 4; }
psql_recette() { docker exec -i "$CONTENEUR" psql -U supabase_admin -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }

if [ "${1:-}" = retirer ]; then
  psql_recette -1 <<'SQL'
SET LOCAL session_replication_role = replica;
CREATE TEMP TABLE docs AS SELECT id FROM public.documents WHERE description LIKE '%(exemple-recette)%' OR title LIKE '%(exemple-recette)%'
  OR donnees::text LIKE '%(exemple-recette)%' OR id IN (SELECT document_id FROM public.documents_journal WHERE motif LIKE '%(exemple-recette)%');
DELETE FROM public.documents_preuves_etapes WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents_etapes WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents_impressions WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents_journal WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents_signatures WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents_pdf WHERE document_id IN (SELECT id FROM docs);
DELETE FROM public.documents WHERE id IN (SELECT id FROM docs);
SELECT count(*) AS documents_retires FROM docs;
SQL
  exit 0
fi

psql_recette -1 <<'SQL'
SELECT set_config('request.jwt.claim.sub', 'dec0de00-0101-4000-8000-000000000003', true),
       set_config('request.jwt.claims', '{"sub":"dec0de00-0101-4000-8000-000000000003","role":"authenticated"}', true);
SELECT public.generer_document_periode('RAPPORT-JOUR', 'dec0de00-0102-4000-8000-000000000001', current_date - 2, current_date - 2,
  'Rapport journalier du plateau DEMO-P1 (exemple-recette)');
-- ETAT-MENS-PROD exige un mois civil complet de fiches de rotation validees : le
-- jeu n'en a pas (fiches saisies, non validees). Etat des tickets CBG a la place.
SELECT public.generer_document_periode('ETAT-CBG', 'dec0de00-0102-4000-8000-000000000003', current_date - 14, current_date - 8,
  'Etat des tickets CBG rapproches, semaine A (exemple-recette)');
SELECT public.generer_document('ORDRE-PAIE', NULL, 'paiement_fournisseur',
  (SELECT id FROM public.paiements_fournisseur WHERE id::text LIKE 'dec0de00%' ORDER BY id LIMIT 1),
  'Ordre de paiement Neemba (exemple-recette)');
SELECT count(*) AS documents_exemple FROM public.documents_journal WHERE motif LIKE '%(exemple-recette)%';
SQL
