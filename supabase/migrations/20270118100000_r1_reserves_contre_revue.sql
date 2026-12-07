/*
  # Reserves de la contre-revue de D-278 (lot R1), traitees dans la migration
  # suivante qui touche ces objets (plan maitre, erratum du 2026-12-07, point 5)

  (a) Test 323 : un second engin a l'heure discrimine le constat de partage par
      ligne (test seulement, aucune migration).
  (b) Catalogue des fiches : la mise a jour de la regle de validation de la FM
      (20270117100000) a porte sur toutes les versions de la FM, actives ou
      non ; une version retiree garde le texte de son epoque. Le texte D-278 est
      retire des versions inactives qui l'ont recu (restauration du texte
      d'origine), la version active le garde.
  (c) `demander_intervention_loueur` (derniere definition 20270117100000) :
      l'immobilisation fermee ou absente et l'engin hors perimetre rendent le
      meme refus, pour qu'un compte d'un autre site n'apprenne pas l'etat d'une
      immobilisation qu'il ne voit pas. Le reste est repris a l'identique.

  Additive et idempotente (UPDATE conditionnel, CREATE OR REPLACE).
  Retour arriere : revert, puis reprise de la definition de 20270117100000.
*/

-- (b) Versions inactives de la FM : texte d'origine de la regle de validation.
UPDATE public.fiches_catalogue c SET regles_validation = (
  SELECT jsonb_agg(CASE WHEN t.e = to_jsonb('pas d''intervention pour un arret impute a l''exploitant ou a CBG ; arret partage admis, repartition decidee au rapprochement (D-278)'::text)
                        THEN to_jsonb('imputation loueur/exploitant exigee'::text)
                        ELSE t.e END ORDER BY t.o)
    FROM jsonb_array_elements(c.regles_validation) WITH ORDINALITY t(e, o))
 WHERE c.code = 'FM' AND NOT c.active
   AND c.regles_validation ? 'pas d''intervention pour un arret impute a l''exploitant ou a CBG ; arret partage admis, repartition decidee au rapprochement (D-278)';

-- (c) Reprise de 20270117100000 : refus unique (absente, fermee ou hors perimetre).
CREATE OR REPLACE FUNCTION public.demander_intervention_loueur(
  p_immobilisation_id uuid, p_quand timestamptz, p_canal text, p_description text,
  p_reference text DEFAULT NULL, p_delai_contractuel_heures numeric DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE m public.immobilisations; v_id uuid;
BEGIN
  IF NOT public.has_module_write('maintenance') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance requis' USING ERRCODE = '42501';
  END IF;
  -- Verrou : une annulation ou une cloture concurrente attend, puis voit
  -- l'intervention (et la refuse), ou bien la demande voit l'immobilisation fermee.
  SELECT * INTO m FROM public.immobilisations WHERE id = p_immobilisation_id FOR UPDATE;
  -- Contre-revue D-278 : un seul refus, que l'immobilisation soit absente, fermee ou hors perimetre.
  IF NOT FOUND OR NOT public.vehicule_permis(m.vehicle_id) OR m.statut <> 'ouverte' THEN
    RAISE EXCEPTION 'Immobilisation ouverte introuvable dans votre perimetre' USING ERRCODE = '22023';
  END IF;
  -- D-278 : arret partage, intervention possible ; arret imputable a CBG, comme a l'exploitant, non.
  IF m.imputation NOT IN ('loueur', 'partagee', 'a_determiner') THEN
    RAISE EXCEPTION 'Immobilisation imputee % : pas d''intervention du loueur',
      CASE m.imputation WHEN 'cbg' THEN 'a CBG' ELSE 'a l''exploitant' END USING ERRCODE = '22023';
  END IF;
  IF p_quand IS NULL OR p_quand > now() + interval '5 minutes' OR p_quand < m.debut THEN
    RAISE EXCEPTION 'Heure de la demande requise, apres le debut de l''immobilisation et pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.interventions_loueur WHERE immobilisation_id = m.id AND statut <> 'remise_validee') THEN
    RAISE EXCEPTION 'Une intervention est deja en cours pour cette immobilisation' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.interventions_loueur (numero, immobilisation_id, vehicle_id, demande_le, canal, reference_demande, description,
    delai_contractuel_heures, demande_par)
  VALUES ('INT-' || to_char(p_quand, 'YYYY') || '-' || lpad(nextval('public.interventions_loueur_numero_seq')::text, 5, '0'),
    m.id, m.vehicle_id, p_quand, p_canal, nullif(btrim(coalesce(p_reference, '')), ''), btrim(coalesce(p_description, '')),
    p_delai_contractuel_heures, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.journaliser_intervention(v_id, 'demande', NULL, 'demandee', NULL);
  RETURN v_id;
END;
$$;
