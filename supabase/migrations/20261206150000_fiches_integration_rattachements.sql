/*
  # Integration des lots de fiches, partie 2 : rattachements (D-176)

  Migration additive et idempotente, rejouee APRES les lots D-171 a D-175.

  1. FEV (evenement) et FACC (accident) relevent du module trips, et non plus
     reports (constat du lot D-172) : reports n'est ecrivable que par admin,
     director, manager, contract_manager et accountant ; le chef
     d'exploitation, viseur de leur circuit, ne pouvait ni les imprimer ni les
     valider, et declarer_incident exige deja le droit d'ecriture sur
     l'exploitation (trips). fiche_module reprise de 20261201140000 ; seules
     ces deux lignes changent. Les fiches restent dans l'ecran Incidents.
  2. FP (pointage des engins, D-171) et FCBG (releve de l'agent KOGON, D-145,
     complete depuis son lot) passent operationnelles ; pour FP, la branche de
     controle est corrigee par la partie 1 (20261206090000).
*/

CREATE OR REPLACE FUNCTION public.fiche_module(p_type text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_type
    WHEN 'rotations' THEN 'trips'
    WHEN 'pointage_engins' THEN 'maintenance'
    WHEN 'carburant' THEN 'fuel'
    WHEN 'immobilisation' THEN 'maintenance'
    WHEN 'retour_atelier' THEN 'maintenance'
    WHEN 'intervention_loueur' THEN 'maintenance'
    WHEN 'securite' THEN 'reports'
    WHEN 'accident' THEN 'trips'
    WHEN 'incident' THEN 'reports'
    WHEN 'environnement' THEN 'reports'
    WHEN 'controle_avant_depart' THEN 'vehicles'
    WHEN 'livraison_carburant' THEN 'fuel'
    WHEN 'collecte_tickets' THEN 'trips'
    WHEN 'cloture_poste' THEN 'planning'
    WHEN 'demande_approvisionnement' THEN 'purchases'
    WHEN 'inventaire' THEN 'stock'
    WHEN 'releve_kilometrique' THEN 'trips'
    WHEN 'intervention_pneumatique' THEN 'maintenance'
    WHEN 'entree_magasin' THEN 'stock'
    WHEN 'sortie_magasin' THEN 'stock'
    WHEN 'transfert_magasin' THEN 'stock'
    WHEN 'ecart_rotation' THEN 'trips'
    WHEN 'presence_poste' THEN 'planning'
    WHEN 'inventaire_cuve' THEN 'fuel'
    WHEN 'transfert_cuves' THEN 'fuel'
    WHEN 'mouvement_pneu' THEN 'maintenance'
    WHEN 'evenement' THEN 'trips'
    WHEN 'retour_stock' THEN 'stock'
  END;
$$;

UPDATE public.fiches_catalogue SET module_proprietaire = 'trips'
 WHERE code IN ('FEV', 'FACC') AND active AND module_proprietaire IS DISTINCT FROM 'trips';

UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code IN ('FP', 'FCBG') AND active AND etat_integration <> 'operationnel';
