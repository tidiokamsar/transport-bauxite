/*
  # T2 : distances de reference par fonctions serveur (T2-04)

  Base de la facturation au kilometre (D-033). Remplace l'insertion et la
  desactivation directes de `distances_reference` par l'ecran Kilometrage.

  - `definir_distance_reference(p_donnees)` : creation seulement. Une distance
    ne se modifie jamais sur place : on desactive l'ancienne (motif) et on en
    saisit une nouvelle ; les validations passees gardent leur valeur figee.
    Une seule distance active par trajet (index unique existant).
  - `desactiver_distance_reference(p_id, p_motif)` : motif obligatoire.

  Droit inchange : module `contracts` en ecriture ou administrateur (meme
  regle que les politiques `creation` et `desactivation` existantes). Journal
  `journal_referentiels` (module contracts). Additive et idempotente.
*/

CREATE OR REPLACE FUNCTION public.definir_distance_reference(p_donnees jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.distances_reference;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['site_depart_id', 'site_arrivee_id', 'distance_km', 'source']);
  n := jsonb_populate_record(NULL::public.distances_reference, p_donnees);
  IF nullif(btrim(coalesce(n.source, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Source de la distance obligatoire (mesure, contrat, releve...)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.distances_reference (site_depart_id, site_arrivee_id, distance_km, source, actif, cree_par)
  VALUES (n.site_depart_id, n.site_arrivee_id, n.distance_km, btrim(n.source), true, auth.uid())
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('distances_reference', 'contracts', n.id::text, 'creation', NULL, to_jsonb(n), NULL);
  RETURN n.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_distance_reference(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_distance_reference(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.desactiver_distance_reference(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.distances_reference;
  n public.distances_reference;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  v_motif := public.motif_obligatoire(p_motif, 'desactiver une distance de reference');
  SELECT * INTO v_avant FROM public.distances_reference WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Distance de reference introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT v_avant.actif THEN
    RAISE EXCEPTION 'Distance de reference deja desactivee' USING ERRCODE = '22023';
  END IF;
  UPDATE public.distances_reference SET actif = false WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('distances_reference', 'contracts', p_id::text, 'desactivation',
    to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.desactiver_distance_reference(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.desactiver_distance_reference(uuid, text) TO authenticated, service_role;
