/*
  D-242 (lot M9) : carte des incidents et immobilisations.

  Vue `v_carte_immobilisations` : immobilisations ouvertes avec leur position
  a l'heure de la declaration, jamais une position inventee ni interpolee.
    1. Position de la declaration d'origine : premier evenement terrain
       rattache a l'immobilisation (objet_type = 'immobilisation'), lu par
       `v_evenements_operationnels` (perimetre module, site, camion ; position
       masquee hors lecteurs D-151).
    2. A defaut : derniere position GPS du camion capturee AVANT la
       declaration (declare_le), dans une fenetre de
       `gps_carte_fenetre_declaration_minutes` minutes (parametre settings,
       30 par defaut), qualite bonne, imprecise ou ancienne (heure de capture
       connue) ; jamais une position posterieure a la declaration.
    3. Sinon : aucune position (liste « sans position » de l'ecran).

  Perimetre : celui de `immobilisations` (lecture maintenance ou
  administrateur, `vehicule_permis`), repris explicitement dans la vue
  (security_barrier, precedent v_evenements_operationnels) ; la position GPS
  n'est lue que si `positions_lisibles()` (D-151). Aucune table fermee lue en
  security_invoker.

  Additive et idempotente. Retour arriere : DROP VIEW public.v_carte_immobilisations.
*/

CREATE OR REPLACE VIEW public.v_carte_immobilisations WITH (security_barrier = true) AS
SELECT i.id, i.vehicle_id, v.registration AS immatriculation, v.site_id, si.name AS site_nom,
       i.cause, i.imputation, i.description, i.statut, i.debut, i.declare_le,
       o.id AS evenement_id, o.type AS evenement_type, o.statut AS evenement_statut,
       CASE WHEN o.latitude IS NOT NULL THEN 'declaration' WHEN g.latitude IS NOT NULL THEN 'gps' END AS position_source,
       CASE WHEN o.latitude IS NOT NULL THEN o.latitude ELSE g.latitude END AS latitude,
       CASE WHEN o.latitude IS NOT NULL THEN o.longitude ELSE g.longitude END AS longitude,
       CASE WHEN o.latitude IS NOT NULL THEN o.precision_m ELSE g.precision_m END AS precision_m,
       CASE WHEN o.latitude IS NOT NULL THEN o.position_capture_le ELSE g.capture_le END AS position_capture_le,
       CASE WHEN o.latitude IS NULL THEN g.qualite END AS position_qualite,
       (coalesce(o.position_fournie, false) AND o.latitude IS NULL) AS position_masquee
  FROM public.immobilisations i
  JOIN public.vehicles v ON v.id = i.vehicle_id
  LEFT JOIN public.sites si ON si.id = v.site_id
  LEFT JOIN LATERAL (
    SELECT e.id, e.type, e.statut, e.latitude, e.longitude, e.precision_m, e.position_capture_le, e.position_fournie
      FROM public.v_evenements_operationnels e
     WHERE e.objet_type = 'immobilisation' AND e.objet_id = i.id
     ORDER BY e.position_fournie DESC, e.capture_le NULLS LAST, e.recu_le
     LIMIT 1) o ON true
  LEFT JOIN LATERAL (
    SELECT p.latitude, p.longitude, p.precision_m, p.capture_le, p.qualite
      FROM public.positions_gps p
     WHERE public.positions_lisibles()
       AND p.vehicle_id = i.vehicle_id
       AND p.capture_le IS NOT NULL
       AND p.qualite IN ('bonne', 'imprecise', 'ancienne')
       AND p.capture_le <= i.declare_le
       AND p.capture_le >= i.declare_le - make_interval(mins => public.gps_parametre('gps_carte_fenetre_declaration_minutes', 30))
     ORDER BY p.capture_le DESC
     LIMIT 1) g ON true
 WHERE i.statut = 'ouverte'
   AND (public.has_module_view('maintenance') OR public.is_admin())
   AND public.vehicule_permis(i.vehicle_id);
COMMENT ON VIEW public.v_carte_immobilisations IS
  'D-242 : immobilisations ouvertes et leur position a l''heure de la declaration (declaration d''origine, sinon derniere position GPS anterieure dans la fenetre gps_carte_fenetre_declaration_minutes) ; jamais une position en direct ni inventee ; perimetre des immobilisations, position masquee hors lecteurs D-151.';
REVOKE ALL ON public.v_carte_immobilisations FROM PUBLIC, anon;
GRANT SELECT ON public.v_carte_immobilisations TO authenticated, service_role;
