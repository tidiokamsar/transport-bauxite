/*
  # Contre-revue du 2026-12-07 (constat 7) : voyages sans tare lisibles sans le droit Flotte

  D-281 (20270118140000, appliquee en recette) a retire aux roles contrats
  et finance la lecture de la table `vehicles` ; l'annuaire
  `engins_contrats_finance` (identifiant, immatriculation) la remplace.
  `v_voyages_sans_tare` (security_invoker, 20261120000000) joignait
  `vehicles` en jointure interne : pour ces roles, les voyages sans tare
  disparaissaient de la vue et du rapport T5 (20261213110000).

  La vue garde ses colonnes et leur ordre. Jointure externe sur `vehicles`
  puis sur l'annuaire : le compte ne depend plus de la lecture de l'engin,
  l'immatriculation vient de la source lisible. Les voyages sans engin
  restent exclus, comme avant. `security_invoker` est repete dans la
  definition (le remplacement ne doit pas en faire une vue aux droits du
  proprietaire).

  Additive et idempotente.
*/

CREATE OR REPLACE VIEW public.v_voyages_sans_tare WITH (security_invoker = true) AS
SELECT t.id, t.reference, t.planned_date, t.vehicle_id, coalesce(v.registration, e.registration) AS registration, t.etat
  FROM public.trips t
  LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
  LEFT JOIN public.engins_contrats_finance e ON e.id = t.vehicle_id
 WHERE t.vehicle_id IS NOT NULL AND t.tare_reference_id IS NULL AND t.etat NOT IN ('CANCELLED', 'REJECTED');
ALTER VIEW public.v_voyages_sans_tare SET (security_invoker = true);
REVOKE ALL ON public.v_voyages_sans_tare FROM PUBLIC, anon;
GRANT SELECT ON public.v_voyages_sans_tare TO authenticated, service_role;
COMMENT ON VIEW public.v_voyages_sans_tare IS
  'Voyages (avec engin) sans tare de reference, hors annules et rejetes, sous la RLS des voyages ; immatriculation lue dans vehicles ou, sans le droit Flotte, dans l''annuaire engins_contrats_finance (D-281, contre-revue du 2026-12-07).';
