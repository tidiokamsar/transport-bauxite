/*
  D-235 (2026-11-24) : correctifs constates au deploiement de dc0edc8 (pgTAP 91 et 240).
  1. v_arrets_terrain (D-231) lisait la table evenements_operationnels, fermee aux comptes
     (D-159) : la vue echouait pour tout utilisateur. Elle lit desormais
     v_evenements_operationnels, qui applique le perimetre (module, site, camion).
  2. garde_defauts_vehicule() et garde_releves_camion() (D-232), fonctions de declencheur,
     etaient executables par PUBLIC : droits retires (pgTAP 91, liste blanche anon).
*/
CREATE OR REPLACE VIEW public.v_arrets_terrain WITH (security_invoker = true, security_barrier = true) AS
SELECT e.id, e.donnees ->> 'code' AS code, coalesce(c.libelle, e.donnees ->> 'libelle') AS libelle,
       coalesce(c.classe, e.donnees ->> 'classe') AS classe, c.imputation,
       e.vehicle_id, v.registration::text AS immatriculation, e.driver_id, dr.name::text AS chauffeur_nom,
       e.trip_id, tr.reference AS trip_reference, e.site_id,
       e.capture_le AS debut_le, f.capture_le AS fin_le,
       CASE WHEN f.id IS NULL THEN 'ouvert' ELSE 'ferme' END AS etat,
       CASE WHEN f.id IS NOT NULL THEN floor(extract(epoch FROM f.capture_le - e.capture_le))::bigint END AS duree_s,
       e.statut, e.motif_rejet, e.description, f.description AS description_fin,
       e.donnees ->> 'emetteur_type' AS emetteur_type, e.donnees -> 'incoherences' AS incoherences,
       e.recu_le, f.id AS fin_id, f.recu_le AS fin_recu_le
  FROM public.v_evenements_operationnels e
  LEFT JOIN LATERAL (SELECT x.* FROM public.v_evenements_operationnels x
                      WHERE x.type = 'arret_fin' AND x.statut NOT IN ('rejete', 'doublon') AND x.donnees ->> 'arret_id' = e.id::text
                      ORDER BY x.capture_le LIMIT 1) f ON true
  LEFT JOIN public.codes_temps c ON c.code = e.donnees ->> 'code'
  LEFT JOIN public.vehicles v ON v.id = e.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = e.driver_id
  LEFT JOIN public.trips tr ON tr.id = e.trip_id
 WHERE e.type = 'arret_debut';
REVOKE ALL ON public.v_arrets_terrain FROM anon;
GRANT SELECT ON public.v_arrets_terrain TO authenticated;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.garde_defauts_vehicule()', 'public.garde_releves_camion()'] LOOP
    IF to_regprocedure(f) IS NOT NULL THEN
      EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
    END IF;
  END LOOP;
END $$;
