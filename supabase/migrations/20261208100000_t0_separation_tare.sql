/*
  # T0-04 : separation des taches sur la tare de reference (D-191)

  `valider_tare` n'exigeait que `is_admin()` : un administrateur pouvait
  proposer puis valider seul une tare, qui determine le tonnage net (D-155).
  La validation est desormais refusee a l'auteur de la proposition, a son
  delegant et a son delegue (`separation_violee`, D-064, D-082).

  Retour arriere : reappliquer la definition de 20261120000000.
*/
CREATE OR REPLACE FUNCTION public.valider_tare(p_reference uuid, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE n public.tare_references; o public.tare_references;
        v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Validation de la tare reservee a l''administrateur KOGON' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif de validation obligatoire' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO n FROM public.tare_references WHERE id = p_reference FOR UPDATE;
  IF NOT FOUND OR n.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Proposition de tare introuvable ou deja traitee' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(n.vehicle_id) THEN
    RAISE EXCEPTION 'Engin hors perimetre' USING ERRCODE = '42501';
  END IF;
  IF n.propose_par IS NOT NULL AND (n.propose_par = auth.uid()
       OR public.separation_violee(n.propose_par, 'vehicles', 'vehicles', n.propose_le)) THEN
    RAISE EXCEPTION 'Separation des taches : la tare doit etre validee par une autre personne que celle qui l''a proposee'
      USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.tare.valider.' || n.vehicle_id::text));
  SELECT * INTO o FROM public.tare_references WHERE vehicle_id = n.vehicle_id AND statut = 'validee' FOR UPDATE;
  IF FOUND THEN
    UPDATE public.tare_references
       SET statut = 'remplacee', retire_par = auth.uid(), retire_le = clock_timestamp()
     WHERE id = o.id;
    INSERT INTO public.journal_tare (reference_id, vehicle_id, action, avant, apres, motif, auteur)
    VALUES (o.id, o.vehicle_id, 'remplacement', public.tare_reference_json(o),
            jsonb_set(public.tare_reference_json(o), '{statut}', '"remplacee"'),
            v_motif, auth.uid());
  END IF;
  UPDATE public.tare_references
     SET statut = 'validee', valide_par = auth.uid(), valide_le = clock_timestamp()
   WHERE id = n.id;
  INSERT INTO public.journal_tare (reference_id, vehicle_id, action, avant, apres, motif, auteur)
  VALUES (n.id, n.vehicle_id, 'validation', public.tare_reference_json(n),
          jsonb_set(jsonb_set(public.tare_reference_json(n), '{statut}', '"validee"'),
                    '{valide_le}', to_jsonb(clock_timestamp()::text)), v_motif, auth.uid());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.valider_tare(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.valider_tare(uuid, text) TO authenticated;
