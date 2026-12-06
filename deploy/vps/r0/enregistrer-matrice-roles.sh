#!/usr/bin/env bash
# Lot R0 du recentrage (2026-12-06), D-275.
#
# La migration 20270114110000_matrice_roles_metier.sql est en vigueur (ses
# effets sur role_permissions sont constates) mais sa version n'est pas
# enregistree dans supabase_migrations.schema_migrations. Le prochain
# deploy/vps/appliquer-migrations.sh s'arreterait sur le controle d'ordre
# (version inferieure au maximum enregistre).
#
# Ce script controle que tous les effets de la migration sont en vigueur,
# puis enregistre la version, sans rien appliquer. Si un effet manque, il
# s'arrete sans ecrire : la migration devrait alors etre appliquee, ce qui
# modifie les droits de comptes reels et releve du proprietaire.
#
# Production : a lancer par le proprietaire seulement (arret obligatoire du
# mandat du 5 decembre, droits d'utilisateurs reels).
#
# Usage (root, sur le serveur) :
#   bash deploy/vps/r0/enregistrer-matrice-roles.sh [conteneur]
#       apercu : controle seulement, n'ecrit rien (conteneur : sigtb-db par
#       defaut, sigtb-recette-db pour la recette)
#   CONFIRMER=oui bash deploy/vps/r0/enregistrer-matrice-roles.sh [conteneur]
#       enregistre la version apres controle
#
# Avant : bash deploy/vps/sauvegarder.sh (sauvegarde verifiee).
# Retour arriere (une ligne de metadonnees, aucune donnee metier) :
#   docker exec -i <conteneur> psql -U supabase_admin -d postgres -c \
#     "delete from supabase_migrations.schema_migrations
#       where version = '20270114110000' and name = 'matrice_roles_metier'"
set -euo pipefail

CONTENEUR="${1:-sigtb-db}"
VERSION=20270114110000
NOM=matrice_roles_metier

psql_admin() { docker exec -i "$CONTENEUR" psql -U supabase_admin -d postgres -X -q -tA -v ON_ERROR_STOP=1 "$@"; }

DEJA=$(psql_admin -c "select count(*) from supabase_migrations.schema_migrations where version = '$VERSION'")
if [ "$DEJA" != "0" ]; then
  echo "Version $VERSION deja enregistree dans $CONTENEUR : rien a faire."
  exit 0
fi

# Chaque ligne : controle | nombre d'ecarts (0 attendu). Reprend un a un les
# predicats de la migration : chaque DELETE doit ne plus rien trouver.
CONTROLES=$(psql_admin <<'SQL'
select 'modules hors perimetre (client_portal, ai_analytics, iot, esg)', count(*)
  from public.role_permissions where module in ('client_portal', 'ai_analytics', 'iot', 'esg')
union all
select 'settings hors administration (director, manager, contract_manager)', count(*)
  from public.role_permissions where module = 'settings' and role::text in ('director', 'manager', 'contract_manager')
union all
select 'contract_manager hors domaine', count(*)
  from public.role_permissions where role::text = 'contract_manager'
   and module in ('fuel', 'hr', 'maintenance', 'planning', 'stock', 'purchases', 'vehicles', 'drivers', 'gps_tracking', 'geofencing')
union all
select 'accountant hors domaine', count(*)
  from public.role_permissions where role::text = 'accountant'
   and module not in ('dashboard', 'invoices', 'costs', 'reports', 'trips')
union all
select 'operations_manager hors domaine', count(*)
  from public.role_permissions where role::text = 'operations_manager'
   and module in ('contracts', 'invoices', 'costs', 'hr', 'purchases', 'settings')
union all
select 'fleet_manager hors domaine', count(*)
  from public.role_permissions where role::text = 'fleet_manager'
   and module in ('contracts', 'invoices', 'costs', 'hr', 'purchases', 'settings')
union all
select 'maintenance_chief : iot ou ai_analytics', count(*)
  from public.role_permissions where role::text = 'maintenance_chief' and module in ('iot', 'ai_analytics')
union all
select 'maintenance_chief : reports absent', case when exists (
  select 1 from public.role_permissions where role::text = 'maintenance_chief' and module = 'reports') then 0 else 1 end
union all
select 'logistician hors domaine', count(*)
  from public.role_permissions where role::text = 'logistician'
   and module in ('invoices', 'costs', 'hr', 'contracts', 'settings')
union all
select 'dispatcher hors domaine', count(*)
  from public.role_permissions where role::text = 'dispatcher'
   and module in ('fuel', 'maintenance', 'stock', 'esg', 'ai_analytics', 'iot')
union all
select 'role_permissions vide (controle de presence)', case when exists (
  select 1 from public.role_permissions where role::text = 'admin' and module = 'settings') then 0 else 1 end
union all
select 'driver : autre module que dashboard', count(*)
  from public.role_permissions where role::text = 'driver' and module <> 'dashboard';
SQL
)

echo "Controle des effets de $VERSION dans $CONTENEUR (0 ecart attendu par ligne) :"
echo "$CONTROLES" | sed 's/^/  /'
ECARTS=$(echo "$CONTROLES" | awk -F'|' '{s += $2} END {print s + 0}')

if [ "$ECARTS" -ne 0 ]; then
  echo "ARRET : $ECARTS ecart(s). Les effets ne sont pas tous en vigueur ; rien n'a ete ecrit." >&2
  echo "Appliquer la migration modifierait des droits : decision du proprietaire." >&2
  exit 2
fi

if [ "${CONFIRMER:-}" != "oui" ]; then
  echo "Apercu : effets en vigueur. Relancer avec CONFIRMER=oui pour enregistrer la version (rien n'a ete ecrit)."
  exit 0
fi

psql_admin -c "insert into supabase_migrations.schema_migrations (version, name) values ('$VERSION', '$NOM')" >/dev/null

# Controle apres.
APRES=$(psql_admin -c "select count(*) from supabase_migrations.schema_migrations where version = '$VERSION' and name = '$NOM'")
if [ "$APRES" != "1" ]; then
  echo "ECHEC : la version n'est pas enregistree apres insertion." >&2
  exit 1
fi
echo "Version $VERSION ($NOM) enregistree dans $CONTENEUR. Controle apres : OK."
